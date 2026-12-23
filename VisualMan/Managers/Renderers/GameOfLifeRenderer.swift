//
//  GameOfLifeRenderer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/12/26.
//

#if !targetEnvironment(simulator)
import Metal
import os
import QuartzCore

struct GameOfLifeStamp {
  var width: UInt32 = 0
  var height: UInt32 = 0
  var originX: UInt32 = 0
  var originY: UInt32 = 0
  var transform: UInt32 = 0
  var rows = InlineArray<40, UInt32>(repeating: 0)
}

struct GameOfLifeParams {
  var bass: Float
  var mid: Float
  var simWidth: UInt32
  var simHeight: UInt32
  var frameCount: UInt32
  var spawnRate: Float
  var lineBlend: Float = 1
  var lengthScale: Float = 1
  var tilt: SIMD2<Float> = .zero
  var cellSize = SIMD2<Float>(repeating: 1)
  var cellOrigin: SIMD2<Float> = .zero
  var lobeAxis = SIMD2<Float>(0.8, -0.6)
  var high: Float = 0
  var crowdLimit: Float = 0.25
  var stepElapsed: Float = 0
  var previousStepSpan: Float = 0
  var stamp = GameOfLifeStamp()
  var gunStamp = GameOfLifeStamp()
}

nonisolated let gameOfLifeLogger = Logger(subsystem: "com.VisualMan", category: "GameOfLifeRenderer")

@MainActor
final class GameOfLifeRenderer: MetalVisualizerRenderer {
  let device: MTLDevice
  let commandQueue: GPUCommandQueue

  var stepPipeline: MTLComputePipelineState
  var renderPipeline: MTLComputePipelineState
  var pressPipeline: MTLComputePipelineState
  var gapStepPipeline: MTLComputePipelineState
  var lineLoadPipeline: MTLComputePipelineState
  var warmthPipeline: MTLComputePipelineState
  var cellResponsePipeline: MTLComputePipelineState
  var bendGatherPipeline: MTLComputePipelineState
  var bendFilterPipeline: MTLComputePipelineState
  var bendApplyPipeline: MTLComputePipelineState

  static let longAxisCells: Int = 48
  static let minShortAxisCells: Int = 12
  static let maxLongAxisCells: Int = 192
  var simWidth: Int = 0
  var simHeight: Int = 0

  var simA: MTLTexture?
  var simB: MTLTexture?

  var gapA: MTLTexture?
  var gapB: MTLTexture?
  var pressTexture: MTLTexture?
  var lineLoadTexture: MTLTexture?
  var warmthA: MTLTexture?
  var warmthB: MTLTexture?
  var warmthActiveUntil: CFTimeInterval = 0
  var bendCoarse: MTLTexture?
  var bendDelta: MTLTexture?
  var cellResponseTexture: MTLTexture?
  var bendStepCount = 0
  var bendKernel = (lengthScale: Float(1), weights: PlateBendKernel.reference)
  var bendKernelTask: Task<Void, Never>?
  var buildingBendLengthScale: Float?
  var queuedBendLengthScale: Float?
  let viewTables: GameOfLifeViewTables
  var tilt: SIMD2<Float> = .zero
  var pixelsPerCentimetre: Float = 0
  var rippleTouches: [GameOfLifeRippleTouch] = []
  var lobeAxis = GameOfLifeRenderer.lobeAxisAtRest
  var rippleAccumulator: Float = 0
  var rippleActiveUntil: CFTimeInterval = 0

  var displayIntermediate: MTLTexture?
  var lastDrawableWidth: Int = 0
  var lastDrawableHeight: Int = 0
  private(set) var pendingTextureReleases: [(frame: UInt64, texture: MTLTexture)] = []

  var frameDt: Float = 1.0 / 60.0
  var lastFrameTime: CFTimeInterval = 0
  var frameClock: () -> CFTimeInterval = { CACurrentMediaTime() }

  var smoothedBass: Float = 0
  var smoothedMid: Float = 0
  var smoothedHigh: Float = 0
  var needsAudioReseed: Bool = true
  var pendingShouldStep: Bool = false

  static let baseStepSeconds: Float = 10.0 / 60.0
  static let minStepSeconds: Float = 6.0 / 60.0
  static let bassStepSpeedup: Float = 4.0 / 60.0
  static let quietCrowdLimit: Float = 0.10
  static let loudCrowdGain: Float = 0.30
  var stepAccumulator: Float = 0
  var simFrameCount: UInt32 = 0
  var gun = GameOfLifeGunState()

  static let maxFramesInFlight: UInt64 = 3
  var commandAllocators = [GPUCommandAllocator]()
  var commandBuffer: GPUCommandBuffer
  var argumentTables: [GPUArgumentTable]
  var uniformBuffers = [MTLBuffer]()
  var uniformOffset: Int = 0
  static let uniformBufferSize: Int = 4096
  let sharedEvent: MTLSharedEvent
  var frameNumber: UInt64 = 0
  let residencySet: GPUResidencySet

  var currentUniformBuffer: MTLBuffer

  private static var logger: Logger { gameOfLifeLogger }

  static func create(device: MTLDevice, pipelines compiled: Pipelines? = nil) async -> GameOfLifeRenderer? {
    async let warmed: Void = warmLookupTables()
    let fresh = compiled == nil ? await compilePipelines(device: device) : nil
    await warmed
    guard let pipelines = compiled ?? fresh else { return nil }
    guard let renderer = GameOfLifeRenderer(device: device, pipelines: pipelines) else { return nil }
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

    var allocators = [GPUCommandAllocator]()
    var buffers = [MTLBuffer]()
    for _ in 0..<Self.maxFramesInFlight {
      guard let allocator = GPUCommandAllocator(device: device),
            let buffer = device.makeBuffer(length: Self.uniformBufferSize, options: .storageModeShared) else {
        return nil
      }
      allocators.append(allocator)
      buffers.append(buffer)
    }
    guard let firstBuffer = buffers.first else { return nil }

    guard let argumentTables = GPUArgumentTable.makeTables(
      device: device, count: Int(Self.maxFramesInFlight), maxTextureBindCount: 8, maxBufferBindCount: 2
    ), let residencySet = GPUResidencySet(device: device, initialCapacity: 24),
          let viewTables = Self.makeViewTables(device: device) else {
      return nil
    }

    self.device = device
    self.commandQueue = commandQueue
    self.commandBuffer = commandBuffer
    self.sharedEvent = sharedEvent
    self.commandAllocators = allocators
    self.uniformBuffers = buffers
    self.currentUniformBuffer = firstBuffer
    self.argumentTables = argumentTables
    self.stepPipeline = pipelines.step
    self.renderPipeline = pipelines.render
    self.pressPipeline = pipelines.press
    self.gapStepPipeline = pipelines.gapStep
    self.lineLoadPipeline = pipelines.lineLoad
    self.warmthPipeline = pipelines.warmth
    self.cellResponsePipeline = pipelines.cellResponse
    self.bendGatherPipeline = pipelines.bendGather
    self.bendFilterPipeline = pipelines.bendFilter
    self.bendApplyPipeline = pipelines.bendApply
    self.residencySet = residencySet
    self.viewTables = viewTables

    for buf in uniformBuffers { residencySet.addAllocation(buf) }
    residencySet.addAllocation(viewTables.offTable)
    residencySet.addAllocation(viewTables.onTable)
    residencySet.commit()
    commandQueue.addResidencySet(residencySet)
  }

  deinit {
    bendKernelTask?.cancel()
  }

  func ensureSimTextures(drawableWidth: Int, drawableHeight: Int) {
    guard let (shortAxis, longAxis) = Self.gridCells(drawableWidth: drawableWidth,
                                                     drawableHeight: drawableHeight) else { return }

    if simA != nil, simB != nil, simWidth == shortAxis, simHeight == longAxis { return }

    if let old = simA { pendingTextureReleases.append((frame: frameNumber, texture: old)) }
    if let old = simB { pendingTextureReleases.append((frame: frameNumber, texture: old)) }
    simA = nil
    simB = nil

    simWidth = shortAxis
    simHeight = longAxis

    guard let textures = Self.createSimTextures(device: device, width: simWidth, height: simHeight) else {
      Self.logger.error("Failed to create adaptive sim textures")
      return
    }
    simA = textures.a
    simB = textures.b
    residencySet.addAllocation(textures.a)
    residencySet.addAllocation(textures.b)
    residencySet.commit()

    seedInitialState()
    rebuildRippleTextures()
  }

  private func rebuildRippleTextures() {
    for old in [gapA, gapB, pressTexture, lineLoadTexture, warmthA, warmthB, bendCoarse, bendDelta,
                cellResponseTexture] {
      if let old { pendingTextureReleases.append((frame: frameNumber, texture: old)) }
    }
    gapA = nil
    gapB = nil
    pressTexture = nil
    lineLoadTexture = nil
    warmthA = nil
    warmthB = nil
    bendCoarse = nil
    bendDelta = nil
    cellResponseTexture = nil
    bendStepCount = 0
    rippleAccumulator = 0
    rippleActiveUntil = 0
    lobeAxis = Self.lobeAxisAtRest
    warmthActiveUntil = 0

    guard let textures = Self.createRippleTextures(device: device,
                                                   width: simWidth * Self.rippleTexelsPerCell,
                                                   height: simHeight * Self.rippleTexelsPerCell),
          let lineLoad = Self.createLineLoadTexture(device: device, length: max(simWidth, simHeight)) else {
      Self.logger.error("Failed to create ripple textures")
      return
    }
    gapA = textures.gapA
    gapB = textures.gapB
    pressTexture = textures.press
    lineLoadTexture = lineLoad
    warmthA = textures.warmthA
    warmthB = textures.warmthB
    bendCoarse = textures.bendCoarse
    bendDelta = textures.bendDelta
    cellResponseTexture = textures.response
    residencySet.addAllocation(textures.response)
    residencySet.addAllocation(textures.bendCoarse)
    residencySet.addAllocation(textures.bendDelta)
    residencySet.addAllocation(lineLoad)
    residencySet.addAllocation(textures.warmthA)
    residencySet.addAllocation(textures.warmthB)
    residencySet.addAllocation(textures.gapA)
    residencySet.addAllocation(textures.gapB)
    residencySet.addAllocation(textures.press)
    residencySet.commit()
  }

  func drainPendingTextureReleases() {
    drainPendingReleases(&pendingTextureReleases)
  }

  func ensureDisplayIntermediate(width: Int, height: Int) -> Bool {
    if width == lastDrawableWidth
        && height == lastDrawableHeight
        && displayIntermediate != nil {
      return true
    }

    if let old = displayIntermediate {
      pendingTextureReleases.append((frame: frameNumber, texture: old))
    }

    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private

    guard let tex = device.makeTexture(descriptor: desc) else {
      displayIntermediate = nil
      lastDrawableWidth = 0
      lastDrawableHeight = 0
      return false
    }

    residencySet.addAllocation(tex)
    residencySet.commit()

    displayIntermediate = tex
    lastDrawableWidth = width
    lastDrawableHeight = height
    return true
  }
}

extension GameOfLifeRenderer {
  struct Pipelines {
    let step: MTLComputePipelineState
    let render: MTLComputePipelineState
    let press: MTLComputePipelineState
    let gapStep: MTLComputePipelineState
    let lineLoad: MTLComputePipelineState
    let warmth: MTLComputePipelineState
    let cellResponse: MTLComputePipelineState
    let bendGather: MTLComputePipelineState
    let bendFilter: MTLComputePipelineState
    let bendApply: MTLComputePipelineState
  }
}

#endif
