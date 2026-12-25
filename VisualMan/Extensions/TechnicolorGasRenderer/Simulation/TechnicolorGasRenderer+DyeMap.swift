//
//  TechnicolorGasRenderer+DyeMap.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/15/26.
//

#if !targetEnvironment(simulator)
import Metal

extension TechnicolorGasRenderer {
  func advectDyeThroughMap(encoder: GPUComputeEncoder) {
    resetOrAccumulateDyeMap(encoder: encoder)
    advanceDyeMap(encoder: encoder)
    lookUpDyeWithBFECC(encoder: encoder)
  }

  func resetOrAccumulateDyeMap(encoder: GPUComputeEncoder) {
    framesSinceDyeReinit += 1
    if shouldReinitDyeMap() {
      encoder.setComputePipelineState(pipelines.dyeMapReset)
      argumentTable.setTexture(dyeA, index: 0)
      argumentTable.setTexture(dye0, index: 1)
      argumentTable.setTexture(dyePsiA, index: 2)
      argumentTable.setTexture(dyePhiA, index: 3)
      framesSinceDyeReinit = 0
    } else {
      encoder.setComputePipelineState(pipelines.dyeMapAccumulate)
      argumentTable.setTexture(dyeA, index: 0)
      argumentTable.setTexture(dyeB, index: 1)
      argumentTable.setTexture(dyePhiA, index: 2)
      argumentTable.setTexture(dye0, index: 3)
    }
    dispatchGrid(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func advanceDyeMap(encoder: GPUComputeEncoder) {
    let uniforms = DyeMapUniforms(
      gridSize: SIMD2<Float>(Float(gridWidth), Float(gridHeight)),
      traceLimits: SIMD2<Float>(Self.flowMapTraceStepCells, Self.flowMapTraceMaxSteps),
      advectionDt: frameDt * Self.advectionTimeScale,
      strayCells: Self.dyeMapStrayCells)
    encoder.setComputePipelineState(pipelines.dyeMapAdvanceUnfiltered ?? pipelines.dyeMapAdvance)
    argumentTable.setTexture(dyeVelocityB, index: 0)
    argumentTable.setTexture(dyePsiA, index: 1)
    argumentTable.setTexture(dyePhiA, index: 2)
    argumentTable.setTexture(dyePsiB, index: 3)
    argumentTable.setTexture(dyePhiB, index: 4)
    argumentTable.setAddress(writeUniform(uniforms), index: 0)
    argumentTable.setAddress(currentStretchStatsAddress + 16, index: 1)
    dispatchGrid(encoder: encoder, width: dyePsiA.width, height: dyePsiA.height)
    swap(&dyePsiA, &dyePsiB)
    swap(&dyePhiA, &dyePhiB)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func lookUpDyeWithBFECC(encoder: GPUComputeEncoder) {
    encoder.setComputePipelineState(pipelines.dyeMapLookup)
    argumentTable.setTexture(dyePsiA, index: 0)
    argumentTable.setTexture(dye0, index: 1)
    argumentTable.setTexture(dyeA, index: 2)
    dispatchGrid(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.dyeMapError)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(dye0, index: 1)
    argumentTable.setTexture(dyePhiA, index: 2)
    argumentTable.setTexture(dyeC, index: 3)
    dispatchGrid(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.dyeMapCorrect)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(dyeC, index: 1)
    argumentTable.setTexture(dyePsiA, index: 2)
    argumentTable.setTexture(dyeB, index: 3)
    dispatchGrid(encoder: encoder)
  }

  func shouldReinitDyeMap() -> Bool {
    if framesSinceDyeReinit >= Self.dyeMapMaxInterval { return true }
    if framesSinceDyeReinit < Self.dyeMapMinInterval { return false }
    return lastDyeStrayFraction > Self.dyeMapStrayFraction
  }

  func diffuseDye(encoder: GPUComputeEncoder,
                  bass: Float,
                  mid: Float,
                  decay: Float) {
    encoder.setComputePipelineState(pipelines.dyeDiffuse)
    argumentTable.setTexture(dyeB, index: 0)
    argumentTable.setTexture(dyeA, index: 1)
    let base: Float = Self.dyeDiffusionBase + bass * 0.006 + mid * 0.004
    let edgeBoost: Float = 0.075 + bass * 0.025 + mid * 0.010
    argumentTable.setAddress(writeUniform(base), index: 0)
    argumentTable.setAddress(writeUniform(edgeBoost), index: 1)
    let edgeRate = 1.0 - pow(1.0 - Self.dyeEdgeFadeRate, frameDt * 60.0)
    argumentTable.setAddress(writeUniform(SIMD2<Float>(Self.dyeEdgeFadeCells, edgeRate)), index: 2)
    argumentTable.setAddress(writeUniform(decay), index: 3)
    argumentTable.setTexture(turbulence.front, index: 2)
    let angle = Float(frameNumber % 64) * 2.4
    let reach = Self.agedBlurReach * (0.6 + 0.4 * sin(Float(frameNumber % 64) * 1.7))
    let share = min(4 * Self.agedBlur * Self.agedBlur * frameDt / (reach * reach), 0.6)
    argumentTable.setAddress(writeUniform(SIMD4<Float>(share, reach * cos(angle), reach * sin(angle),
                                                          Self.agedBlurFloor)), index: 4)
    dispatchGrid(encoder: encoder)
  }
}

#endif
