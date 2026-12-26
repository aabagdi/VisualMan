//
//  TechnicolorGasRenderer+Setup.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

#if !targetEnvironment(simulator)
import Metal
import CoreGraphics
import os

extension TechnicolorGasRenderer {
  struct MissingResource: Error { let name: String }

  struct Pipelines {
    let bakeClumpNoise: MTLComputePipelineState
    let splatBatch: MTLComputePipelineState
    let velocitySplats: MTLComputePipelineState
    let tentFilter: MTLComputePipelineState
    let cloudDensity: MTLComputePipelineState
    let cloudLight: MTLComputePipelineState
    let psiInit: MTLComputePipelineState
    let psiAdvect: MTLComputePipelineState
    let covectorPullback: MTLComputePipelineState
    let covectorPredict: MTLComputePipelineState
    let copyRG: MTLComputePipelineState
    let divergence: MTLComputePipelineState
    let jacobiMerged: MTLComputePipelineState
    let gradientSubtract: MTLComputePipelineState
    let blurH: MTLComputePipelineState
    let blurV: MTLComputePipelineState
    let bloomThresholdBlurH: MTLComputePipelineState
    let bloomDownsample: MTLComputePipelineState
    let halationSource: MTLComputePipelineState
    let render: MTLComputePipelineState
    let clearRGBA: MTLComputePipelineState
    let vortexField: MTLComputePipelineState
    let swirlProbe: MTLComputePipelineState
    let turbulenceEvolve: MTLComputePipelineState
    let turbulenceApply: MTLComputePipelineState
    let dyeMapReset: MTLComputePipelineState
    let dyeMapAccumulate: MTLComputePipelineState
    let dyeMapAdvance: MTLComputePipelineState
    let dyeMapLookup: MTLComputePipelineState
    let dyeMapError: MTLComputePipelineState
    let dyeMapCorrect: MTLComputePipelineState
    let dyeDiffuse: MTLComputePipelineState
    let divergenceRHS: MTLComputePipelineState
    let mgDescendDivergence: MTLComputePipelineState
    let mgDescendZero: MTLComputePipelineState
    let mgDescend: MTLComputePipelineState
    let mgAscend: MTLComputePipelineState
    let mgAscendProject: MTLComputePipelineState
    let mgCoarseSolve: MTLComputePipelineState
    let resample: MTLComputePipelineState
    let technicolorBakeLUT: MTLComputePipelineState
    let technicolorBakeGrainCoverage: MTLComputePipelineState
    let technicolorBakeGrain: MTLComputePipelineState
    let velocitySplatsPacked: MTLComputePipelineState?
    let gradientSubtractPacked: MTLComputePipelineState?
    let mgAscendProjectPacked: MTLComputePipelineState?
    let dyeMapAdvanceUnfiltered: MTLComputePipelineState?

    nonisolated init(features: GPUShaderFeatures,
                     make: (String) -> MTLComputePipelineState?) throws(MissingResource) {
      func load(_ name: String) throws(MissingResource) -> MTLComputePipelineState {
        if let pipeline = make(name) { pipeline } else { throw MissingResource(name: name) }
      }

      bakeClumpNoise = try load("fluidBakeClumpNoise")
      splatBatch = try load("fluidSplatBatch")
      velocitySplats = try load("fluidVelocitySplats")
      tentFilter = try load("fluidTentFilter")
      cloudDensity = try load("fluidCloudDensity")
      cloudLight = try load("fluidCloudLight")
      psiInit = try load("fluidPsiInit")
      psiAdvect = try load("fluidPsiAdvect")
      covectorPullback = try load("fluidCovectorPullback")
      covectorPredict = try load("fluidCovectorPredict")
      copyRG = try load("fluidCopyRG")
      divergence = try load("fluidDivergence")
      jacobiMerged = try load("fluidJacobiMerged")
      gradientSubtract = try load("fluidGradientSubtract")
      blurH = try load("fluidBlurH")
      blurV = try load("fluidBlurV")
      bloomThresholdBlurH = try load("fluidBloomThresholdBlurH")
      bloomDownsample = try load("fluidBloomDownsample")
      halationSource = try load("fluidHalationSource")
      render = try load("fluidRender")
      clearRGBA = try load("fluidClearRGBA")
      vortexField = try load("fluidVortexField")
      swirlProbe = try load("fluidSwirlProbe")
      turbulenceEvolve = try load("fluidTurbulenceEvolve")
      turbulenceApply = try load("fluidTurbulenceApply")
      dyeMapReset = try load("fluidDyeMapReset")
      dyeMapAccumulate = try load("fluidDyeMapAccumulate")
      dyeMapAdvance = try load("fluidDyeMapAdvance")
      dyeMapLookup = try load("fluidDyeMapLookup")
      dyeMapError = try load("fluidDyeMapError")
      dyeMapCorrect = try load("fluidDyeMapCorrect")
      dyeDiffuse = try load("fluidDyeDiffuse")
      divergenceRHS = try load("fluidDivergenceRHS")
      mgDescendDivergence = try load("fluidMGDescendDivergence")
      mgDescendZero = try load("fluidMGDescendZero")
      mgDescend = try load("fluidMGDescend")
      mgAscend = try load("fluidMGAscend")
      mgAscendProject = try load("fluidMGAscendProject")
      mgCoarseSolve = try load("fluidMGCoarseSolve")
      resample = try load("fluidResample")
      technicolorBakeLUT = try load("technicolorBakeLUT")
      technicolorBakeGrainCoverage = try load("technicolorBakeGrainCoverage")
      technicolorBakeGrain = try load("technicolorBakeGrain")
      velocitySplatsPacked = features.readWritesRG16Float ? nil : try load("fluidVelocitySplatsPacked")
      gradientSubtractPacked = features.readWritesRG16Float ? nil : try load("fluidGradientSubtractPacked")
      mgAscendProjectPacked = features.readWritesRG16Float ? nil : try load("fluidMGAscendProjectPacked")
      dyeMapAdvanceUnfiltered = features.filtersFloat32 ? nil : try load("fluidDyeMapAdvanceUnfiltered")
    }
  }

  struct Textures {
    let velocityA: MTLTexture
    let velocityB: MTLTexture
    let pressure: MTLTexture
    let divergence: MTLTexture
    let dyeA: MTLTexture
    let dyeB: MTLTexture
    let dyeC: MTLTexture
    let dye0: MTLTexture
    let dyeSoft: MTLTexture
    let dyePsiA: MTLTexture
    let dyePsiB: MTLTexture
    let dyePhiA: MTLTexture
    let dyePhiB: MTLTexture
    let bloomA: MTLTexture
    let bloomB: MTLTexture
    let bloomMidA: MTLTexture
    let bloomLoA: MTLTexture
    let halationA: MTLTexture
    let halationB: MTLTexture
    let psiA: MTLTexture
    let psiB: MTLTexture
    let flowMapStartVelocity: MTLTexture
    let dyeVelocityA: MTLTexture
    let dyeVelocityB: MTLTexture
    let vortexFlowA: MTLTexture
    let vortexFlowB: MTLTexture
    let vortexField: MTLTexture
    let turbulence: TexturePair
    let cloudBillow: TexturePair
    let cloudDensity: [MTLTexture]
    let cloudLight: MTLTexture
    let mgPressure: [MTLTexture]
    let mgCorrected: [MTLTexture]
    let mgRHS: [MTLTexture]

    init(width: Int, height: Int, levels: MultigridLevels,
         make: (MTLPixelFormat, String, Int, Int) -> MTLTexture?) throws(MissingResource) {
      func load(_ format: MTLPixelFormat, _ label: String,
                _ textureWidth: Int = width, _ textureHeight: Int = height) throws(MissingResource) -> MTLTexture {
        guard let texture = make(format, label, textureWidth, textureHeight) else { throw MissingResource(name: label) }
        return texture
      }

      let dyeMapWidth = max(width / dyeMapDivisor, 1), dyeMapHeight = max(height / dyeMapDivisor, 1)

      velocityA = try load(.rg16Float, "velocityA")
      velocityB = try load(.rg16Float, "velocityB")
      pressure = try load(.r16Float, "pressure")
      divergence = try load(.r16Float, "divergence")
      dyeA = try load(.rgba16Float, "dyeA")
      dyeB = try load(.rgba16Float, "dyeB")
      dyeC = try load(.rgba16Float, "dyeC")
      dye0 = try load(.rgba16Float, "dye0")
      dyeSoft = try load(.rgba16Float, "dyeSoft", width / 2, height / 2)
      dyePsiA = try load(.rg32Float, "dyePsiA", dyeMapWidth, dyeMapHeight)
      dyePsiB = try load(.rg32Float, "dyePsiB", dyeMapWidth, dyeMapHeight)
      dyePhiA = try load(.rg32Float, "dyePhiA", dyeMapWidth, dyeMapHeight)
      dyePhiB = try load(.rg32Float, "dyePhiB", dyeMapWidth, dyeMapHeight)
      bloomA = try load(.rgba16Float, "bloomA", bloomSize, bloomSize)
      bloomB = try load(.rgba16Float, "bloomB", bloomSize, bloomSize)
      bloomMidA = try load(.rgba16Float, "bloomMidA", bloomSizeMid, bloomSizeMid)
      bloomLoA = try load(.rgba16Float, "bloomLoA", bloomSizeLo, bloomSizeLo)
      halationA = try load(.r16Float, "halationA", width / 4, height / 4)
      halationB = try load(.r16Float, "halationB", width / 4, height / 4)
      psiA = try load(.rg32Float, "psiA")
      psiB = try load(.rg32Float, "psiB")
      flowMapStartVelocity = try load(.rg16Float, "u0")
      dyeVelocityA = try load(.rg16Float, "dyeVelocityA", width / 4, height / 4)
      dyeVelocityB = try load(.rg16Float, "dyeVelocityB", width / 4, height / 4)
      vortexFlowA = try load(.rg16Float, "vortexFlowA", max(width / 8, 1), max(height / 8, 1))
      vortexFlowB = try load(.rg16Float, "vortexFlowB", max(width / 16, 1), max(height / 16, 1))
      vortexField = try load(.rgba16Float, "vortexField", max(width / 16, 1), max(height / 16, 1))
      turbulence = TexturePair(front: try load(.rgba16Float, "turbulenceA", width / 4, height / 4),
                               back: try load(.rgba16Float, "turbulenceB", width / 4, height / 4))
      cloudBillow = TexturePair(front: try load(.rgba16Float, "cloudBillowA", width / 4, height / 4),
                                back: try load(.rgba16Float, "cloudBillowB", width / 4, height / 4))
      cloudLight = try load(.r16Float, "cloudLight", width / 4, height / 4)

      var cloudDensity = [MTLTexture]()
      for level in 0..<cloudLevels {
        let levelWidth = max(width / (4 << level), 1), levelHeight = max(height / (4 << level), 1)
        cloudDensity.append(try load(.r16Float, "cloudDensity\(level)", levelWidth, levelHeight))
      }
      self.cloudDensity = cloudDensity

      mgPressure = levels.pressure
      mgCorrected = levels.corrected
      mgRHS = levels.rhs
    }
  }

  nonisolated static func createPipelines(device: MTLDevice, compiler: GPUPipelineCompiler) -> Pipelines? {
    guard let library = device.makeDefaultLibrary() else {
      logger.error("Failed to create default Metal library")
      return nil
    }
    let features = GPUShaderFeatures(device: device)
    let constants = features.constantValues
    return try? Pipelines(features: features) { name in
      Self.makePipeline(name, library: library, compiler: compiler, constants: constants)
    }
  }

  static func createArgumentTables(device: MTLDevice) -> [GPUArgumentTable]? {
    GPUArgumentTable.makeTables(device: device, count: Int(maxFramesInFlight),
                                maxTextureBindCount: 13, maxBufferBindCount: 5)
  }

  static let standardRangePixelFormat: MTLPixelFormat = .bgra8Unorm_srgb
  static let standardRangeColorSpace = CGColorSpace(name: CGColorSpace.displayP3)
  static let outputPixelFormat: MTLPixelFormat = outputExtendedRange ? .rgba16Float : standardRangePixelFormat
  static let outputColorSpace = outputExtendedRange
    ? CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) : standardRangeColorSpace

  static func createTechnicolorLUT(device: MTLDevice) -> MTLTexture? {
    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba16Float
    desc.width = technicolorLUTSize
    desc.height = technicolorLUTSize
    desc.depth = technicolorLUTSize
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    let texture = device.makeTexture(descriptor: desc)
    texture?.label = "Technicolor IV print LUT"
    return texture
  }

  static let technicolorGrainSize: Int = 512

  static func createTechnicolorGrain(device: MTLDevice) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: technicolorGrainSize, height: technicolorGrainSize,
      mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private
    let texture = device.makeTexture(descriptor: desc)
    texture?.label = "Technicolor IV grain"
    return texture
  }

  static let bloomSize: Int = 256
  static let bloomSizeMid: Int = 128
  static let bloomSizeLo: Int = 64
  static let cloudLevels: Int = 6

  static func createTextures(device: MTLDevice, width: Int, height: Int) -> Textures? {
    guard let levels = createMultigridLevels(device: device, width: width, height: height) else {
      return nil
    }
    let packsVelocity = !GPUShaderFeatures(device: device).readWritesRG16Float

    return try? Textures(width: width, height: height, levels: levels) { format, label, textureWidth, textureHeight in
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: textureWidth, height: textureHeight, mipmapped: false
      )
      desc.usage = [.shaderRead, .shaderWrite]
      if packsVelocity, packedVelocityLabels.contains(label) {
        desc.usage.insert(.pixelFormatView)
      }
      desc.storageMode = .private
      guard let texture = device.makeTexture(descriptor: desc) else {
        logger.error("Failed to create texture '\(label)'")
        return nil
      }
      texture.label = label
      return texture
    }
  }

  func warmUpGPU() {
    let warmupFrame: UInt64 = 1
    let frameIndex = Int(warmupFrame % Self.maxFramesInFlight)
    let allocator = commandAllocators[frameIndex]
    currentUniformBuffer = uniformBuffers[frameIndex]
    allocator.reset()
    uniformOffset = 0

    let grainCoverage = makeGrainCoverage(fence: warmupFrame)

    commandBuffer.beginCommandBuffer(allocator: allocator)
    commandBuffer.useResidencySet(residencySet)
    guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
    encoder.setArgumentTable(argumentTable)

    encoder.setComputePipelineState(pipelines.clearRGBA)
    for tex in allSimulationTextures {
      argumentTable.setTexture(tex, index: 0)
      dispatchGrid(encoder: encoder, width: tex.width, height: tex.height)
    }

    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.psiInit)
    argumentTable.setTexture(psiA, index: 0)
    dispatchGrid(encoder: encoder)

    encoder.setComputePipelineState(pipelines.technicolorBakeLUT)
    argumentTable.setTexture(technicolorLUT, index: 0)
    let densityAndSharpen = SIMD2<Float>(Self.renderTechnicolorPrintDensity, Self.renderTechnicolorSharpen)
    argumentTable.setAddress(writeUniform(densityAndSharpen), index: 0)
    encoder.dispatchThreads(
      threadsPerGrid: MTLSize(width: Self.technicolorLUTSize, height: Self.technicolorLUTSize,
                              depth: Self.technicolorLUTSize),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))

    bakeClumpNoise(encoder: encoder)
    if let grainCoverage { bakeGrain(encoder: encoder, coverage: grainCoverage) }

    encoder.endEncoding()
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: warmupFrame)
    frameNumber = warmupFrame

    sharedEvent.wait(untilSignaledValue: warmupFrame, timeoutMS: 1000)
  }

  func drainPendingTAAHistoryReleases() {
    drainPendingReleases(&pendingTAAHistoryReleases)
  }

  func ensureTAAHistory(width: Int, height: Int) {
    drainPendingTAAHistoryReleases()

    if width == taaHistoryWidth && height == taaHistoryHeight && taaHistoryA != nil { return }

    let fenceFrame = frameNumber
    for texture in [taaHistoryA, taaHistoryB, taaExposure, grainedFrame] {
      guard let texture else { continue }
      pendingTAAHistoryReleases.append((frame: fenceFrame, texture: texture))
    }

    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .private

    let exposureDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r16Float, width: (width + 3) / 4, height: (height + 3) / 4, mipmapped: false)
    exposureDesc.usage = [.shaderRead, .shaderWrite]
    exposureDesc.storageMode = .private

    guard let historyA = device.makeTexture(descriptor: desc),
          let historyB = device.makeTexture(descriptor: desc),
          let grained = device.makeTexture(descriptor: desc),
          let exposure = device.makeTexture(descriptor: exposureDesc) else {
      taaHistoryA = nil
      taaHistoryB = nil
      taaExposure = nil
      grainedFrame = nil
      taaHistoryValid = false
      taaHistoryWidth = 0
      taaHistoryHeight = 0
      return
    }

    residencySet.addAllocation(historyA)
    residencySet.addAllocation(historyB)
    residencySet.addAllocation(exposure)
    residencySet.addAllocation(grained)
    residencySet.commit()

    taaHistoryA = historyA
    taaHistoryB = historyB
    taaExposure = exposure
    grainedFrame = grained
    taaHistoryValid = false
    taaHistoryWidth = width
    taaHistoryHeight = height
  }
}

#endif
