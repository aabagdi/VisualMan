//
//  LiquidLightRenderer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/7/26.
//

#if !targetEnvironment(simulator)
import Metal
import os
import QuartzCore

@MainActor
final class LiquidLightRenderer: MetalVisualizerRenderer {
  let device: MTLDevice
  let commandQueue: GPUCommandQueue

  var seedPipeline: MTLComputePipelineState
  var resamplePipeline: MTLComputePipelineState
  var advectPipeline: MTLComputePipelineState
  var reduceTilesPipeline: MTLComputePipelineState
  var reduceFinalPipeline: MTLComputePipelineState
  var relaxPipeline: MTLComputePipelineState
  var probePipeline: MTLComputePipelineState
  var renderPipeline: MTLComputePipelineState
  var feedbackPipeline: MTLComputePipelineState
  var blurPipeline: MTLComputePipelineState
  let flowPipelines: FlowPipelines
  let wavePipelines: WavePipelines
  let stirPipeline: MTLComputePipelineState

  var time: Float = 0
  var frameDt: Float = 1.0 / 60.0
  var lastFrameTime: CFTimeInterval = 0
  var frameClock: () -> CFTimeInterval = { CACurrentMediaTime() }
  var wallClock: Float = 0
  var smoothedSpeed: Float = 0.25

  var envelope: SIMD3<Float> = .zero
  var slowEnvelope: SIMD3<Float> = .zero

  var tiltPhase: Float = 0
  var tiltAxis: Float = 0.6
  var lastPressBass: Float = 0

  var deviceTilt: SIMD2<Float> = .zero
  var twist = DishTwist()
  var pull: SIMD2<Float> = .zero
  var slosh: SIMD2<Float> = .zero
  var sloshVelocity: SIMD2<Float> = .zero
  var flowTextures: FlowTextures?
  var flowWarm = false
  var waveTextures: WaveTextures?
  var waveCarryOver: MTLTexture?
  var pendingImpacts: [WaveImpact] = []
  var pooled: Float = 0
  var fingers: [StirringFinger] = []
  var stirred: Float = 0

  var smoothedBass: Float = 0
  var lastDropWallTime: Float = -10
  var nextDripWallTime: Float = 1.5
  var pipettePos: SIMD2<Float> = .zero
  var pipetteLayer: Int = 0
  var lastPipetteMoveWallTime: Float = -10
  var nextPipetteMoveWallTime: Float = 0
  var drops: [SIMD4<Float>] = Array(repeating: SIMD4<Float>(0, 0, -1, 0), count: 4)
  var dropSizes: [Float] = Array(repeating: 0.05, count: 4)
  var dropSwellGains: [Float] = Array(repeating: 1, count: 4)
  var nextDropSlot: Int = 0

  static let maxFramesInFlight: UInt64 = 3
  var commandAllocators = [GPUCommandAllocator]()
  var commandBuffer: GPUCommandBuffer
  var argumentTables: [GPUArgumentTable]
  var uniformBuffers = [MTLBuffer]()
  var uniformOffset: Int = 0
  static let uniformBufferSize: Int = 8192
  let sharedEvent: MTLSharedEvent
  var frameNumber: UInt64 = 0
  let residencySet: GPUResidencySet
  nonisolated static let logger = Logger(subsystem: "com.VisualMan", category: "LiquidLightRenderer")

  var currentUniformBuffer: MTLBuffer

  nonisolated static let reduceTileSize = 16
  nonisolated static let reduceGroupThreads = reduceTileSize * reduceTileSize
  static let maxReduceTiles = 4096
  let reduceTilesBuffer: MTLBuffer
  let lambdaBuffer: MTLBuffer
  let flowTallyBuffer: MTLBuffer
  static let probeCount = 5
  static let probeSlots = Int(maxFramesInFlight) + 1
  let probeBuffer: MTLBuffer

  var frameTextures: FrameTextures?
  var phaseCarryOver: MTLTexture?
  var lastDrawableWidth: Int = 0
  var lastDrawableHeight: Int = 0
  var historyValid: Bool = false
  var simValid: Bool = false
  var simWidth: Int = 0
  var simHeight: Int = 0

  var displayHeadroom: Float = 1
  var outputCeiling: Float = 1

  var resumeSuppressionRemaining: Float = 0

  var resumeFadeIn: Float = 1.0
  static let resumeFadeDuration: Float = 0.8

  var pendingTextureReleases: [(frame: UInt64, texture: MTLTexture)] = []

  static func create(device: MTLDevice, pipelines compiled: Pipelines? = nil) async -> LiquidLightRenderer? {
    let fresh = compiled == nil ? await compilePipelines(device: device) : nil
    guard let pipelines = compiled ?? fresh else { return nil }
    guard let renderer = LiquidLightRenderer(device: device, pipelines: pipelines) else { return nil }
    renderer.warmUpGPU()
    return renderer
  }

  @concurrent
  nonisolated static func compilePipelines(device: MTLDevice) async -> Pipelines? {
    guard let compiler = GPUPipelineCompiler(device: device) else {
      return nil
    }
    return createPipelines(device: device, compiler: compiler)
  }

  private init?(device: MTLDevice, pipelines: Pipelines) {
    guard let commandQueue = GPUCommandQueue(device: device),
          let commandBuffer = commandQueue.makeCommandBuffer(device: device),
          let sharedEvent = device.makeSharedEvent() else {
      return nil
    }
    sharedEvent.signaledValue = 0

    guard let allocatorsAndBuffers = Self.createAllocatorsAndBuffers(device: device) else { return nil }
    let commandAllocators = allocatorsAndBuffers.allocators
    let uniformBuffers = allocatorsAndBuffers.buffers
    guard let firstUniformBuffer = uniformBuffers.first else { return nil }

    guard let argumentTables = Self.createArgumentTables(device: device) else { return nil }

    guard let residencySet = GPUResidencySet(device: device, initialCapacity: 10) else {
      return nil
    }

    guard let scratch = Self.makeScratchBuffers(device: device) else { return nil }
    self.reduceTilesBuffer = scratch.tiles
    self.lambdaBuffer = scratch.lambda
    self.probeBuffer = scratch.probe
    self.flowTallyBuffer = scratch.flowTally

    self.device = device
    self.commandQueue = commandQueue
    self.commandBuffer = commandBuffer
    self.sharedEvent = sharedEvent
    self.commandAllocators = commandAllocators
    self.uniformBuffers = uniformBuffers
    self.currentUniformBuffer = firstUniformBuffer
    self.argumentTables = argumentTables
    self.seedPipeline = pipelines.seed
    self.resamplePipeline = pipelines.resample
    self.advectPipeline = pipelines.advect
    self.reduceTilesPipeline = pipelines.reduceTiles
    self.reduceFinalPipeline = pipelines.reduceFinal
    self.relaxPipeline = pipelines.relax
    self.probePipeline = pipelines.probe
    self.renderPipeline = pipelines.render
    self.feedbackPipeline = pipelines.feedback
    self.blurPipeline = pipelines.blur
    self.flowPipelines = pipelines.flow
    self.wavePipelines = pipelines.waves
    self.stirPipeline = pipelines.stir
    self.residencySet = residencySet

    configureResidencySet()
  }

  func ensureFrameTextures(width: Int, height: Int) -> FrameTextures? {
    if let existing = frameTextures, width == lastDrawableWidth, height == lastDrawableHeight {
      return existing
    }

    let sameAspect = lastDrawableHeight > 0
      && abs(Float(width) / Float(height) - Float(lastDrawableWidth) / Float(lastDrawableHeight)) < 0.02
    let upscale = Float(max(width, height)) / Float(max(lastDrawableWidth, lastDrawableHeight, 1))
    if let old = frameTextures, simValid, sameAspect, upscale < 1.4 {
      phaseCarryOver = old.phase[0]
    } else {
      phaseCarryOver = nil
    }

    for old in frameTextures?.all ?? [] {
      pendingTextureReleases.append((frame: frameNumber + 1, texture: old))
    }
    releaseFlowTextures()

    let simW = max(32, Int((Float(width) * Self.simScale / Self.renderScale).rounded()))
    let simH = max(32, Int((Float(height) * Self.simScale / Self.renderScale).rounded()))
    guard let textures = makeFrameTextures(width: width, height: height,
                                           simWidth: simW, simHeight: simH) else {
      frameTextures = nil
      phaseCarryOver = nil
      lastDrawableWidth = 0
      lastDrawableHeight = 0
      return nil
    }

    for tex in textures.all { residencySet.addAllocation(tex) }
    residencySet.commit()

    frameTextures = textures
    historyValid = false
    simValid = phaseCarryOver != nil
    simWidth = simW
    simHeight = simH
    lastDrawableWidth = width
    lastDrawableHeight = height
    return textures
  }

  private func encodeSimulation(encoder: GPUComputeEncoder,
                                textures: FrameTextures,
                                waves: WaveTextures,
                                audio: SIMD3<Float>) -> MTLTexture {
    var src = textures.phase[0]
    var dst = textures.phase[1]
    if let carried = phaseCarryOver {
      resamplePhase(encoder: encoder, phaseIn: carried, phaseOut: src)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      phaseCarryOver = nil
    } else if !simValid {
      seedPhase(encoder: encoder, phaseOut: src)
      simValid = true
      rememberVolume(encoder: encoder, phase: src, waves: waves)
    }

    stirPhase(encoder: encoder, phase: src, scratch: dst, waves: waves)
    flowPhase(encoder: encoder, phase: src, scratch: dst, waves: waves)
    advectPhase(encoder: encoder, phaseIn: src, phaseOut: dst, audio: audio)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    swap(&src, &dst)
    restoreVolume(encoder: encoder, phaseIn: src, phaseOut: dst, waves: waves)
    swap(&src, &dst)

    reduceMassMultiplier(encoder: encoder, phase: src)

    let relaxSteps = max(4, min(14, Int((frameDt * 60 * 7).rounded())))
    for step in 0..<relaxSteps {
      relaxPhase(encoder: encoder, phaseIn: src, phaseOut: dst, step: step)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      swap(&src, &dst)
    }

    probePipette(encoder: encoder, phase: src)

    if src !== textures.phase[0] {
      frameTextures = FrameTextures(intermediate: textures.intermediate,
                                    history: textures.history,
                                    final: textures.final,
                                    phase: [src, dst])
    }
    return src
  }

  func encodeFrame(bass: Float,
                   mid: Float,
                   high: Float,
                   drawableWidth: Int,
                   drawableHeight: Int) -> MTLTexture? {
    drainPendingReleases(&pendingTextureReleases)

    let smoothed = processAudio(bass: bass, mid: mid, high: high)

    let width = max(1, Int((Float(drawableWidth) * Self.renderScale).rounded()))
    let height = max(1, Int((Float(drawableHeight) * Self.renderScale).rounded()))
    guard let textures = ensureFrameTextures(width: width, height: height) else {
      return nil
    }

    guard let restingWaves = ensureWaveTextures(), let encoder = beginFrame() else { return nil }
    encoder.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)

    let waves = stepWaves(encoder: encoder, textures: restingWaves)

    let parity = Int(frameNumber & 1)
    let finalTex = textures.final[parity]
    let historyIn = textures.history[1 - parity]
    let historyOut = textures.history[parity]

    let phase = encodeSimulation(encoder: encoder, textures: textures, waves: waves, audio: smoothed)

    renderLiquidLight(encoder: encoder, output: textures.intermediate, phase: phase, waves: waves, audio: smoothed)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    renderFeedback(encoder: encoder, render: textures.intermediate,
                   historyIn: historyIn, historyOut: historyOut,
                   audio: smoothed, historyValid: historyValid)
    historyValid = true
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    renderBlur(encoder: encoder, input: historyOut, output: finalTex, audio: smoothed)

    encoder.barrier(afterStages: .dispatch, beforeQueueStages: .fragment)
    encoder.endEncoding()

    return finalTex
  }
}

#endif
