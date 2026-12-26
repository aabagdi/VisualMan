//
//  LiquidLightRenderer+Textures.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/5/26.
//

#if !targetEnvironment(simulator)
import Metal
import CoreGraphics

extension LiquidLightRenderer {
  struct FrameTextures {
    let history: [MTLTexture]
    let final: [MTLTexture]
    let phase: [MTLTexture]
    let bubbleMap: MTLTexture

    var all: [MTLTexture] { history + final + phase + [bubbleMap] }
  }

  static let outputExtendedRange = true
  static let standardRangePixelFormat: MTLPixelFormat = .bgra8Unorm_srgb
  static let standardRangeColorSpace = CGColorSpace(name: CGColorSpace.sRGB)
  static let outputPixelFormat: MTLPixelFormat = outputExtendedRange ? .rgba16Float : standardRangePixelFormat
  static let outputColorSpace = outputExtendedRange
    ? CGColorSpace(name: CGColorSpace.extendedLinearSRGB) : standardRangeColorSpace

  static func colorTextureDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  static func historyTextureDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  static func phaseTextureDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    historyTextureDescriptor(width: width, height: height)
  }

  struct ScratchBuffers {
    let tiles: MTLBuffer
    let lambda: MTLBuffer
    let probe: MTLBuffer
    let flowTally: MTLBuffer
  }

  struct AmbientFlow {
    let across: MTLTexture
    let along: MTLTexture

    var all: [MTLTexture] { [across, along] }
  }

  static let ambientGrid = (width: 64, height: 128)

  static func makeAmbientFlow(device: MTLDevice) -> AmbientFlow? {
    let descriptor = historyTextureDescriptor(width: ambientGrid.width, height: ambientGrid.height)
    guard let across = device.makeTexture(descriptor: descriptor),
          let along = device.makeTexture(descriptor: descriptor) else { return nil }
    return AmbientFlow(across: across, along: along)
  }

  static let noiseLatticeSize = 256

  static func makeNoiseLattice(device: MTLDevice) -> MTLTexture? {
    let size = noiseLatticeSize
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: size, height: size,
                                                              mipmapped: false)
    descriptor.storageMode = .shared
    guard let lattice = device.makeTexture(descriptor: descriptor) else { return nil }
    func fraction(_ value: Float) -> Float { value - value.rounded(.down) }
    let values = (0..<(size * size)).map { index -> UInt16 in
      let across = Float(index % size), along = Float(index / size)
      var mixed = SIMD3(fraction(across * 0.1031), fraction(along * 0.1031), fraction(across * 0.1031))
      mixed += (mixed * (SIMD3(mixed.y, mixed.z, mixed.x) + 33.33)).sum()
      return UInt16(fraction((mixed.x + mixed.y) * mixed.z) * 65535)
    }
    values.withUnsafeBytes { bytes in
      guard let base = bytes.baseAddress else { return }
      lattice.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: base,
                      bytesPerRow: size * MemoryLayout<UInt16>.stride)
    }
    return lattice
  }

  static func makeScratchBuffers(device: MTLDevice) -> ScratchBuffers? {
    let stride = MemoryLayout<SIMD4<Float>>.stride
    guard let tiles = device.makeBuffer(length: maxReduceTiles * flowTallyStride, options: .storageModePrivate),
          let lambda = device.makeBuffer(length: stride, options: .storageModePrivate),
          let probe = device.makeBuffer(length: probeSlots * probeSlotStride,
                                        options: .storageModeShared),
          let flowTally = device.makeBuffer(length: 3 * flowTallyStride, options: .storageModePrivate) else {
      return nil
    }
    tiles.label = "LiquidLight.reduceTiles"
    lambda.label = "LiquidLight.lambda"
    probe.label = "LiquidLight.probe"
    flowTally.label = "LiquidLight.flowTally"
    for slot in 0..<probeSlots {
      let start = probe.contents() + slot * probeSlotStride
      start.initializeMemory(as: SIMD4<Float>.self, repeating: SIMD4(repeating: -1), count: probeCount + landingCount)
      (start + (probeCount + landingCount) * stride)
        .initializeMemory(as: SIMD4<Float>.self, repeating: SIMD4(repeating: 1), count: landingCount)
    }
    return ScratchBuffers(tiles: tiles, lambda: lambda, probe: probe, flowTally: flowTally)
  }

  func makeFrameTextures(width: Int, height: Int, simWidth: Int, simHeight: Int) -> FrameTextures? {
    let colorDesc = Self.colorTextureDescriptor(width: width, height: height)
    let historyDesc = Self.historyTextureDescriptor(width: width, height: height)
    let phaseDesc = Self.phaseTextureDescriptor(width: simWidth, height: simHeight)
    let mapDesc = Self.phaseTextureDescriptor(width: simWidth, height: simHeight)
    mapDesc.pixelFormat = .r16Float

    guard let historyA = device.makeTexture(descriptor: historyDesc),
          let historyB = device.makeTexture(descriptor: historyDesc),
          let finalA = device.makeTexture(descriptor: colorDesc),
          let finalB = device.makeTexture(descriptor: colorDesc),
          let phaseA = device.makeTexture(descriptor: phaseDesc),
          let phaseB = device.makeTexture(descriptor: phaseDesc),
          let bubbleMap = device.makeTexture(descriptor: mapDesc) else {
      return nil
    }
    return FrameTextures(history: [historyA, historyB],
                         final: [finalA, finalB],
                         phase: [phaseA, phaseB],
                         bubbleMap: bubbleMap)
  }

  func warmUpGPU() {
    let colorDesc = Self.colorTextureDescriptor(width: 256, height: 256)
    let historyDesc = Self.historyTextureDescriptor(width: 256, height: 256)
    let phaseDesc = Self.phaseTextureDescriptor(width: 64, height: 64)

    guard let dummyA = device.makeTexture(descriptor: colorDesc),
          let dummyB = device.makeTexture(descriptor: colorDesc),
          let dummyHistory = device.makeTexture(descriptor: historyDesc),
          let dummyPhaseA = device.makeTexture(descriptor: phaseDesc),
          let dummyPhaseB = device.makeTexture(descriptor: phaseDesc) else { return }
    let dummies = [dummyA, dummyB, dummyHistory, dummyPhaseA, dummyPhaseB]
    for tex in dummies { residencySet.addAllocation(tex) }
    residencySet.commit()

    let warmupFrame: UInt64 = 1
    let frameIndex = Int(warmupFrame % Self.maxFramesInFlight)
    let allocator = commandAllocators[frameIndex]
    currentUniformBuffer = uniformBuffers[frameIndex]
    allocator.reset()
    uniformOffset = 0

    commandBuffer.beginCommandBuffer(allocator: allocator)
    commandBuffer.useResidencySet(residencySet)
    guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
    encoder.setArgumentTable(argumentTable)

    simWidth = 64
    simHeight = 64
    encodeWarmupPasses(encoder: encoder, color: dummyA, color2: dummyB,
                       history: dummyHistory, phaseA: dummyPhaseA, phaseB: dummyPhaseB)
    encoder.endEncoding()
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: warmupFrame)
    frameNumber = warmupFrame

    sharedEvent.wait(untilSignaledValue: warmupFrame, timeoutMS: 1000)
    for tex in dummies + (waveTextures?.all ?? []) { residencySet.removeAllocation(tex) }
    waveTextures = nil
    residencySet.commit()
    simWidth = 0
    simHeight = 0
    becameSelected()
  }

  private func encodeWarmupPasses(encoder: GPUComputeEncoder,
                                  color: MTLTexture, color2: MTLTexture,
                                  history: MTLTexture,
                                  phaseA: MTLTexture, phaseB: MTLTexture) {
    seedPhase(encoder: encoder, phaseOut: phaseA)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    guard let resting = ensureWaveTextures() else { return }
    stepConvection(encoder: encoder)
    let waves = stepWaves(encoder: encoder, textures: resting)
    advectPhase(encoder: encoder, phaseIn: phaseA, phaseOut: phaseB, audio: .zero)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    reduceMassMultiplier(encoder: encoder, phase: phaseB)
    relaxPhase(encoder: encoder, phaseIn: phaseB, phaseOut: phaseA, step: 0)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    stepBubbles(encoder: encoder, phase: phaseA, map: phaseB, waves: waves, audio: .zero)
    bubbles.startsFresh = true
    renderLiquidLight(encoder: encoder, output: history, trail: color, phase: phaseA, bubbleMap: phaseB,
                      waves: waves, audio: .zero)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    renderBlur(encoder: encoder, input: history, output: color2, audio: .zero)
  }
}

#endif
