//
//  TechnicolorGasRenderer+Turbulence.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal

struct TexturePair {
  var front: MTLTexture
  var back: MTLTexture

  mutating func flip() {
    swap(&front, &back)
  }
}

struct TurbulenceUniforms {
  var gridSize: SIMD2<Float>
  var advectStep: Float
  var eddyCells: Float
  var onset: Float
  var decay: Float
  var cap: Float
  var refresh: Float
  var time: Float
  var strength: Float
  var freshFade: Float
  var boil: Float
  var leith: Float
}

extension TechnicolorGasRenderer {
  func stirDyeVelocity(encoder: GPUComputeEncoder) {
    guard Self.turbulenceStrength > 0 else { return }
    let uniforms = TurbulenceUniforms(
      gridSize: SIMD2<Float>(Float(gridWidth), Float(gridHeight)),
      advectStep: frameDt * Self.advectionTimeScale,
      eddyCells: gridScale * Self.turbulenceEddySize,
      onset: Self.turbulenceOnset,
      decay: Self.turbulenceDecay,
      cap: Self.turbulenceMaxSpeed,
      refresh: Self.turbulenceRefresh,
      time: time,
      strength: Self.turbulenceStrength,
      freshFade: exp(-frameDt / Self.puffFreshTime),
      boil: Self.puffBoil,
      leith: Self.agedCalm)
    argumentTable.setAddress(writeUniform(uniforms), index: 0)
    argumentTable.setAddress(writeUniformArray(freshUniforms()), index: 1)

    encoder.setComputePipelineState(pipelines.turbulenceEvolve)
    argumentTable.setTexture(dyeVelocityB, index: 0)
    argumentTable.setTexture(turbulence.front, index: 1)
    argumentTable.setTexture(turbulence.back, index: 2)
    dispatchGrid(encoder: encoder, width: turbulence.back.width, height: turbulence.back.height)
    turbulence.flip()
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.turbulenceApply)
    argumentTable.setTexture(turbulence.front, index: 1)
    argumentTable.setTexture(dyeVelocityA, index: 2)
    dispatchGrid(encoder: encoder, width: dyeVelocityA.width, height: dyeVelocityA.height)
    swap(&dyeVelocityA, &dyeVelocityB)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }
}

#endif
