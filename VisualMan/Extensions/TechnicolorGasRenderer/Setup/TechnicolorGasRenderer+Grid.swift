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
  static func targetGridSize(drawableWidth: Int, drawableHeight: Int,
                             detail: Float) -> (width: Int, height: Int) {
    let aspect = Double(max(drawableWidth, 1)) / Double(max(drawableHeight, 1))
    let budget = Double(simulationCellBudget) * Double(detail)
    let align = Double(gridAlignment)
    func fit(_ v: Double) -> Int {
      let aligned = (v / align).rounded() * align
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
    let waitMS = gridRebuildRetry.isPending ? Self.gridRetryWaitMS : Self.gridFirstWaitMS
    guard !isCurrent,
          let failure = rebuildSimulationGrid(width: target.width, height: target.height, waitMS: waitMS) else {
      if gridRebuildRetry.isPending {
        Self.logger.info("Simulation grid rebuild recovered after \(self.gridRebuildRetry.failures) failures")
      }
      gridRebuildRetry.reset()
      return
    }
    gridRebuildRetry.recordFailure()
    if gridRebuildRetry.failures == 1 {
      Self.logger.error("""
        Simulation grid rebuild at \(target.width)x\(target.height) failed (\(failure, privacy: .public)); retrying
        """)
    } else if gridRebuildRetry.isExhausted {
      Self.logger.error("""
        Simulation grid rebuild failed \(self.gridRebuildRetry.failures) times (\(failure, privacy: .public)); \
        keeping the current grid until the view size or detail changes
        """)
    }
  }

  static let gridFirstWaitMS: UInt64 = 1000
  static let gridRetryWaitMS: UInt64 = 250

  private func rebuildSimulationGrid(width: Int, height: Int, waitMS: UInt64) -> String? {
    sharedEvent.wait(untilSignaledValue: frameNumber, timeoutMS: waitMS)
    guard sharedEvent.signaledValue >= frameNumber else { return "GPU busy" }
    guard let textures = Self.createTextures(device: device, width: width, height: height) else {
      return "texture allocation failed"
    }
    guard let encoder = beginFrame() else { return "no command encoder" }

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

  func applyTextures(_ t: Textures) {
    velocityA = t.velocityA
    velocityB = t.velocityB
    pressure = t.pressure
    divergenceTexture = t.divergence
    dyeA = t.dyeA
    dyeB = t.dyeB
    dyeC = t.dyeC
    dye0 = t.dye0
    dyeSoft = t.dyeSoft
    dyePsiA = t.dyePsiA
    dyePsiB = t.dyePsiB
    dyePhiA = t.dyePhiA
    dyePhiB = t.dyePhiB
    bloomA = t.bloomA
    bloomB = t.bloomB
    bloomMidA = t.bloomMidA
    bloomLoA = t.bloomLoA
    halationA = t.halationA
    halationB = t.halationB
    psiA = t.psiA
    psiB = t.psiB
    u0 = t.u0
    dyeVelocityA = t.dyeVelocityA
    dyeVelocityB = t.dyeVelocityB
    vortexFlowA = t.vortexFlowA
    vortexFlowB = t.vortexFlowB
    vortexField = t.vortexField
    cloudBillowA = t.cloudBillowA
    cloudBillowB = t.cloudBillowB
    cloudDensity = t.cloudDensity
    cloudLight = t.cloudLight
    mgPressure = t.mgPressure
    mgCorrected = t.mgCorrected
    mgRHS = t.mgRHS
    packedVelocityViews = Self.makePackedVelocityViews([t.velocityA, t.velocityB, t.u0])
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
     psiA, psiB, u0,
     dyeVelocityA, dyeVelocityB, vortexFlowA, vortexFlowB, vortexField,
     cloudBillowA, cloudBillowB, cloudLight]
    + cloudDensity + mgPressure + mgCorrected + mgRHS
  }
}

#endif
