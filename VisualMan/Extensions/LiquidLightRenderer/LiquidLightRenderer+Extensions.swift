//
//  LiquidLightRenderer+Extensions.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/7/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

extension LiquidLightRenderer {
  static let renderScale: Float = 0.75
  static let dishZoom: Float = 0.88
  static let apertureRadius: Float = 0.40 * dishZoom
  static let floorRadius: Float = 0.381 * dishZoom
  static let simScale: Float = 0.3

  static let interfaceEps: Float = 0.775
  static let mobility: Float = 1.0
  static let acMobility: Float = 0.8
  static let relaxStep: Float = 0.02
  static let probeCount = 5
  static let landingCount = 32
  static let probeSlots = Int(maxFramesInFlight) + 1
  static let maxReduceTiles = 4096
  nonisolated static let reduceTileSize = 16
  nonisolated static let reduceGroupThreads = reduceTileSize * reduceTileSize
  static let resumeFadeDuration: Float = 0.8

  struct Pipelines {
    let seed: MTLComputePipelineState
    let resample: MTLComputePipelineState
    let advect: MTLComputePipelineState
    let ambient: MTLComputePipelineState
    let reduceTiles: MTLComputePipelineState
    let reduceFinal: MTLComputePipelineState
    let relax: MTLComputePipelineState
    let probe: MTLComputePipelineState
    let render: MTLComputePipelineState
    let blur: MTLComputePipelineState
    let flow: FlowPipelines
    let waves: WavePipelines
    let stir: MTLComputePipelineState
    let convection: ConvectionPipelines
    let bubbles: BubblePipelines
  }

  nonisolated static func createPipelines(device: MTLDevice, compiler: GPUPipelineCompiler) -> Pipelines? {
    guard let library = device.makeDefaultLibrary() else {
      logger.error("Failed to create default Metal library")
      return nil
    }

    func makePipeline(_ name: String) -> MTLComputePipelineState? {
      Self.makePipeline(name, library: library, compiler: compiler)
    }

    guard let seedPipeline = makePipeline("liquidSimSeed"),
          let resamplePipeline = makePipeline("liquidSimResample"),
          let advectPipeline = makePipeline("liquidSimAdvect"),
          let ambientPipeline = makePipeline("liquidSimAmbient"),
          let reduceTilesPipeline = makePipeline("liquidSimReduceTiles"),
          let reduceFinalPipeline = makePipeline("liquidSimReduceFinal"),
          let relaxPipeline = makePipeline("liquidSimRelax"),
          let probePipeline = makePipeline("liquidSimProbe"),
          let renderPipeline = makePipeline("liquidLightRender"),
          let blurPipeline = makePipeline("liquidGlassBlur"),
          let flow = createFlowPipelines(makePipeline),
          let stirPipeline = makePipeline("liquidStir"),
          let convectionStep = makePipeline("liquidConvectionStep"),
          let convectionSpread = makePipeline("liquidConvectionSpread"),
          let bubbles = createBubblePipelines(makePipeline),
          let waveMomentum = makePipeline("liquidWaveMomentum"),
          let waveStep = makePipeline("liquidWaveStep"),
          let waveSurface = makePipeline("liquidWaveSurface") else {
      return nil
    }
    let reduceLimit = min(reduceTilesPipeline.maxTotalThreadsPerThreadgroup,
                          reduceFinalPipeline.maxTotalThreadsPerThreadgroup)
    guard reduceGroupThreads <= reduceLimit else {
      logger.error("Reduction needs \(reduceGroupThreads) threads per group, pipelines allow \(reduceLimit)")
      return nil
    }

    return Pipelines(seed: seedPipeline, resample: resamplePipeline, advect: advectPipeline,
                     ambient: ambientPipeline,
                     reduceTiles: reduceTilesPipeline, reduceFinal: reduceFinalPipeline,
                     relax: relaxPipeline, probe: probePipeline, render: renderPipeline,
                     blur: blurPipeline,
                     flow: flow, waves: WavePipelines(momentum: waveMomentum, step: waveStep, surface: waveSurface),
                     stir: stirPipeline,
                     convection: ConvectionPipelines(step: convectionStep, spread: convectionSpread),
                     bubbles: bubbles)
  }

  nonisolated private static func createBubblePipelines(
    _ makePipeline: (String) -> MTLComputePipelineState?
  ) -> BubblePipelines? {
    guard let step = makePipeline("liquidBubbleStep"),
          let tiles = makePipeline("liquidBubbleTiles"),
          let map = makePipeline("liquidBubbleMap") else { return nil }
    return BubblePipelines(step: step, tiles: tiles, map: map)
  }

  nonisolated private static func createFlowPipelines(
    _ makePipeline: (String) -> MTLComputePipelineState?
  ) -> FlowPipelines? {
    guard let flowSoften = makePipeline("liquidFlowSoften"),
          let flowGatherAcross = makePipeline("liquidFlowGatherAcross"),
          let flowGatherAlong = makePipeline("liquidFlowGatherAlong"),
          let flowForce = makePipeline("liquidFlowForce"),
          let flowSource = makePipeline("liquidFlowSource"),
          let flowSmooth = makePipeline("liquidFlowSmooth"),
          let flowRestrict = makePipeline("liquidFlowRestrict"),
          let flowProlong = makePipeline("liquidFlowProlong"),
          let flowVelocity = makePipeline("liquidFlowVelocity"),
          let flowAdvect = makePipeline("liquidFlowAdvect"),
          let flowTallyTiles = makePipeline("liquidFlowTallyTiles"),
          let flowTallyTotal = makePipeline("liquidFlowTallyTotal"),
          let flowRebalance = makePipeline("liquidFlowRebalance"),
          let carryAcross = makePipeline("liquidFlowCarryAcross"),
          let carryAlong = makePipeline("liquidFlowCarryAlong") else {
      return nil
    }
    return FlowPipelines(soften: flowSoften, gatherAcross: flowGatherAcross,
                         gatherAlong: flowGatherAlong, force: flowForce, source: flowSource,
                         smooth: flowSmooth, restrict: flowRestrict,
                         prolong: flowProlong, velocity: flowVelocity, advect: flowAdvect,
                         tallyTiles: flowTallyTiles, tallyTotal: flowTallyTotal,
                         rebalance: flowRebalance,
                         carryAcross: carryAcross, carryAlong: carryAlong)
  }

  static func createArgumentTables(device: MTLDevice) -> [GPUArgumentTable]? {
    GPUArgumentTable.makeTables(device: device, count: Int(maxFramesInFlight),
                                maxTextureBindCount: 6, maxBufferBindCount: 3)
  }

  func configureResidencySet() {
    for buf in uniformBuffers { residencySet.addAllocation(buf) }
    residencySet.addAllocation(reduceTilesBuffer)
    residencySet.addAllocation(lambdaBuffer)
    residencySet.addAllocation(probeBuffer)
    residencySet.addAllocation(flowTallyBuffer)
    for buffer in bubbles.all { residencySet.addAllocation(buffer) }
    for texture in convection.all + ambientFlow.all + [noiseLattice] { residencySet.addAllocation(texture) }
    residencySet.commit()
    commandQueue.addResidencySet(residencySet)
  }
}

#endif
