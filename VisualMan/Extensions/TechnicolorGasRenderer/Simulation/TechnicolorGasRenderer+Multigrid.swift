//
//  TechnicolorGasRenderer+Multigrid.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 10/31/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

extension TechnicolorGasRenderer {
  struct MultigridLevels {
    var pressure = [MTLTexture]()
    var corrected = [MTLTexture]()
    var rhs = [MTLTexture]()
  }

  static func createMultigridLevels(device: MTLDevice,
                                    width: Int,
                                    height: Int) -> MultigridLevels? {
    var levels = MultigridLevels()
    var levelWidth = width
    var levelHeight = height
    while true {
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .r32Float, width: levelWidth, height: levelHeight, mipmapped: false
      )
      desc.usage = [.shaderRead, .shaderWrite]
      desc.storageMode = .private
      guard let pressure = device.makeTexture(descriptor: desc),
            let corrected = device.makeTexture(descriptor: desc),
            let rhs = device.makeTexture(descriptor: desc) else {
        logger.error("Failed to create multigrid level \(levelWidth)x\(levelHeight)")
        return nil
      }
      pressure.label = "mgPressure\(levelWidth)x\(levelHeight)"
      corrected.label = "mgCorrected\(levelWidth)x\(levelHeight)"
      rhs.label = "mgRHS\(levelWidth)x\(levelHeight)"
      levels.pressure.append(pressure)
      levels.corrected.append(corrected)
      levels.rhs.append(rhs)
      if levelWidth * levelHeight <= multigridCoarseCells || (levelWidth <= 2 && levelHeight <= 2) { break }
      levelWidth = (levelWidth + 1) / 2
      levelHeight = (levelHeight + 1) / 2
    }
    return levels
  }

  func projectPressureMultigrid(encoder: GPUComputeEncoder, cycles: Int, expansion: GPUBufferAddress) {
    let coarsest = mgPressure.count - 1
    guard coarsest > 0 else {
      projectPressureDirect(encoder: encoder, expansion: expansion)
      return
    }

    let cycles = max(cycles, 1)
    for cycle in 0..<cycles {
      if cycle == 0 {
        encoder.setComputePipelineState(pipelines.mgDescendDivergence)
        argumentTable.setAddress(expansion, index: 0)
        argumentTable.setTexture(velocityA, index: 0)
      } else {
        encoder.setComputePipelineState(pipelines.mgDescend)
        argumentTable.setTexture(mgCorrected[0], index: 0)
      }
      argumentTable.setTexture(mgRHS[0], index: 1)
      argumentTable.setTexture(mgPressure[0], index: 2)
      argumentTable.setTexture(mgRHS[1], index: 3)
      dispatchTiles(encoder: encoder, level: 0)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

      for level in 1..<coarsest {
        encoder.setComputePipelineState(pipelines.mgDescendZero)
        argumentTable.setTexture(mgRHS[level], index: 0)
        argumentTable.setTexture(mgPressure[level], index: 1)
        argumentTable.setTexture(mgRHS[level + 1], index: 2)
        dispatchTiles(encoder: encoder, level: level)
        encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      }

      multigridCoarseSolve(encoder: encoder, level: coarsest)

      for level in stride(from: coarsest - 1, through: 0, by: -1) {
        let isLast = level == 0 && cycle == cycles - 1
        let project = velocityPass(pipelines.mgAscendProject, packed: pipelines.mgAscendProjectPacked,
                                   velocity: velocityA)
        encoder.setComputePipelineState(isLast ? project.pipeline : pipelines.mgAscend)
        argumentTable.setTexture(mgPressure[level], index: 0)
        argumentTable.setTexture(mgCorrected[level + 1], index: 1)
        argumentTable.setTexture(mgRHS[level], index: 2)
        if isLast {
          argumentTable.setTexture(project.texture, index: 3)
          argumentTable.setAddress(writeUniform(Self.maxSpeed), index: 0)
          dispatchTiles(encoder: encoder, level: level)
        } else {
          argumentTable.setTexture(mgCorrected[level], index: 3)
          dispatchTiles(encoder: encoder, level: level)
          encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
        }
      }
    }
  }

  private func projectPressureDirect(encoder: GPUComputeEncoder, expansion: GPUBufferAddress) {
    encoder.setComputePipelineState(pipelines.divergenceRHS)
    argumentTable.setAddress(expansion, index: 0)
    argumentTable.setTexture(velocityA, index: 0)
    argumentTable.setTexture(mgRHS[0], index: 1)
    dispatchGrid(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    multigridCoarseSolve(encoder: encoder, level: 0)

    gradientSubtract(encoder: encoder, pressure: mgCorrected[0])
  }

  private func dispatchTiles(encoder: GPUComputeEncoder, level: Int) {
    let pressure = mgPressure[level]
    let groups = MTLSize(width: (pressure.width + 15) / 16, height: (pressure.height + 15) / 16, depth: 1)
    let groupSize = MTLSize(width: 16, height: 16, depth: 1)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: groups, threadsPerThreadgroup: groupSize)
  }

  private func multigridCoarseSolve(encoder: GPUComputeEncoder,
                                    level: Int) {
    let pipeline = pipelines.mgCoarseSolve
    encoder.setComputePipelineState(pipeline)
    argumentTable.setTexture(mgRHS[level], index: 0)
    argumentTable.setTexture(mgCorrected[level], index: 1)
    argumentTable.setAddress(writeUniform(UInt32(Self.multigridCoarseSweeps)), index: 0)
    let threads = min(1024, pipeline.maxTotalThreadsPerThreadgroup)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: MTLSize(width: 1, height: 1, depth: 1),
                                 threadsPerThreadgroup: MTLSize(width: threads, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }
}

#endif
