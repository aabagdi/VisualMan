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

    @Test func rippleArrivesQuicklyAndDiesOutWithDistance() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let press = GameOfLifeRendererHarness.pressCell
      let distances: [Float] = [6, 9, 20]
      var peaks = [Float](repeating: 0, count: distances.count)
      var arrivals = [Float](repeating: 0, count: distances.count)
      for frame in 1...30 {
        try harness.runRipple(seconds: 0.05, params: harness.rippleParams(pressed: frame <= 6))
        let gap = try harness.gaps()
        for (index, distance) in distances.enumerated() {
          let height = abs(harness.value(gap, cellX: press.x, cellY: press.y + distance))
          if height > peaks[index] {
            peaks[index] = height
            arrivals[index] = Float(frame) * 0.05
          }
        }
      }
      #expect(arrivals[1] < 0.36, "nine cells out the ripple peaked after \(arrivals[1]) s")
      #expect(peaks[1] > 0.01)
      #expect(peaks[2] < peaks[0] * 0.05, "peak \(peaks[2]) at twenty cells, \(peaks[0]) at six")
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

    @Test func draggedPressDentsTheWholePathOfTheFrame() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let press = GameOfLifeRendererHarness.pressCell
      var params = harness.rippleParams(pressed: true)
      params.origins[0] = SIMD2(press.x - 6, press.y)
      try harness.runRipple(seconds: 0.5, params: params)
      let gap = try harness.gaps()
      let swept = harness.value(gap, cellX: press.x - 3, cellY: press.y)
      let beside = harness.value(gap, cellX: press.x - 3, cellY: press.y - 6)
      #expect(swept < -0.1)
      #expect(beside > swept * 0.3)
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
