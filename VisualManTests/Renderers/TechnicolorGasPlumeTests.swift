//
//  TechnicolorGasPlumeTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal
import simd
import Testing
@testable import VisualMan

extension BaseSuite.TechnicolorGasSimulationTests {
  @Test func projectionSwellsGasAtTheSourceAndDrainsItElsewhere() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    let centre = Float(harness.width) / 2
    let swell: Float = 0.1
    renderer.expansionSources = [SIMD4(centre, centre, 12, swell)]
    try harness.uploadVelocity { _, _ in .zero }
    try harness.frame { renderer.projectPressure(encoder: $0, multigridCycles: 3, expands: true) }

    let divergence = harness.divergence(try harness.velocity())
    let middle = harness.height / 2 * harness.width + harness.width / 2
    #expect(abs(divergence[middle] - swell) < 0.2 * swell)
    let faraway = divergence.indices.filter { index in
      let offset = SIMD2(Float(index % harness.width), Float(index / harness.width)) - centre
      return (offset * offset).sum() > 40 * 40
    }
    let drain = faraway.reduce(0) { $0 + divergence[$1] } / Float(faraway.count)
    let expectedDrain = swell * .pi * 12 * 12 / Float(divergence.count)
    #expect(abs(drain + expectedDrain) < 0.5 * expectedDrain)
    let net = divergence.reduce(0, +) / Float(divergence.count)
    #expect(abs(net) < 0.02 * swell)

    try harness.uploadVelocity { _, _ in .zero }
    try harness.frame { renderer.projectPressure(encoder: $0, multigridCycles: 3) }
    let still = try harness.velocity()
    #expect(harness.rms(still) < 1e-4)
  }

  @Test func clumpNoiseFillsItsRangeAndTilesWithoutASeam() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let noise = try harness.transfer.floats(of: harness.renderer.clumpNoise)
    let size = harness.renderer.clumpNoise.width
    #expect((noise.max() ?? 0) > 0.7 && (noise.min() ?? 0) < -0.7)
    #expect(abs(noise.reduce(0, +) / Float(noise.count)) < 0.05)

    func steepest(from column: Int, to neighbour: Int) -> Float {
      (0..<size).map { abs(noise[$0 * size + column] - noise[$0 * size + neighbour]) }.max() ?? 0
    }
    let inside = (0..<(size - 1)).map { steepest(from: $0, to: $0 + 1) }.max() ?? 0
    #expect(steepest(from: size - 1, to: 0) <= inside)
  }

  @Test func freshGasIsTaggedAtThePuffAndAgesAway() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0
    try harness.uploadVelocity { _, _ in .zero }

    func freshest(afterFrames frames: Int) throws -> Float {
      for _ in 0..<frames {
        try harness.frame { encoder in
          renderer.smoothDyeVelocity(encoder: encoder)
          renderer.stirDyeVelocity(encoder: encoder)
        }
      }
      return channel(try harness.transfer.floats(of: renderer.turbulence.front), 2, of: 4).max() ?? 0
    }

    let centre = Float(harness.width) / 2
    renderer.freshSources = [SIMD4(centre, centre, 16, 1)]
    let tagged = try freshest(afterFrames: 2)
    #expect(tagged > 0.8)

    renderer.freshSources = []
    let aged = try freshest(afterFrames: 60)
    let expected = tagged * exp(-1 / TechnicolorGasRenderer.puffFreshTime)
    #expect(aged > 0.1 && aged <= expected * 1.1)
  }

  @Test(arguments: [Float(0), 1]) func onlyAgedCurlsBlurIntoAVeil(fresh: Float) async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0
    let width = harness.width
    var stripes = [Float](repeating: 0, count: width * harness.height * 4)
    for cell in 0..<(width * harness.height) where (cell % width / 4).isMultiple(of: 2) { stripes[cell * 4] = 1 }
    try harness.transfer.upload(stripes, to: renderer.dyeB)
    let air = renderer.turbulence.front
    let cell: [Float] = [0, 0, fresh, 1]
    try harness.transfer.upload((0..<(air.width * air.height)).flatMap { _ in cell }, to: air)

    try harness.frame { encoder in
      for _ in 0..<20 {
        renderer.diffuseDye(encoder: encoder, bass: 0, mid: 0, decay: 1)
        encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
        swap(&renderer.dyeA, &renderer.dyeB)
      }
    }
    let dye = channel(try harness.transfer.floats(of: renderer.dyeB), 0, of: 4)
    let row = harness.height / 2 * width
    let middle = dye[(row + 40)..<(row + 88)]
    let contrast = (middle.max() ?? 0) - (middle.min() ?? 0)
    #expect(fresh > 0 ? contrast > 0.25 : contrast < 0.15)
    #expect(abs(middle.reduce(0, +) / Float(middle.count) - 0.5) < 0.05)
  }

  @Test func agedCurlsCalmDownWhileFreshOnesKeepSpinning() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    let air = renderer.turbulence.front
    let wave = 2 * Float.pi / 16

    func speedAfterPullback(calm: Float) throws -> Float {
      try harness.uploadVelocity { column, _ in SIMD2(0, 0.2 * sin(Float(column) * wave)) }
      try harness.transfer.upload((0..<(air.width * air.height)).flatMap { _ in [0, 0, 0, calm] }, to: air)
      try harness.frame { encoder in
        renderer.reinitFlowMap(encoder: encoder)
        encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
        renderer.covectorPullback(encoder: encoder, psi: renderer.psiA, dissipation: 1,
                                  statsAddress: renderer.currentStretchStatsAddress, span: 1)
      }
      return harness.rms(try harness.transfer.floats(of: renderer.velocityB))
    }

    let spinning = try speedAfterPullback(calm: 0)
    let calmed = try speedAfterPullback(calm: 1)
    #expect(calmed < 0.95 * spinning)
    #expect(calmed > 0.5 * spinning)
  }

  @Test func aHitThatStaysLoudKeepsFlowingWithoutClearAir() {
    var puff = Puff()
    let frameDt: Float = 1.0 / 60.0
    puff.advance(by: frameDt, hit: 2, level: 0.8)
    for _ in 0..<90 {
      puff.advance(by: frameDt, hit: 0, level: 0.7)
      #expect(puff.air < 0.01)
      #expect(puff.gate >= TechnicolorGasRenderer.puffStream * 0.99)
    }
  }

  @Test func aHitFiresOnePuffThenClearAirThenTheStreamReturns() {
    var puff = Puff()
    let frameDt: Float = 1.0 / 60.0
    #expect(puff.gate == TechnicolorGasRenderer.puffStream)
    #expect(puff.swell == 0)

    puff.advance(by: frameDt, hit: 2, level: 0.8)
    puff.advance(by: frameDt, hit: 2, level: 0.8)
    puff.advance(by: frameDt, hit: 0, level: 0.8)
    #expect(puff.pressure > 0.8)
    #expect(puff.air < 0.1)

    while puff.age < TechnicolorGasRenderer.puffAirTime { puff.advance(by: frameDt, hit: 0, level: 0) }
    #expect(puff.gate < 0.1)
    #expect(puff.air > 0.9)
    #expect(puff.held(0) > 0.7)

    for _ in 0..<120 { puff.advance(by: frameDt, hit: 0, level: 0.1) }
    #expect(puff.gate == TechnicolorGasRenderer.puffStream)
    #expect(puff.held(0.1) == 0.1)
  }

  @Test(arguments: [Float(1), 8]) func plumeDragSlowsFastGasMoreThanDriftingGas(speed: Float) async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    let span: Float = 6
    try harness.uploadVelocity { _, _ in SIMD2(speed, 0) }
    try harness.frame { encoder in
      renderer.reinitFlowMap(encoder: encoder)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      renderer.covectorPullback(encoder: encoder, psi: renderer.psiA, dissipation: 1,
                                statsAddress: renderer.currentStretchStatsAddress, span: span)
    }
    let slowed = try harness.transfer.floats(of: renderer.velocityB)
    let centre = slowed[(harness.height / 2 * harness.width + harness.width / 2) * 2]
    let reach = renderer.gridScale * TechnicolorGasRenderer.plumeReach
    #expect(abs(centre - speed / (1 + span * speed / reach)) < 0.02 * speed)
  }

  @Test func shearRaisesTurbulenceWhichDiesDownInStillGas() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0

    func stir(frames: Int) throws -> Float {
      for _ in 0..<frames {
        try harness.frame { encoder in
          renderer.smoothDyeVelocity(encoder: encoder)
          renderer.stirDyeVelocity(encoder: encoder)
        }
      }
      let turbulence = try harness.transfer.floats(of: renderer.turbulence.front)
      #expect(turbulence.allSatisfy { $0.isFinite })
      return channel(turbulence, 0, of: 4).max() ?? 0
    }

    try harness.uploadVelocity { _, _ in SIMD2(1, 0.5) }
    let uniform = try stir(frames: 10)
    #expect(uniform < 0.01)

    let height = Float(harness.height)
    try harness.uploadVelocity { _, row in SIMD2(3 * sin(Float(row) / height * 8 * .pi), 0) }
    let driven = try stir(frames: 30)
    #expect(driven > 0.2)
    #expect(driven <= TechnicolorGasRenderer.turbulenceMaxSpeed)

    try harness.uploadVelocity { _, _ in .zero }
    let settling = try stir(frames: 30)
    #expect(settling < driven * 0.6)
    let settled = try stir(frames: 60)
    #expect(settled < settling)
  }
}

#endif
