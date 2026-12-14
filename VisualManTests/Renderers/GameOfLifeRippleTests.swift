//
//  GameOfLifeRippleTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct GameOfLifeRippleTests {
    @Test func pressDentsTheGapAndConservesTheLiquid() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.runRipple(seconds: 1, params: harness.rippleParams(pressed: true))
      let gap = try harness.gaps()
      let centre = harness.value(gap, cellX: GameOfLifeRendererHarness.pressCell.x,
                                 cellY: GameOfLifeRendererHarness.pressCell.y)
      let displaced = gap.reduce(0) { $0 + abs($1) }
      #expect(centre < -0.25)
      #expect((gap.max() ?? 0) > 0.01)
      #expect(abs(gap.reduce(0, +)) < displaced * 1e-3)
    }

    @Test func rippleCrestTravelsAtAboutThirteenCellsPerSecond() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let params = harness.rippleParams(pressed: true)
      try harness.runRipple(seconds: 0.4, params: params)
      let early = harness.crestDistance(try harness.gaps())
      try harness.runRipple(seconds: 0.3, params: params)
      let late = harness.crestDistance(try harness.gaps())
      let speed = (late - early) / 0.3
      #expect(speed > 10 && speed < 18)
    }

    @Test func largerCellsCarryTheRippleAcrossFewerOfThem() async throws {
      let scale: Float = 0.56
      let reference = try await GameOfLifeRendererHarness()
      try reference.runRipple(seconds: 0.7, params: reference.rippleParams(pressed: true))
      let scaled = try await GameOfLifeRendererHarness()
      scaled.useBendKernel(lengthScale: scale)
      try scaled.runRipple(seconds: 0.7, params: scaled.rippleParams(pressed: true, lengthScale: scale))
      let scaledCrest = scaled.crestDistance(try scaled.gaps())
      let referenceCrest = reference.crestDistance(try reference.gaps())
      #expect(abs(scaledCrest / referenceCrest - scale) < 0.12,
              "crest at \(scaledCrest) cells scaled, \(referenceCrest) cells at the reference size")
    }

    @Test func releasedPressSettlesBackToRest() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.runRipple(seconds: 0.5, params: harness.rippleParams(pressed: true))
      var settle = harness.rippleParams(pressed: false)
      try harness.runRipple(seconds: 4, params: settle)
      settle.settleRate = GameOfLifeRenderer.rippleFadeRate
      try harness.runRipple(seconds: 2, params: settle)
      let gap = try harness.gaps()
      #expect(gap.allSatisfy { abs($0) < 2e-3 })
    }

    @Test func rendererTakesItsLengthScaleFromTheDisplayDensity() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      renderer.lastDrawableWidth = GameOfLifeRendererHarness.cellsWide * GameOfLifeRendererHarness.cellPixels
      renderer.lastDrawableHeight = GameOfLifeRendererHarness.cellsHigh * GameOfLifeRendererHarness.cellPixels
      #expect(renderer.updateRipple().params.lengthScale == 1)

      let cellCentimetres: Float = 0.5
      renderer.setDisplayDensity(pixelsPerCentimetre: Float(GameOfLifeRendererHarness.cellPixels) / cellCentimetres)
      let expected = GameOfLifeRenderer.rippleReferenceCellCentimetres / cellCentimetres
      #expect(abs(renderer.updateRipple().params.lengthScale - expected) < 1e-4)
    }
  }
}

#endif
