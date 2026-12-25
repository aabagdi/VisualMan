//
//  TechnicolorGasRenderer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

enum TechnicolorGasSolver: String, CaseIterable {
  case pressureMultigrid = "V-grid solver (more realistic)"
  case jacobi = "Jacobi solver (more efficient)"
}

#if !targetEnvironment(simulator)
import Metal
import os
import QuartzCore

struct SplatParams {
  var position: SIMD2<Float>
  var radius: Float
  var clearing: Float = 0
  var value: SIMD3<Float>
  var weight: Float = 0
  var clumpOffset: SIMD2<Float> = .zero
  var clumpValue: SIMD3<Float> = .zero

  init(position: SIMD2<Float>, value: SIMD3<Float>, radius: Float, weight: Float = 0,
       clearing: Float = 0, clumpOffset: SIMD2<Float> = .zero, clumpValue: SIMD3<Float> = .zero) {
    self.position = position
    self.value = value
    self.radius = radius
    self.weight = weight
    self.clearing = clearing
    self.clumpOffset = clumpOffset
    self.clumpValue = clumpValue
  }
}

struct SplatBatchParams {
  var velocityMode: UInt32
  var clumping: Float
  var clumpScale: Float
  var clumpHue: Float
}

struct FrameUniforms {
  var bass: Float
  var mid: Float
  var high: Float
  var time: Float
  var frameDt: Float
  var taaBlend: Float
  var historyValid: UInt32
  var bloom: Float
  var shading: Float
  var detail: Float
  var jitter: Float
  var thinFade: Float
  var technicolorPresence: Float
  var technicolorNeutralReach: Float
  var technicolorLampGain: Float
  var technicolorCeiling: Float
  var technicolorTheme: SIMD4<Float>
  var technicolorMisregistration: SIMD4<Float>
  var technicolorMisregistrationWarp: SIMD4<Float>
  var technicolorGateWeave: SIMD4<Float>
  var technicolorGateJump: SIMD4<Float>
  var technicolorHalation: SIMD4<Float>
  var technicolorGrain: SIMD4<Float>
  var technicolorDepth: SIMD4<Float>
  var technicolorPrint: SIMD4<Float>
  var technicolorSoftness: SIMD4<Float>
}

struct CloudUniforms {
  var advectStep: Float
  var regrow: Float
  var time: Float
  var billow: Float
  var billowScale: Float
  var shadow: Float
  var relief: Float
  var cavity: Float
  var ambient: Float
  var sun: Float
  var thickness: Float
  var vortexLift: Float
  var vortexPresence: Float
  var lobes: Float
  var lobeScale: Float
  var lobeRoll: Float
  var lobeGrip: Float
  var lobeHeight: Float
}

struct DyeMapUniforms {
  var gridSize: SIMD2<Float>
  var traceLimits: SIMD2<Float>
  var advectionDt: Float
  var strayCells: Float
}

struct VortexUniforms {
  var cells: Float
  var floor: Float
  var cap: Float
  var swirlScale: Float
}

@MainActor
final class TechnicolorGasRenderer: MetalVisualizerRenderer {
  let device: MTLDevice
  let commandQueue: GPUCommandQueue

  nonisolated static let logger = Logger(subsystem: "com.VisualMan", category: "TechnicolorGasRenderer")

  static let simulationCellBudget: Int = 960_000
  static let gridAlignment: Int = 32
  static let minGridDimension: Int = 128
  static let maxGridDimension: Int = 2048
  var gridWidth: Int
  var gridHeight: Int
  var gridAspect: Float = 1
  var gridDetail: Float = 1
  var gridRebuildRetry = RetryBackoff()
  var gridWaitMS: (first: UInt64, retry: UInt64) = (1000, 250)
  var makeGridTextures: (MTLDevice, Int, Int) -> Textures? = { createTextures(device: $0, width: $1, height: $2) }
  var beginGridFrame: (TechnicolorGasRenderer) -> GPUComputeEncoder? = { $0.beginFrame() }
  var simulationDetail: Float = 1

  let pipelines: Pipelines

  var solver: TechnicolorGasSolver = .pressureMultigrid

  var velocityA: MTLTexture
  var velocityB: MTLTexture
  var packedVelocityViews: [MTLTexture] = []
  var pressure: MTLTexture
  var divergenceTexture: MTLTexture
  var dyeA: MTLTexture
  var dyeB: MTLTexture
  var dyeC: MTLTexture
  var dye0: MTLTexture
  var dyeSoft: MTLTexture
  var dyePsiA: MTLTexture
  var dyePsiB: MTLTexture
  var dyePhiA: MTLTexture
  var dyePhiB: MTLTexture
  var bloomA: MTLTexture
  var bloomB: MTLTexture
  var bloomMidA: MTLTexture
  var bloomLoA: MTLTexture
  var halationA: MTLTexture
  var halationB: MTLTexture
  var psiA: MTLTexture
  var psiB: MTLTexture
  var flowMapStartVelocity: MTLTexture
  var dyeVelocityA: MTLTexture
  var dyeVelocityB: MTLTexture
  var vortexFlowA: MTLTexture
  var vortexFlowB: MTLTexture
  var vortexField: MTLTexture
  var turbulence: TexturePair
  var cloudBillow: TexturePair
  var cloudDensity: [MTLTexture]
  var cloudLight: MTLTexture

  var mgPressure: [MTLTexture]
  var mgCorrected: [MTLTexture]
  var mgRHS: [MTLTexture]

  let technicolorLUT: MTLTexture
  let technicolorGrain: MTLTexture

  let stretchStatsBuffer: MTLBuffer
  static let stretchStatsStride: Int = 32 + 16 * swirlCount
  var lastStretchedFraction: Float = 0
  var lastFastFraction: Float = 0
  var lastDyeStrayFraction: Float = 0
  var statsLogCountdown: Int = 0

  static let renderScale: Float = 0.75

  var time: Float = 0
  var projectorTime: Float = 0
  var gateJump = SIMD2<Float>(0, 0)
  var gateStep = SIMD2<Float>(0, 0)
  var gateJumpIndex = -1
  var grainShift = SIMD2<Float>(0, 0)
  var grainIndex = -1
  var pictureLight: Float = 0
  var breathLight: Float = 0
  var breathFocus: Float = 0
  var breathPop: Float = 0
  var breathPopDue: Float = 0
  var frameDt: Float = 1.0 / 60.0
  private var lastFrameTime: CFTimeInterval = 0
  var frameClock: () -> CFTimeInterval = { CACurrentMediaTime() }
  private var smoothedBass: Float = 0
  private var smoothedMid: Float = 0
  var bassBand = BandDynamics()
  var midBand = BandDynamics()
  var highBand = BandDynamics()
  var expansionSources: [SIMD4<Float>] = []
  var freshSources: [SIMD4<Float>] = []
  var swirls = SwirlField()
  var dynamicsWarm: Bool = false
  var lastExcitement: Float = 0
  var wobblePhase: Float = 0
  var jetTravel = [SIMD2<Float>](repeating: .zero, count: TechnicolorGasRenderer.jetCount)

  var resumeSuppressionRemaining: Float = 0
  let jacobiIterations: Int = 16

  static let maxFramesInFlight: UInt64 = 3
  var commandAllocators = [GPUCommandAllocator]()
  var commandBuffer: GPUCommandBuffer
  var argumentTables: [GPUArgumentTable]
  var uniformBuffers = [MTLBuffer]()
  var uniformOffset: Int = 0
  static let uniformBufferSize: Int = 16384
  let sharedEvent: MTLSharedEvent
  var frameNumber: UInt64 = 0
  let residencySet: GPUResidencySet

  var taaHistoryA: MTLTexture?
  var taaHistoryB: MTLTexture?
  var taaExposure: MTLTexture?
  var grainedFrame: MTLTexture?
  var taaHistoryValid: Bool = false
  var taaHistoryWidth: Int = 0
  var taaHistoryHeight: Int = 0
  let taaBlendFactor: Float = 0.85

  var displayHeadroom: Float = 1
  var technicolorCeiling: Float = 1
  var pendingTAAHistoryReleases = [(frame: UInt64, texture: MTLTexture)]()

  lazy var frameUniformsAddress = GPUBufferAddress(currentUniformBuffer)
  var framesSinceReinit: Int = TechnicolorGasRenderer.reinitMaxInterval
  var stepSinceReinit: Float = 0
  var framesSinceDyeReinit: Int = TechnicolorGasRenderer.dyeMapMaxInterval

  var gpuTiming: GPUTiming?

  var forceSplats = [SplatParams]()
  var dyeSplats = [SplatParams]()

  var currentUniformBuffer: MTLBuffer

  static func create(device: MTLDevice, pipelines compiled: Pipelines? = nil) async -> TechnicolorGasRenderer? {
    let fresh = compiled == nil ? await compilePipelines(device: device) : nil
    guard let pipelines = compiled ?? fresh,
          let resources = makeResources(device: device) else { return nil }
    let renderer = TechnicolorGasRenderer(device: device, pipelines: pipelines, resources: resources)
    renderer.configureResidencySet()
    renderer.gpuTiming = GPUTiming.makeIfRequested(device: device)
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

  private init(device: MTLDevice, pipelines: Pipelines, resources: Resources) {
    let textures = resources.textures
    self.device = device
    self.commandQueue = resources.commandQueue
    self.commandBuffer = resources.commandBuffer
    self.sharedEvent = resources.sharedEvent
    self.commandAllocators = resources.allocators
    self.uniformBuffers = resources.uniformBuffers
    self.currentUniformBuffer = resources.firstUniformBuffer
    self.argumentTables = resources.argumentTables
    self.pipelines = pipelines
    self.gridWidth = resources.gridSize
    self.gridHeight = resources.gridSize
    self.velocityA = textures.velocityA
    self.velocityB = textures.velocityB
    self.pressure = textures.pressure
    self.divergenceTexture = textures.divergence
    self.dyeA = textures.dyeA
    self.dyeB = textures.dyeB
    self.dyeC = textures.dyeC
    self.dye0 = textures.dye0
    self.dyeSoft = textures.dyeSoft
    self.dyePsiA = textures.dyePsiA
    self.dyePsiB = textures.dyePsiB
    self.dyePhiA = textures.dyePhiA
    self.dyePhiB = textures.dyePhiB
    self.bloomA = textures.bloomA
    self.bloomB = textures.bloomB
    self.bloomMidA = textures.bloomMidA
    self.bloomLoA = textures.bloomLoA
    self.halationA = textures.halationA
    self.halationB = textures.halationB
    self.psiA = textures.psiA
    self.psiB = textures.psiB
    self.flowMapStartVelocity = textures.flowMapStartVelocity
    self.dyeVelocityA = textures.dyeVelocityA
    self.dyeVelocityB = textures.dyeVelocityB
    self.vortexFlowA = textures.vortexFlowA
    self.vortexFlowB = textures.vortexFlowB
    self.vortexField = textures.vortexField
    self.turbulence = textures.turbulence
    self.cloudBillow = textures.cloudBillow
    self.cloudDensity = textures.cloudDensity
    self.cloudLight = textures.cloudLight
    self.mgPressure = textures.mgPressure
    self.mgCorrected = textures.mgCorrected
    self.mgRHS = textures.mgRHS
    self.technicolorLUT = resources.technicolorLUT
    self.technicolorGrain = resources.technicolorGrain
    self.stretchStatsBuffer = resources.stretchStatsBuffer
    self.residencySet = resources.residencySet
  }

  func prepareForResume() {
    lastFrameTime = 0
    resumeSuppressionRemaining = 0.5
  }

  func setDisplayHeadroom(_ headroom: Float) {
    displayHeadroom = headroom
  }

  func setSimulationDetail(_ detail: Float) {
    simulationDetail = detail
  }

  func encodeFrame(bass: Float,
                   mid: Float,
                   high: Float,
                   drawableWidth: Int,
                   drawableHeight: Int) -> MTLTexture? {
    let outWidth = max(1, Int((Float(drawableWidth) * Self.renderScale).rounded()))
    let outHeight = max(1, Int((Float(drawableHeight) * Self.renderScale).rounded()))

    ensureSimulationGrid(drawableWidth: drawableWidth, drawableHeight: drawableHeight)

    ensureTAAHistory(width: outWidth, height: outHeight)
    guard taaHistoryA != nil, taaHistoryB != nil else { return nil }

    let now = frameClock()
    if lastFrameTime == 0 {
      frameDt = 0
    } else {
      let rawGap = now - lastFrameTime
      frameDt = Float(max(1.0 / 240.0, min(1.0 / 30.0, rawGap)))
      if rawGap > 0.1 {
        taaHistoryValid = false
      }
    }
    lastFrameTime = now

    let bassTau: Float = bass > smoothedBass ? 0.04 : 0.15
    let midTau: Float = mid  > smoothedMid  ? 0.05 : 0.18
    smoothedBass += (bass - smoothedBass) * (1 - exp(-frameDt / bassTau))
    smoothedMid  += (mid  - smoothedMid)  * (1 - exp(-frameDt / midTau))

    resumeSuppressionRemaining = max(0, resumeSuppressionRemaining - frameDt)

    let timeStep = frameDt * (1.0 + smoothedBass * 0.5 + smoothedMid * 0.3)
    time += timeStep
    projectorTime += frameDt
    wobblePhase += timeStep * (1.0 + Self.excitementWobbleGain * lastExcitement)

    guard let historyA = taaHistoryA,
          let historyB = taaHistoryB,
          let grainedFrame,
          let encoder = beginFrame() else { return nil }

    encoder.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)

    advanceGateJump(outWidth: outWidth, outHeight: outHeight)
    advanceGrain()
    advanceBreath()

    let writeB = (frameNumber & 1) == 0
    let historyIn = writeB ? historyA : historyB
    let historyOut = writeB ? historyB : historyA

    runSimulationPass(encoder: encoder, bass: bass, mid: mid, high: high,
                      historyIn: historyIn, historyOut: historyOut)

    taaHistoryValid = true

    encoder.barrier(afterStages: .dispatch, beforeQueueStages: .fragment)
    encoder.endEncoding()

    return grainedFrame
  }
}

#endif
