//
//  TechnicolorGasRenderer+Reset.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/10/26.
//

#if !targetEnvironment(simulator)
import Metal

extension TechnicolorGasRenderer {
  func carryOverSimulation(encoder: GPUComputeEncoder, dye oldDye: MTLTexture, velocity oldVelocity: MTLTexture) {
    let scale = SIMD4<Float>(Float(gridWidth) / Float(oldVelocity.width),
                             Float(gridHeight) / Float(oldVelocity.height), 0, 0)
    encodeClear(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.resample)
    argumentTable.setTexture(oldDye, index: 0)
    argumentTable.setTexture(dyeA, index: 1)
    argumentTable.setAddress(writeUniform(SIMD4<Float>(repeating: 1)), index: 0)
    dispatchGrid(encoder: encoder)

    argumentTable.setTexture(oldVelocity, index: 0)
    argumentTable.setAddress(writeUniform(scale), index: 0)
    for target in [velocityA, flowMapStartVelocity] {
      argumentTable.setTexture(target, index: 1)
      dispatchGrid(encoder: encoder)
    }

    encoder.setComputePipelineState(pipelines.psiInit)
    argumentTable.setTexture(psiA, index: 0)
    dispatchGrid(encoder: encoder)

    encoder.endEncoding()
    commitCompute()
    sharedEvent.wait(untilSignaledValue: frameNumber, timeoutMS: 1000)
    framesSinceReinit = 0
    stepSinceReinit = 0
    framesSinceDyeReinit = Self.dyeMapMaxInterval
    resetFlowStats()
  }

  private func encodeClear(encoder: GPUComputeEncoder) {
    encoder.setComputePipelineState(pipelines.clearRGBA)
    for tex in allSimulationTextures {
      argumentTable.setTexture(tex, index: 0)
      dispatchGrid(encoder: encoder, width: tex.width, height: tex.height)
    }
  }

  private func resetFlowStats() {
    memset(stretchStatsBuffer.contents(), 0, stretchStatsBuffer.length)
    swirls.reset()
    lastStretchedFraction = 0
    lastFastFraction = 0
    lastDyeStrayFraction = 0
  }
}

#endif
