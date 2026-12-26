//
//  TechnicolorGasRenderer+Cloud.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal

extension TechnicolorGasRenderer {
  func makeCloudUniforms() -> CloudUniforms {
    CloudUniforms(
      advectStep: frameDt * Self.advectionTimeScale,
      regrow: 1 - exp(-frameDt / Self.renderCloudBillowRegrowTime),
      time: time,
      billow: Self.renderCloudBillow,
      billowScale: Self.renderCloudBillowScale,
      shadow: Self.renderCloudShadow,
      relief: Self.renderCloudRelief,
      cavity: Self.renderCloudCavity,
      ambient: Self.renderCloudAmbient,
      sun: Self.renderCloudSun,
      thickness: Self.renderCloudThickness,
      vortexLift: Self.renderCloudVortexLift,
      vortexPresence: Self.renderCloudVortexPresence,
      lobes: Self.renderCloudLobes,
      lobeScale: Self.renderCloudLobeScale,
      lobeRoll: Self.renderCloudLobeRoll,
      lobeGrip: exp(-frameDt / Self.renderCloudLobeSlip),
      lobeHeight: Self.renderCloudLobeHeight)
  }

  static let cloudStepCount: Int = cloudLevels + 1

  func encodeCloud(step: Int, encoder: GPUComputeEncoder) {
    switch step {
    case 0:
      encoder.setComputePipelineState(pipelines.cloudDensity)
      argumentTable.setTexture(dyeA, index: 0)
      argumentTable.setTexture(dyeVelocityB, index: 1)
      argumentTable.setTexture(cloudBillow.front, index: 2)
      argumentTable.setTexture(cloudBillow.back, index: 3)
      argumentTable.setTexture(cloudDensity[0], index: 4)
      argumentTable.setTexture(vortexField, index: 5)
      argumentTable.setTexture(turbulence.front, index: 6)
      argumentTable.setAddress(writeUniform(makeCloudUniforms()), index: 0)
      dispatchGrid(encoder: encoder, width: cloudDensity[0].width, height: cloudDensity[0].height)
      cloudBillow.flip()
    case 1..<cloudDensity.count:
      tentFilter(encoder: encoder, src: cloudDensity[step - 1], dst: cloudDensity[step], tapStep: 1)
    case cloudDensity.count:
      encoder.setComputePipelineState(pipelines.cloudLight)
      for (index, texture) in cloudDensity.enumerated() {
        argumentTable.setTexture(texture, index: index)
      }
      argumentTable.setTexture(cloudLight, index: cloudDensity.count)
      argumentTable.setAddress(writeUniform(makeCloudUniforms()), index: 0)
      dispatchGrid(encoder: encoder, width: cloudLight.width, height: cloudLight.height)
    default:
      break
    }
  }

  func runFilmPasses(encoder: GPUComputeEncoder, bass: Float, mid: Float, history: MTLTexture) {
    softenDye(encoder: encoder)
    let stepCount = max(Self.bloomStepCount, Self.halationStepCount, Self.cloudStepCount)
    for step in 0..<stepCount {
      encodeBloom(step: step, encoder: encoder, bass: bass, mid: mid)
      encodeHalation(step: step, encoder: encoder, history: history)
      encodeCloud(step: step, encoder: encoder)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    }
  }
}

#endif
