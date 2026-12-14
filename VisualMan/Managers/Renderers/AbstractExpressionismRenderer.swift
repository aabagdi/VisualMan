//
//  AbstractExpressionismRenderer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/23/26.
//

#if !targetEnvironment(simulator)
import Metal
import os
import QuartzCore

struct AbExParams {
  var canvas: SIMD4<Float>
  var config: SIMD4<Float>
  var camera: SIMD4<Float>
  var atmosphere: SIMD4<Float>
}

enum AbExStrokeType: Int {
  case gestural = 0
  case wash = 1
  case splatter = 2
  case pollockTrail = 3
  case knife = 4
  case scumble = 5
  case line = 6

  var shaderValue: Float { Float(rawValue) }
}

struct AbExStroke {
  var posAngle: SIMD4<Float>
  var sizeOpacity: SIMD4<Float>
  var color: SIMD4<Float>
  var animation: SIMD4<Float>

  var type: AbExStrokeType { AbExStrokeType(rawValue: Int(sizeOpacity.w)) ?? .gestural }
}

@MainActor
final class AbstractExpressionismRenderer: MetalVisualizerRenderer {
  let device: MTLDevice
  let commandQueue: GPUCommandQueue

  var paintPipeline: MTLComputePipelineState
  var filmPipeline: MTLComputePipelineState
  var composePipeline: MTLComputePipelineState
  var velocityPipeline: MTLComputePipelineState
  var resamplePipeline: MTLComputePipelineState
  var pigmentPipeline: MTLComputePipelineState
  var mixboxSelfTestPipeline: MTLComputePipelineState
  var paletteMixPipeline: MTLComputePipelineState
  var noiseBakePipeline: MTLComputePipelineState

  var pendingResample: Bool = false
  var resampleColorSrc: MTLTexture?
  var resampleHeightWetSrc: MTLTexture?
  var resampleDryColorSrc: MTLTexture?
  var resampleSubstrateSrc: MTLTexture?

  var time: Float = 0
  var frameDt: Float = 1.0 / 60.0
  var lastFrameTime: CFTimeInterval = 0
  var frameClock: () -> CFTimeInterval = { CACurrentMediaTime() }
  var wallClock: Float = 0

  var envelope: SIMD3<Float> = .zero
  var slowEnvelope: SIMD3<Float> = .zero

  var lastGesturalTime: Float = -10
  var lastWashTime: Float = -10
  var lastSplatterTime: Float = -10
  var lastKnifeTime: Float = -10
  var lastPollockTime: Float = -10
  var lastScumbleTime: Float = -10

  var paintTestClock: Float = 0
  var paintTestEventIndex: Int = 0
  var paintTestStatus: String = "Paint test starting…"
  var paintTestDryMultiplier: Float = 1
  var framesSinceSmear: Int = 999
  var pollockEventCounter: Int = 0
  var splatCounter: UInt32 = 0
  var strokeSeed: UInt32 = 0
  var isFirstFrame: Bool = true

  var songSeed: Float = Float.random(in: 0..<1000)
  var pigmentWeights: [Float] = []
  var pigmentWeightsSeed: Float = -1
  var paletteMixes: [SIMD3<Float>] = []

  var cameraPhase: Float = 0

  var currentGestureRemaining: Int = 0
  var currentGestureAngle: Float = 0
  var currentGestureCenter: SIMD2<Float> = .zero
  var currentGestureStarted: Float = 0
  var currentGestureSpan: Float = 0.30
  static let gestureTimeoutSeconds: Float = 2.0

  static let flowGridSize: Int = 32
  static let flowDecayPerFrame: Float = 0.985
  static let flowDepositWeight: Float = 0.4
  static let flowMaxBlend: Float = 0.7

  var flowField: [SIMD2<Float>] = Array(
    repeating: .zero,
    count: AbstractExpressionismRenderer.flowGridSize
         * AbstractExpressionismRenderer.flowGridSize)

  static let densityGridSize: Int = 32
  static let densityDecayPerFrame: Float = 0.992
  static let densityDepositWeight: Float = 0.50
  static let densityMaxBias: Float = 0.65

  var densityGrid: [Float] = Array(
    repeating: 0,
    count: AbstractExpressionismRenderer.densityGridSize
         * AbstractExpressionismRenderer.densityGridSize)

  var paintedGrid: [Float] = Array(
    repeating: 0,
    count: AbstractExpressionismRenderer.densityGridSize
         * AbstractExpressionismRenderer.densityGridSize)

  static let canvasColor = AbstractExpressionismRenderer.srgbToLinear(
    SIMD3<Float>(0.95, 0.92, 0.87))
  static let canvasRenderScale: Float = 0.85
  static let maxStrokesPerFrame: Int = 9
  static let maxFramesInFlight: UInt64 = 3

  var commandAllocators = [GPUCommandAllocator]()
  var commandBuffer: GPUCommandBuffer
  var argumentTables: [GPUArgumentTable]
  var uniformBuffers = [MTLBuffer]()
  var uniformOffset: Int = 0
  static let uniformBufferSize: Int = 65536
  let sharedEvent: MTLSharedEvent
  var frameNumber: UInt64 = 0
  let residencySet: GPUResidencySet
  nonisolated static let logger = Logger(subsystem: "com.VisualMan",
                                         category: "AbstractExpressionismRenderer")

  var currentUniformBuffer: MTLBuffer

  var colorA: MTLTexture?
  var colorB: MTLTexture?
  var heightWetA: MTLTexture?
  var heightWetB: MTLTexture?
  var colorMid: MTLTexture?
  var heightWetMid: MTLTexture?
  var velocityA: MTLTexture?
  var velocityB: MTLTexture?

  var dryColorA: MTLTexture?
  var dryColorB: MTLTexture?
  var dryColorMid: MTLTexture?
  var substrateMid: MTLTexture?

  var substrateA: MTLTexture?
  var substrateB: MTLTexture?

  var displayTextures: [MTLTexture] = []

  static let cullHiddenCanvas = true
  var fullCanvasFramesRemaining: Int = 0
  static let cameraMaxPan = SIMD2<Float>(0.015 + 0.006, 0.010 + 0.005)
  static let cameraMinZoom: Float = 1.0 - 0.020 - 0.008

  var mixboxLUT: MTLTexture?
  var crackTexture: MTLTexture?

  var pigmentTexture: MTLTexture?
  var materialTexture: MTLTexture?
  var shadowTexture: MTLTexture?
  var filmFluxTexture: MTLTexture?
  var filmBaseTexture: MTLTexture?
  var grainNoiseTexture: MTLTexture?
  var fieldNoiseTexture: MTLTexture?
  var noiseBakePending = false
  var pigmentFullRefreshFrames: Int = 0
  var pigmentBandIndex: Int = 0
  var pigmentDirtyTiles: [UInt8] = []
  var pigmentRegionsThisFrame: [CanvasRegion] = []
  var recentSplats: [SIMD2<Float>] = []

  var gpuTiming: GPUTiming?

  var canvasSize: Int = 0
  var lastDisplayWidth: Int = 0
  var lastDisplayHeight: Int = 0

  var currentIsA: Bool = true
  var displayIsA: Bool = true
  var paintDt: Float = 1.0 / 60.0
  var skippedPaintDt: Float = 0
  var lastFrameSkippedPaint = false
  var smearDirtyHistory: [SIMD4<Float>] = []

  var resumeSuppressionRemaining: Float = 0
  var resumeFadeIn: Float = 1.0
  static let resumeFadeDuration: Float = 0.8

  var isPlaying: Bool = true

  var displayHeadroom: Float = 1
  var outputCeiling: Float = 1

  var pendingClearFrames: Int = 0

  struct AnimatingStroke {
    var stroke: AbExStroke
    var previousElapsed: Float
    var elapsed: Float
    var duration: Float
  }
  var animatingStrokes: [AnimatingStroke] = []
  static let knifeAnimationSeconds: Float = 14.0 / 60.0
  static let gesturalAnimationSeconds: Float = 12.0 / 60.0
  static let scumbleAnimationSeconds: Float = 20.0 / 60.0
  static let washAnimationSeconds: Float = 40.0 / 60.0
  static let animationExtensionSeconds: Float = 8.0 / 60.0
  static let maxAnimatingStrokes: Int = 5

  var pendingTextureReleases: [(frame: UInt64, texture: MTLTexture)] = []

  struct CPUTextureData: Sendable {
    let mixboxLUT: [UInt8]
    let crack: [UInt8]
  }

  static func create(device: MTLDevice, pipelines compiled: Pipelines? = nil) async -> AbstractExpressionismRenderer? {
    let needsCompile = compiled == nil
    async let fresh = needsCompile ? await compilePipelines(device: device) : nil
    async let textureData = makeCPUTextureData()
    let freshPipelines = await fresh
    guard let pipelines = compiled ?? freshPipelines,
          let textureData = await textureData else { return nil }
    guard let renderer = AbstractExpressionismRenderer(
      device: device, pipelines: pipelines, textureData: textureData
    ) else {
      return nil
    }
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

  @concurrent
  nonisolated private static func makeCPUTextureData() async -> CPUTextureData? {
    async let crack = makeCrackPixels()
    guard let lut = makeMixboxLUTPixels() else { return nil }
    return CPUTextureData(mixboxLUT: lut, crack: await crack)
  }

  private init?(device: MTLDevice, pipelines: Pipelines, textureData: CPUTextureData) {
    guard let commandQueue = GPUCommandQueue(device: device),
          let commandBuffer = commandQueue.makeCommandBuffer(device: device),
          let sharedEvent = device.makeSharedEvent() else { return nil }
    sharedEvent.signaledValue = 0

    guard let allocsAndBufs = Self.createAllocatorsAndBuffers(device: device) else { return nil }
    let commandAllocators = allocsAndBufs.allocators
    let uniformBuffers = allocsAndBufs.buffers
    guard let firstUniformBuffer = uniformBuffers.first else { return nil }
    guard let argumentTables = Self.createArgumentTables(device: device) else { return nil }

    guard let residencySet = GPUResidencySet(device: device, initialCapacity: 10) else { return nil }

    self.device = device
    self.commandQueue = commandQueue
    self.commandBuffer = commandBuffer
    self.sharedEvent = sharedEvent
    self.commandAllocators = commandAllocators
    self.uniformBuffers = uniformBuffers
    self.currentUniformBuffer = firstUniformBuffer
    self.argumentTables = argumentTables
    self.paintPipeline   = pipelines.paint
    self.filmPipeline = pipelines.film
    self.composePipeline = pipelines.compose
    self.velocityPipeline = pipelines.velocity
    self.resamplePipeline = pipelines.resample
    self.pigmentPipeline = pipelines.pigment
    self.mixboxSelfTestPipeline = pipelines.mixboxSelfTest
    self.paletteMixPipeline = pipelines.paletteMixes
    self.noiseBakePipeline = pipelines.noiseBake
    self.residencySet = residencySet

    guard let lut = Self.makeMixboxLUT(device: device, pixels: textureData.mixboxLUT) else { return nil }
    self.mixboxLUT = lut
    self.crackTexture = Self.makeCrackTexture(device: device, pixels: textureData.crack)
    self.gpuTiming = GPUTiming.makeIfRequested(device: device)

    configureResidencySet()
  }

  func prepareForResume() {
    lastFrameTime = 0
    resumeSuppressionRemaining = Self.resumeFadeDuration
    resumeFadeIn = 0
    envelope = .zero
    slowEnvelope = .zero
    songSeed = Float.random(in: 0..<1000)
    cameraPhase = 0
  }
}

#endif
