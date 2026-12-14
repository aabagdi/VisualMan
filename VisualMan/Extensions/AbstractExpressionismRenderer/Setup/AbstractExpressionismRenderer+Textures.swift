//
//  AbstractExpressionismRenderer+Textures.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/24/26.
//

#if !targetEnvironment(simulator)
import Metal
import CoreGraphics

extension AbstractExpressionismRenderer {
  static let outputExtendedRange = true
  static let standardRangePixelFormat: MTLPixelFormat = .bgra8Unorm_srgb
  static let standardRangeColorSpace = CGColorSpace(name: CGColorSpace.sRGB)
  static let outputPixelFormat: MTLPixelFormat = outputExtendedRange ? .rgba16Float : standardRangePixelFormat
  static let outputColorSpace = outputExtendedRange
    ? CGColorSpace(name: CGColorSpace.extendedLinearSRGB) : standardRangeColorSpace

  private static func makeCanvasDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeDisplayDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeHeightWetDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width / 2, height: height / 2, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeDryColorDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width / 2, height: height / 2, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeVelocityDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width / 2, height: height / 2, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeShadowDescriptor(width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  private static func makeFilmDescriptor(format: MTLPixelFormat,
                                         width: Int, height: Int) -> MTLTextureDescriptor {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format, width: width / 2, height: height / 2, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    return desc
  }

  func drainPendingTextureReleases() {
    drainPendingReleases(&pendingTextureReleases)
  }

  private func queueCurrentCanvasForRelease(excluding: Set<ObjectIdentifier> = []) {
    for old in [colorA, colorB, heightWetA, heightWetB, colorMid, heightWetMid,
                velocityA, velocityB,
                dryColorA, dryColorB, dryColorMid, substrateMid,
                substrateA, substrateB, pigmentTexture, materialTexture, shadowTexture,
                filmFluxTexture, filmBaseTexture] {
      if let oldTexture = old, !excluding.contains(ObjectIdentifier(oldTexture as AnyObject)) {
        pendingTextureReleases.append((frame: frameNumber, texture: oldTexture))
      }
    }
  }

  private func clearResampleSources() {
    for source in [resampleColorSrc, resampleHeightWetSrc,
                   resampleDryColorSrc, resampleSubstrateSrc] {
      if let source { pendingTextureReleases.append((frame: frameNumber, texture: source)) }
    }
    resampleColorSrc = nil
    resampleHeightWetSrc = nil
    resampleDryColorSrc = nil
    resampleSubstrateSrc = nil
    pendingResample = false
  }

  private func clearCanvasTextures() {
    colorA = nil; colorB = nil
    heightWetA = nil; heightWetB = nil
    colorMid = nil; heightWetMid = nil
    velocityA = nil; velocityB = nil
    dryColorA = nil; dryColorB = nil; dryColorMid = nil
    substrateMid = nil
    substrateA = nil; substrateB = nil
    pigmentTexture = nil
    materialTexture = nil
    shadowTexture = nil
    filmFluxTexture = nil
    filmBaseTexture = nil
    canvasSize = 0
  }

  private func captureResampleSources() -> Set<ObjectIdentifier> {
    let readA = currentIsA
    let cSrc  = readA ? colorA : colorB
    let hwSrc = readA ? heightWetA : heightWetB
    let dSrc  = readA ? dryColorA : dryColorB
    let sSrc  = readA ? substrateA : substrateB
    resampleColorSrc = cSrc
    resampleHeightWetSrc = hwSrc
    resampleDryColorSrc = dSrc
    resampleSubstrateSrc = sSrc
    var exclude: Set<ObjectIdentifier> = []
    for source in [cSrc, hwSrc, dSrc, sSrc] {
      if let source { exclude.insert(ObjectIdentifier(source as AnyObject)) }
    }
    return exclude
  }

  private func rebuildCanvasTextures(size: Int, preserveContent: Bool) -> Bool {
    let exclude = preserveContent ? captureResampleSources() : []
    queueCurrentCanvasForRelease(excluding: exclude)

    let colDesc = Self.makeCanvasDescriptor(width: size, height: size)
    let hwDesc = Self.makeHeightWetDescriptor(width: size, height: size)
    let velDesc = Self.makeVelocityDescriptor(width: size, height: size)
    let dryDesc = Self.makeDryColorDescriptor(width: size, height: size)
    let subDesc = dryDesc
    let shadowDesc = Self.makeShadowDescriptor(width: size, height: size)
    let fluxDesc = Self.makeFilmDescriptor(format: .rg16Float, width: size, height: size)
    let baseDesc = Self.makeFilmDescriptor(format: .r16Float, width: size, height: size)

    guard let newColorA = device.makeTexture(descriptor: colDesc),
          let newColorB = device.makeTexture(descriptor: colDesc),
          let cMid = device.makeTexture(descriptor: colDesc),
          let hwA = device.makeTexture(descriptor: hwDesc),
          let hwB = device.makeTexture(descriptor: hwDesc),
          let hwMid = device.makeTexture(descriptor: hwDesc),
          let newVelocityA = device.makeTexture(descriptor: velDesc),
          let newVelocityB = device.makeTexture(descriptor: velDesc),
          let dcA = device.makeTexture(descriptor: dryDesc),
          let dcB = device.makeTexture(descriptor: dryDesc),
          let dcMid = device.makeTexture(descriptor: dryDesc),
          let newSubstrateA = device.makeTexture(descriptor: subDesc),
          let newSubstrateB = device.makeTexture(descriptor: subDesc),
          let sMid = device.makeTexture(descriptor: subDesc),
          let pig = device.makeTexture(descriptor: colDesc),
          let mat = device.makeTexture(descriptor: colDesc),
          let shadow = device.makeTexture(descriptor: shadowDesc),
          let flux = device.makeTexture(descriptor: fluxDesc),
          let base = device.makeTexture(descriptor: baseDesc) else {
      clearResampleSources()
      clearCanvasTextures()
      return false
    }

    for texture in [newColorA, newColorB, cMid, hwA, hwB, hwMid, newVelocityA, newVelocityB,
                    dcA, dcB, dcMid, newSubstrateA, newSubstrateB, sMid, pig, mat, shadow, flux, base] {
      residencySet.addAllocation(texture)
    }

    colorA = newColorA; colorB = newColorB; colorMid = cMid
    heightWetA = hwA; heightWetB = hwB; heightWetMid = hwMid
    velocityA = newVelocityA; velocityB = newVelocityB
    dryColorA = dcA; dryColorB = dcB; dryColorMid = dcMid
    substrateA = newSubstrateA; substrateB = newSubstrateB; substrateMid = sMid
    pigmentTexture = pig; materialTexture = mat
    shadowTexture = shadow; filmFluxTexture = flux; filmBaseTexture = base
    pigmentFullRefreshFrames = 3
    canvasSize = size
    isFirstFrame = !preserveContent
    pendingResample = preserveContent
    currentIsA = true
    return true
  }

  private func rebuildDisplayTexture(width: Int, height: Int) -> Bool {
    for old in displayTextures {
      pendingTextureReleases.append((frame: frameNumber, texture: old))
    }
    let dispDesc = Self.makeDisplayDescriptor(width: width, height: height)
    guard let dispA = device.makeTexture(descriptor: dispDesc),
          let dispB = device.makeTexture(descriptor: dispDesc) else {
      displayTextures = []
      lastDisplayWidth = 0; lastDisplayHeight = 0
      return false
    }
    residencySet.addAllocation(dispA)
    residencySet.addAllocation(dispB)
    displayTextures = [dispA, dispB]
    lastDisplayWidth = width
    lastDisplayHeight = height
    return true
  }

  func ensureCanvasTextures(displayWidth: Int, displayHeight: Int) -> Bool {
    let scaledF = Float(max(displayWidth, displayHeight)) * Self.canvasRenderScale
    let scaled = max(2, Int(scaledF.rounded()))
    let requestedCanvasSize = scaled - (scaled % 2)

    let canvasExists = colorA != nil && colorB != nil && colorMid != nil
        && heightWetA != nil && heightWetB != nil && heightWetMid != nil
        && velocityA != nil && velocityB != nil
        && dryColorA != nil && dryColorB != nil && dryColorMid != nil
        && substrateMid != nil
        && substrateA != nil && substrateB != nil && pigmentTexture != nil
        && materialTexture != nil && shadowTexture != nil && filmFluxTexture != nil
        && filmBaseTexture != nil

    let grow = requestedCanvasSize > canvasSize
    let shrink = requestedCanvasSize < canvasSize - max(2, canvasSize / 16)
    let canvasNeedsRebuild = !canvasExists || grow || shrink

    if canvasNeedsRebuild {
      guard rebuildCanvasTextures(size: requestedCanvasSize,
                                  preserveContent: canvasExists) else { return false }
    }
    let noiseNeedsRebuild = canvasNeedsRebuild || grainNoiseTexture == nil || fieldNoiseTexture == nil
    if noiseNeedsRebuild {
      guard rebuildNoiseTextures(size: canvasSize) else { return false }
    }

    let displayNeedsRebuild = displayTextures.count != 2
        || displayWidth != lastDisplayWidth
        || displayHeight != lastDisplayHeight

    if displayNeedsRebuild {
      guard rebuildDisplayTexture(width: displayWidth, height: displayHeight) else { return false }

      pigmentFullRefreshFrames = max(pigmentFullRefreshFrames, 2)
    }

    if noiseNeedsRebuild || displayNeedsRebuild {
      residencySet.commit()
    }

    return true
  }

  private struct WarmUpTextures {
    let color: [MTLTexture]
    let heightWet: [MTLTexture]
    let velocity: MTLTexture
    let display: MTLTexture
    let dryColor: [MTLTexture]
    let substrate: [MTLTexture]
    let flux: MTLTexture, base: MTLTexture
  }

  private func makeWarmUpTextures() -> WarmUpTextures? {
    let colDesc = Self.makeCanvasDescriptor(width: 64, height: 64)
    let hwDesc = Self.makeHeightWetDescriptor(width: 64, height: 64)
    let velDesc = Self.makeVelocityDescriptor(width: 64, height: 64)
    let dispDesc = Self.makeDisplayDescriptor(width: 64, height: 64)
    let dryDesc = Self.makeDryColorDescriptor(width: 64, height: 64)
    let fluxDesc = Self.makeFilmDescriptor(format: .rg16Float, width: 64, height: 64)
    let baseDesc = Self.makeFilmDescriptor(format: .r16Float, width: 64, height: 64)

    guard let warmUpColorA = device.makeTexture(descriptor: colDesc),
          let warmUpColorB = device.makeTexture(descriptor: colDesc),
          let hwA = device.makeTexture(descriptor: hwDesc),
          let hwB = device.makeTexture(descriptor: hwDesc),
          let vel = device.makeTexture(descriptor: velDesc),
          let disp = device.makeTexture(descriptor: dispDesc),
          let dcA = device.makeTexture(descriptor: dryDesc),
          let dcB = device.makeTexture(descriptor: dryDesc),
          let warmUpSubstrateA = device.makeTexture(descriptor: dryDesc),
          let warmUpSubstrateB = device.makeTexture(descriptor: dryDesc),
          let flux = device.makeTexture(descriptor: fluxDesc),
          let base = device.makeTexture(descriptor: baseDesc) else { return nil }

    return WarmUpTextures(color: [warmUpColorA, warmUpColorB],
                          heightWet: [hwA, hwB],
                          velocity: vel,
                          display: disp,
                          dryColor: [dcA, dcB],
                          substrate: [warmUpSubstrateA, warmUpSubstrateB],
                          flux: flux, base: base)
  }

  private func encodeWarmUpPasses(encoder: GPUComputeEncoder,
                                  tex: WarmUpTextures, selfTestResults: MTLBuffer?,
                                  paletteMixResults: MTLBuffer?) {
    let canvasColor = Self.canvasColor
    let params = AbExParams(
      canvas: SIMD4(canvasColor.x, canvasColor.y, canvasColor.z, 0),
      config: SIMD4(0, 1, 0, 10),
      camera: SIMD4(0, 0, 1, 0),
      atmosphere: .zero)

    let warmUpRegion = CanvasRegion(originX: 0, originY: 0, width: 64, height: 64)
    renderFilm(encoder: encoder, heightWet: tex.heightWet[0], flux: tex.flux, base: tex.base,
               params: params, region: warmUpRegion)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    renderPaint(encoder: encoder,
                colorIn: tex.color[0], colorOut: tex.color[1],
                hwIn: tex.heightWet[0], hwOut: tex.heightWet[1],
                flux: tex.flux, base: tex.base,
                velocityIn: tex.velocity,
                dryColorIn: tex.dryColor[0], dryColorOut: tex.dryColor[1],
                substrateIn: tex.substrate[0], substrateOut: tex.substrate[1],
                params: params, strokes: [],
                tileMap: TileMap.empty,
                region: warmUpRegion)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    renderCompose(encoder: encoder,
                  color: tex.color[1], heightWet: tex.heightWet[1],
                  dryColor: tex.dryColor[1],
                  substrate: tex.substrate[1],
                  output: tex.display, params: params)
    if let selfTestBuffer = selfTestResults {
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      encodeMixboxSelfTest(encoder: encoder, results: selfTestBuffer)
    }
    if let paletteMixBuffer = paletteMixResults {
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      encodePaletteMixes(encoder: encoder, results: paletteMixBuffer)
    }
  }

  func warmUpGPU() {
    guard let tex = makeWarmUpTextures() else { return }
    let dummies = tex.color + tex.heightWet + [tex.velocity, tex.display, tex.flux, tex.base]
                + tex.dryColor + tex.substrate
    for dummy in dummies { residencySet.addAllocation(dummy) }
    let selfTestResults = makeMixboxSelfTestBuffer()
    if let selfTestBuffer = selfTestResults { residencySet.addAllocation(selfTestBuffer) }
    let paletteMixResults = makePaletteMixBuffer()
    if let paletteMixBuffer = paletteMixResults { residencySet.addAllocation(paletteMixBuffer) }
    residencySet.commit()

    let warmupFrame: UInt64 = 1
    let idx = Int(warmupFrame % Self.maxFramesInFlight)
    let allocator = commandAllocators[idx]
    currentUniformBuffer = uniformBuffers[idx]
    allocator.reset()
    uniformOffset = 0

    commandBuffer.beginCommandBuffer(allocator: allocator)
    commandBuffer.useResidencySet(residencySet)
    guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
    encoder.setArgumentTable(argumentTable)

    encodeWarmUpPasses(encoder: encoder, tex: tex, selfTestResults: selfTestResults,
                       paletteMixResults: paletteMixResults)

    encoder.endEncoding()
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: warmupFrame)
    frameNumber = warmupFrame

    let completed = sharedEvent.wait(untilSignaledValue: warmupFrame, timeoutMS: 1000)
    if let selfTestBuffer = selfTestResults {
      if completed { reportMixboxSelfTest(results: selfTestBuffer) }
      residencySet.removeAllocation(selfTestBuffer)
    }
    if let paletteMixBuffer = paletteMixResults {
      if completed { readPaletteMixes(results: paletteMixBuffer) }
      residencySet.removeAllocation(paletteMixBuffer)
    }
    for dummy in dummies { residencySet.removeAllocation(dummy) }
    residencySet.commit()
  }
}

#endif
