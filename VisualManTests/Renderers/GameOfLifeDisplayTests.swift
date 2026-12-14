//
//  GameOfLifeDisplayTests.swift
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
  @Suite struct GameOfLifeDisplayTests {
    @Test func fingerWarmsTheContactPatchOnly() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.runWarmth(seconds: 1, params: harness.rippleParams(pressed: true, rippleDt: 1.0 / 60.0))
      let warmth = try harness.warmth()
      let press = GameOfLifeRendererHarness.pressCell
      let centre = harness.value(warmth, cellX: press.x, cellY: press.y)
      #expect(centre > 0.3 && centre < 0.6)
      #expect(harness.value(warmth, cellX: press.x, cellY: press.y + 10) < 0.01)
    }

    @Test func warmthFadesAfterTheFingerLifts() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let press = GameOfLifeRendererHarness.pressCell
      try harness.runWarmth(seconds: 1, params: harness.rippleParams(pressed: true, rippleDt: 1.0 / 60.0))
      let heated = harness.value(try harness.warmth(), cellX: press.x, cellY: press.y)
      try harness.runWarmth(seconds: 5, params: harness.rippleParams(pressed: false, rippleDt: 1.0 / 60.0))
      let cooled = harness.value(try harness.warmth(), cellX: press.x, cellY: press.y)
      #expect(cooled > 0 && cooled < heated * 0.5)
    }

    @Test func warmthKeepsSteppingAfterTheTouchThenFadesAndStops() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let ripple = GameOfLifeRippleParams()
      #expect(renderer.updateWarmth(ripple: ripple) == nil)

      renderer.warmthActiveUntil = harness.clock.time + GameOfLifeRenderer.rippleFadeSeconds + 5
      #expect(renderer.updateWarmth(ripple: ripple)?.settleRate == 0)

      renderer.warmthActiveUntil = harness.clock.time + GameOfLifeRenderer.rippleFadeSeconds / 2
      #expect(renderer.updateWarmth(ripple: ripple)?.settleRate == GameOfLifeRenderer.rippleFadeRate)
    }

    @Test func viewTablesLoadAtFullSize() async throws {
      let tables = try await GameOfLifeRendererHarness().renderer.viewTables
      for table in [tables.offTable, tables.onTable] {
        #expect(table.textureType == .type3D)
        #expect(table.width == 49 && table.height == 17 && table.depth == 17)
      }
    }

    @Test func liveCellsFadeWhereTheGapBulges() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      let restContrast = rest.meanColour(live: false).y - rest.meanColour(live: true).y
      try harness.fillGap(0.2)
      let bulged = try harness.render()
      let bulgedContrast = bulged.meanColour(live: false).y - bulged.meanColour(live: true).y
      #expect(restContrast > 0.2)
      #expect(abs(bulgedContrast) < 0.05)
    }

    @Test func slightBulgeKeepsMostOfTheContrast() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      let restContrast = rest.meanColour(live: false).y - rest.meanColour(live: true).y
      try harness.fillGap(0.05)
      let bulged = try harness.render()
      let bulgedContrast = bulged.meanColour(live: false).y - bulged.meanColour(live: true).y
      #expect(bulgedContrast > restContrast * 0.6 && bulgedContrast < restContrast)
    }

    @Test func tiltingTowardsTheLeftYellowsTheBackground() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render().meanColour(live: false)
      let tilted = try harness.render(tilt: SIMD2(-0.4, 0)).meanColour(live: false)
      #expect(tilted.z < rest.z - 0.03)
    }

    @Test func tiltLowersLiveCellContrast() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      let tilted = try harness.render(tilt: SIMD2(-0.45, 0.45))
      let restContrast = rest.meanColour(live: false).y - rest.meanColour(live: true).y
      let tiltedContrast = tilted.meanColour(live: false).y - tilted.meanColour(live: true).y
      #expect(tiltedContrast < restContrast)
    }
  }
}

#endif
