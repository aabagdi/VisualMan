//
//  LiquidLightConvectionTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/26/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightConvectionTests {
    private func strongestRise(_ harness: LiquidLightRendererHarness) throws -> Float {
      let values = channel(try harness.transfer.floats(of: harness.renderer.convection.spread), 2, of: 4)
      #expect(values.allSatisfy { $0.isFinite && abs($0) <= 2 })
      return values.max() ?? 0
    }

    private func warm(_ harness: LiquidLightRendererHarness, frames: Int, holding warmth: Float? = nil) throws {
      for _ in 0..<frames {
        if let warmth { harness.renderer.convection.warmth = warmth }
        harness.renderer.wallClock += harness.renderer.frameDt
        try harness.frame { harness.renderer.stepConvection(encoder: $0) }
      }
    }

    @Test func aColdDishDoesNotRollButAWarmOneDoes() async throws {
      let harness = try await LiquidLightRendererHarness()
      harness.renderer.frameDt = 1.0 / 60.0
      try warm(harness, frames: 600, holding: 0)
      #expect(try strongestRise(harness) < 0.05)
      try warm(harness, frames: 2400, holding: 1)
      #expect(try strongestRise(harness) > 0.8)
    }

    @Test(arguments: [30, 120])
    func warmCellsStaySteadyAtAnyFrameRate(framesPerSecond: Int) async throws {
      let harness = try await LiquidLightRendererHarness()
      harness.renderer.frameDt = 1 / Float(framesPerSecond)
      try warm(harness, frames: 40 * framesPerSecond, holding: 1)
      let rise = try strongestRise(harness)
      #expect(rise > 0.8 && rise < 2)
    }

    @Test func tiltingTheDishBreaksUpTheCells() async throws {
      let harness = try await LiquidLightRendererHarness()
      harness.renderer.frameDt = 1.0 / 60.0
      try warm(harness, frames: 2400, holding: 1)
      harness.renderer.pooled = 1
      try warm(harness, frames: 1800, holding: 1)
      #expect(try strongestRise(harness) < 0.1)
    }

    @Test func theDishWarmsGraduallyAndSelectingItAgainCoolsIt() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      #expect(renderer.convection.warmth == 0)
      _ = try harness.renderFrames(120)
      let early = renderer.convection.warmth
      _ = try harness.renderFrames(120)
      #expect(early > 0.01 && renderer.convection.warmth > early && renderer.convection.warmth < 0.2)

      let cache = VisualizerRendererCache()
      _ = await cache.renderer(LiquidLightRenderer.self) { renderer }
      cache.beginUse(LiquidLightRenderer.self)
      #expect(renderer.convection.warmth == 0 && renderer.convection.startsCold)

      _ = try harness.renderFrames(30)
      let warmed = renderer.convection.warmth
      cache.beginUse(LiquidLightRenderer.self)
      #expect(warmed > 0 && renderer.convection.warmth == warmed, "a second screen must not cool the dish")

      cache.endUse(LiquidLightRenderer.self)
      cache.endUse(LiquidLightRenderer.self)
      cache.beginUse(LiquidLightRenderer.self)
      #expect(renderer.convection.warmth == 0)
    }

    @Test func rollingKeepsTheAmountOfEachDye() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      let width = 181
      let height = 393
      let (phase, scratch) = try harness.makePhaseTextures(width: width, height: height)
      renderer.frameDt = 1.0 / 60.0
      try harness.seed(phase)
      try warm(harness, frames: 2400, holding: 1)
      func amounts() throws -> [Float] {
        let values = try harness.transfer.floats(of: phase)
        return (0..<4).map { layer in
          channel(values, layer, of: 4).enumerated().reduce(0) { total, cell in
            let offset = SIMD2(Float(cell.offset % width) + 0.5 - Float(width) / 2,
                               Float(cell.offset / width) + 0.5 - Float(height) / 2)
            let inside = (offset * offset).sum().squareRoot() < LiquidLightRenderer.floorRadius * Float(height)
            return inside ? total + (1 + cell.element) / 2 : total
          }
        }
      }
      let before = try amounts()
      for _ in 0..<300 {
        let resting = try #require(renderer.ensureWaveTextures())
        try harness.frame {
          let waves = renderer.stepWaves(encoder: $0, textures: resting)
          renderer.flowPhase(encoder: $0, phase: phase, scratch: scratch, waves: waves)
        }
      }
      let after = try amounts()
      for layer in 0..<4 {
        #expect(abs(after[layer] / before[layer] - 1) < 0.05, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }
  }
}

#endif
