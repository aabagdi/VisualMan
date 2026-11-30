//
//  NavierStokesRenderer+Reset.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/10/26.
//

#if !targetEnvironment(simulator)
import Metal

extension NavierStokesRenderer {
  func carryOverSimulation(dye oldDye: MTLTexture, velocity oldVelocity: MTLTexture) {
    let scale = SIMD4<Float>(Float(gridWidth) / Float(oldVelocity.width),
                             Float(gridHeight) / Float(oldVelocity.height), 0, 0)
    runMaintenancePass(wait: true) { encoder in
      encodeClear(encoder: encoder)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

      encoder.setComputePipelineState(pipelines.resample)
      argumentTable.setTexture(oldDye, index: 0)
      argumentTable.setTexture(dyeA, index: 1)
      argumentTable.setAddress(writeUniform(SIMD4<Float>(repeating: 1)), index: 0)
      dispatchGrid(encoder: encoder)

      argumentTable.setTexture(oldVelocity, index: 0)
      argumentTable.setAddress(writeUniform(scale), index: 0)
      for target in [velocityA, u0] {
        argumentTable.setTexture(target, index: 1)
        dispatchGrid(encoder: encoder)
      }

      encoder.setComputePipelineState(pipelines.psiInit)
      argumentTable.setTexture(psiA, index: 0)
      dispatchGrid(encoder: encoder)
    }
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
    lastStretchedFraction = 0
    lastFastFraction = 0
    lastDyeStrayFraction = 0
  }

  private func runMaintenancePass(wait: Bool, _ body: (GPUComputeEncoder) -> Void) {
    guard let allocator = GPUCommandAllocator(device: device),
          let cmd = commandQueue.makeCommandBuffer(device: device) else { return }

    cmd.beginCommandBuffer(allocator: allocator)
    cmd.useResidencySet(residencySet)
    guard let encoder = cmd.makeComputeCommandEncoder() else {
      cmd.endCommandBuffer()
      return
    }
    encoder.setArgumentTable(argumentTable)
    body(encoder)
    encoder.endEncoding()
    cmd.endCommandBuffer()

    let value = frameNumber + 1
    commandQueue.commit(cmd, signaling: sharedEvent, value: value)
    frameNumber = value
    if wait {
      sharedEvent.wait(untilSignaledValue: value, timeoutMS: 1000)
    }
  }
}

#endif
