//
//  TechnicolorGasRenderer+Film.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/17/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal

extension TechnicolorGasRenderer {
  var technicolorGateWeave: SIMD4<Float> {
    let filmTime = projectorTime
    let weave = 0.55 * sin(filmTime * 1.9) + 0.30 * sin(filmTime * 4.7 + 1.3) + 0.15 * sin(filmTime * 11.3 + 0.7)
    let jump = 0.40 * sin(filmTime * 2.6 + 2.1) + 0.35 * sin(filmTime * 7.1 + 0.4) + 0.25 * sin(filmTime * 17.9 + 4.2)
    let turn = 0.60 * sin(filmTime * 1.3 + 0.9) + 0.40 * sin(filmTime * 3.7 + 5.0)
    return SIMD4<Float>(weave * Self.renderTechnicolorGateWeave,
                        jump * Self.renderTechnicolorGateWeave,
                        turn * Self.renderTechnicolorGateWeaveRotation, 0)
  }

  func advanceGateJump(outWidth: Int, outHeight: Int) {
    var jump = gateJump
    let jumpIndex = Int(projectorTime * Self.renderTechnicolorGateJumpRate)
    if jumpIndex != gateJumpIndex {
      gateJumpIndex = jumpIndex
      let reach = Self.renderTechnicolorGateJump * Float(min(outWidth, outHeight))
      let side = Float.random(in: -1...1) * Float.random(in: 0...1)
      let lift = Float.random(in: -1...1) * Float.random(in: 0...1)
      jump = SIMD2<Float>((0.5 * reach * side).rounded(), (reach * lift).rounded())
    }
    gateStep = jump - gateJump
    gateJump = jump
  }

  func advanceGrain() {
    let index = Int(projectorTime * Self.renderTechnicolorGrainRate)
    if index == grainIndex { return }
    grainIndex = index
    grainShift = SIMD2<Float>(Float(Int.random(in: 0..<Self.technicolorGrainSize)),
                              Float(Int.random(in: 0..<Self.technicolorGrainSize)))
  }

  func advanceBreath() {
    breathLight += (pictureLight - breathLight) * (1 - exp(-frameDt / Self.renderTechnicolorBreathHeatTime))
    let settled = min(projectorTime / Self.renderTechnicolorBreathSettleTime, 1)
    let refocusTime = max(Self.renderTechnicolorBreathRefocusTime * settled * settled,
                          Self.renderTechnicolorBreathHeatTime)
    breathFocus += (breathLight - breathFocus) * (1 - exp(-frameDt / refocusTime))
    breathPop *= exp(-frameDt / Self.renderTechnicolorBreathPopTime)
    if projectorTime >= breathPopDue {
      breathPop = breathPopDue > 0 ? 1 : 0
      breathPopDue = projectorTime + Float.random(in: Self.renderTechnicolorBreathPopGap)
    }
  }

  var technicolorBreath: Float {
    let filmTime = projectorTime
    let drift = 0.50 * sin(filmTime * 0.71 + 2.9) + 0.30 * sin(filmTime * 0.29 + 2.7)
      + 0.20 * sin(filmTime * 0.13 + 0.7)
    let bow = Self.renderTechnicolorBreathDrift * drift
            + Self.renderTechnicolorBreathHeat * (breathFocus - breathLight)
    let defocus = min(max(abs(bow) - Self.renderTechnicolorBreathDepthOfFocus, 0),
                      Self.renderTechnicolorBreathLimit)
    return Self.renderTechnicolorBreath * (defocus + Self.renderTechnicolorBreathPop * breathPop)
  }

  func softenDye(encoder: GPUComputeEncoder) {
    let softest = technicolorBreath + max(Self.renderTechnicolorCyanSoftness, Self.renderTechnicolorYellowSoftness)
    guard softest > Self.renderTechnicolorDefocusHandoff else { return }
    encoder.setComputePipelineState(pipelines.resample)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(dyeSoft, index: 1)
    argumentTable.setAddress(writeUniform(SIMD4<Float>(repeating: 1)), index: 0)
    dispatchGrid(encoder: encoder, width: dyeSoft.width, height: dyeSoft.height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func makeGrainCoverage(fence: UInt64) -> MTLTexture? {
    guard let coverage = Self.createTechnicolorGrain(device: device) else { return nil }
    coverage.label = "Technicolor IV grain coverage"
    residencySet.addAllocation(coverage)
    residencySet.commit()
    pendingTAAHistoryReleases.append((frame: fence, texture: coverage))
    return coverage
  }

  func bakeGrain(encoder: GPUComputeEncoder, coverage: MTLTexture) {
    let size = Self.technicolorGrainSize

    encoder.setComputePipelineState(pipelines.technicolorBakeGrainCoverage)
    argumentTable.setTexture(coverage, index: 0)
    dispatchGrid(encoder: encoder, width: size, height: size)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.technicolorBakeGrain)
    argumentTable.setTexture(technicolorGrain, index: 0)
    argumentTable.setTexture(coverage, index: 1)
    let strength = SIMD4<Float>(Self.renderTechnicolorGrain, Self.renderTechnicolorGrainCloud,
                                Self.renderTechnicolorGrainCloudChroma, Self.renderTechnicolorGrainCloudSize)
    argumentTable.setAddress(writeUniform(strength), index: 0)
    dispatchGrid(encoder: encoder, width: size, height: size)
  }

  static let technicolorHalation = SIMD4<Float>(
    renderTechnicolorHalation, renderTechnicolorHalationKnee, 0, 0)

  func runHalationPasses(encoder: GPUComputeEncoder, history: MTLTexture) {
    guard let exposure = taaExposure else { return }
    let width = (halationA.width + 15) & ~15
    let height = (halationA.height + 15) & ~15
    let coverage = SIMD2<Float>(Float(history.width) / Float(4 * exposure.width),
                                Float(history.height) / Float(4 * exposure.height))

    encoder.setComputePipelineState(pipelines.halationSource)
    argumentTable.setTexture(exposure, index: 0)
    argumentTable.setTexture(halationA, index: 1)
    argumentTable.setAddress(frameUniformsAddress, index: 0)
    argumentTable.setAddress(writeUniform(coverage), index: 1)
    dispatchGrid(encoder: encoder, width: width, height: height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    for _ in 0..<3 {
      encoder.setComputePipelineState(pipelines.blurH)
      argumentTable.setTexture(halationA, index: 0)
      argumentTable.setTexture(halationB, index: 1)
      dispatchGrid(encoder: encoder, width: width, height: height)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

      encoder.setComputePipelineState(pipelines.blurV)
      argumentTable.setTexture(halationB, index: 0)
      argumentTable.setTexture(halationA, index: 1)
      dispatchGrid(encoder: encoder, width: width, height: height)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    }
  }
}

#endif
