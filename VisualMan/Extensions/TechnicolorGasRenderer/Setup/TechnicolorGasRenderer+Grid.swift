//
//  TechnicolorGasRenderer+Grid.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 10/31/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

extension TechnicolorGasRenderer {
  var gridScale: Float { sqrt(Float(gridWidth * gridHeight)) }

  static func targetGridSize(drawableWidth: Int, drawableHeight: Int,
                             detail: Float) -> (width: Int, height: Int) {
    let aspect = Double(max(drawableWidth, 1)) / Double(max(drawableHeight, 1))
    let budget = Double(simulationCellBudget) * Double(detail)
    let align = Double(gridAlignment)
    func fit(_ dimension: Double) -> Int {
      let aligned = (dimension / align).rounded() * align
      return Int(min(max(aligned, Double(minGridDimension)), Double(maxGridDimension)))
    }
    return (fit(sqrt(budget * aspect)), fit(sqrt(budget / aspect)))
  }

  func ensureSimulationGrid(drawableWidth: Int, drawableHeight: Int) {
    let aspect = Float(max(drawableWidth, 1)) / Float(max(drawableHeight, 1))
    if abs(aspect - gridAspect) >= gridAspect * 0.02 || simulationDetail != gridDetail {
      gridRebuildRetry.reset()
    } else if !gridRebuildRetry.isDue() {
      return
    }
    gridAspect = aspect
    gridDetail = simulationDetail

    let target = Self.targetGridSize(drawableWidth: drawableWidth, drawableHeight: drawableHeight,
                                     detail: simulationDetail)
    let isCurrent = target.width == gridWidth && target.height == gridHeight
    let waitMS = gridRebuildRetry.isPending ? gridWaitMS.retry : gridWaitMS.first
    guard !isCurrent,
          let failure = rebuildSimulationGrid(width: target.width, height: target.height, waitMS: waitMS) else {
      if gridRebuildRetry.isPending {
        Self.logger.info("Simulation grid rebuild recovered after \(self.gridRebuildRetry.failures) failures")
      }
      gridRebuildRetry.reset()
      return
    }
    gridRebuildRetry.recordFailure()
    if let message = Self.gridRebuildFailureMessage(failures: gridRebuildRetry.failures, failure: failure,
                                                    width: target.width, height: target.height) {
      Self.logger.error("\(message, privacy: .public)")
    }
  }

  static func gridRebuildFailureMessage(failures: Int, failure: String, width: Int, height: Int) -> String? {
    if failures == 1 {
      return "Simulation grid rebuild at \(width)x\(height) failed (\(failure)); retrying"
    }
    guard failures == RetryBackoff.maxAttempts else { return nil }
    return """
      Simulation grid rebuild failed \(failures) times (\(failure)); \
      keeping the current grid until the view size or detail changes
      """
  }

  private func rebuildSimulationGrid(width: Int, height: Int, waitMS: UInt64) -> String? {
    sharedEvent.wait(untilSignaledValue: frameNumber, timeoutMS: waitMS)
    guard sharedEvent.signaledValue >= frameNumber else { return "GPU busy" }
    guard let textures = makeGridTextures(device, width, height) else {
      return "texture allocation failed"
    }
    guard let encoder = beginGridFrame(self) else { return "no command encoder" }

    let oldTextures = residentSimulationTextures
    let oldDye = dyeA
    let oldVelocity = velocityA

    gridWidth = width
    gridHeight = height
    applyTextures(textures)
    for tex in residentSimulationTextures { residencySet.addAllocation(tex) }
    residencySet.commit()

    taaHistoryValid = false
    carryOverSimulation(encoder: encoder, dye: oldDye, velocity: oldVelocity)

    for tex in oldTextures { residencySet.removeAllocation(tex) }
    residencySet.commit()
    Self.logger.info("Simulation grid rebuilt at \(width)x\(height)")
    return nil
  }

  func applyTextures(_ textures: Textures) {
    velocityA = textures.velocityA
    velocityB = textures.velocityB
    pressure = textures.pressure
    divergenceTexture = textures.divergence
    dyeA = textures.dyeA
    dyeB = textures.dyeB
    dyeC = textures.dyeC
    dye0 = textures.dye0
    dyeSoft = textures.dyeSoft
    dyePsiA = textures.dyePsiA
    dyePsiB = textures.dyePsiB
    dyePhiA = textures.dyePhiA
    dyePhiB = textures.dyePhiB
    bloomA = textures.bloomA
    bloomB = textures.bloomB
    bloomMidA = textures.bloomMidA
    bloomLoA = textures.bloomLoA
    halationA = textures.halationA
    halationB = textures.halationB
    psiA = textures.psiA
    psiB = textures.psiB
    flowMapStartVelocity = textures.flowMapStartVelocity
    dyeVelocityA = textures.dyeVelocityA
    dyeVelocityB = textures.dyeVelocityB
    vortexFlowA = textures.vortexFlowA
    vortexFlowB = textures.vortexFlowB
    vortexField = textures.vortexField
    turbulence = textures.turbulence
    cloudBillow = textures.cloudBillow
    cloudDensity = textures.cloudDensity
    cloudLight = textures.cloudLight
    mgPressure = textures.mgPressure
    mgCorrected = textures.mgCorrected
    mgRHS = textures.mgRHS
    packedVelocityViews = Self.makePackedVelocityViews(
      [textures.velocityA, textures.velocityB, textures.flowMapStartVelocity]
    )
  }

  static let packedVelocityLabels: Set<String> = ["velocityA", "velocityB", "u0"]

  static func makePackedVelocityViews(_ velocities: [MTLTexture]) -> [MTLTexture] {
    velocities.compactMap { velocity in
      guard velocity.usage.contains(.pixelFormatView) else { return nil }
      let view = velocity.makeTextureView(pixelFormat: .r32Uint)
      view?.label = velocity.label.map { "\($0).packed" }
      return view
    }
  }

  func velocityPass(_ standard: MTLComputePipelineState, packed: MTLComputePipelineState?,
                    velocity: MTLTexture) -> (pipeline: MTLComputePipelineState, texture: MTLTexture) {
    if let packed, let view = packedVelocityViews.first(where: { $0.parent === velocity }) {
      return (packed, view)
    }
    return (standard, velocity)
  }

  var residentSimulationTextures: [MTLTexture] {
    allSimulationTextures + packedVelocityViews
  }

  var allSimulationTextures: [MTLTexture] {
    [velocityA, velocityB, pressure, divergenceTexture,
     dyeA, dyeB, dyeC, dye0, dyeSoft, dyePsiA, dyePsiB, dyePhiA, dyePhiB,
     bloomA, bloomB, bloomMidA, bloomLoA, halationA, halationB,
     psiA, psiB, flowMapStartVelocity,
     dyeVelocityA, dyeVelocityB, vortexFlowA, vortexFlowB, vortexField, turbulence.front, turbulence.back,
     cloudBillow.front, cloudBillow.back, cloudLight]
    + cloudDensity + mgPressure + mgCorrected + mgRHS
  }
}

#endif
