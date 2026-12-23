//
//  GameOfLifeDisplayTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
import UIKit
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

    @Test func evenPressShiftsTheColourEquallyAcrossTheScreen() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, _ in false }
      let rest = try harness.render()
      try harness.fillGap(-0.15)
      let pressed = try harness.render()
      let centre = pressed.colour(cellX: 11, cellY: 24) / rest.colour(cellX: 11, cellY: 24)
      #expect(abs(centre.y - 1) > 0.05)
      for (cellX, cellY) in [(0, 0), (21, 0), (0, 47), (21, 47), (11, 2)] {
        let ratio = pressed.colour(cellX: cellX, cellY: cellY) / rest.colour(cellX: cellX, cellY: cellY)
        let difference = ratio - centre
        #expect(max(abs(difference.x), abs(difference.y), abs(difference.z)) < 0.04,
                "cell (\(cellX), \(cellY)): \(ratio) vs \(centre)")
      }
    }

    @Test func headOnFallbackMatchesTheShippedTable() throws {
      let asset = try #require(NSDataAsset(name: "stn_view_table")?.data)
      let gaps = GameOfLifeRenderer.viewTableGaps
      let directions = GameOfLifeRenderer.viewTableDirections
      let tableBytes = gaps * directions * directions * 4
      let headOnStart = ((directions / 2) * directions + directions / 2) * gaps * 4
      let bytes = [UInt8](asset)
      for (index, expected) in [GameOfLifeRenderer.headOnOffTable, GameOfLifeRenderer.headOnOnTable].enumerated() {
        let start = index * tableBytes + headOnStart
        #expect(Array(bytes[start..<(start + gaps * 4)]) == expected)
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
      #expect(abs(bulgedContrast) < restContrast * 0.4)
    }

    @Test func slightBulgeKeepsMostOfTheContrast() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      let restContrast = rest.meanColour(live: false).y - rest.meanColour(live: true).y
      try harness.fillGap(0.03)
      let bulged = try harness.render()
      let bulgedContrast = bulged.meanColour(live: false).y - bulged.meanColour(live: true).y
      #expect(bulgedContrast > restContrast * 0.6 && bulgedContrast < restContrast)
    }

    @Test func lightSqueezeTurnsTheBackgroundCyan() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render().meanColour(live: false)
      try harness.fillGap(-0.17)
      let squeezed = try harness.render().meanColour(live: false)
      #expect(squeezed.x < rest.x - 0.2)
      #expect(squeezed.z > rest.z + 0.05)
    }

    @Test func firmSqueezeSwitchesTheBackgroundOn() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      try harness.fillGap(-0.42)
      let squeezed = try harness.render()
      let live = rest.meanColour(live: true)
      let background = squeezed.meanColour(live: false)
      #expect(background.y < live.y + 0.05)
      #expect(abs(background.y - squeezed.meanColour(live: true).y) < 0.05)
    }

    @Test func deepSqueezeLeavesLiveCellsNoDarkerThanTheBackground() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      try harness.fillGap(-0.45)
      let squeezed = try harness.render()
      let live = squeezed.meanColour(live: true)
      let background = squeezed.meanColour(live: false)
      #expect(live.x >= background.x - 0.01)
      #expect(live.y >= background.y - 0.01)
    }

    @Test func gapSlopeAlongThePanelAxisYellowsOneSideOfADent() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let middle = Float(harness.gridWidth) / 2
      try harness.fillGap { texelX, _ in (Float(texelX) - middle) * 0.006 }
      let rising = try harness.render().meanColour(live: false)
      try harness.fillGap { texelX, _ in (middle - Float(texelX)) * 0.006 }
      let falling = try harness.render().meanColour(live: false)
      #expect(rising.z < falling.z - 0.004)
    }

    @Test func reversingTheLobeAxisSwapsTheYellowSide() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let middle = Float(harness.gridWidth) / 2
      try harness.fillGap { texelX, _ in (Float(texelX) - middle) * 0.006 }
      let along = try harness.render(lobeAxis: SIMD2(1, 0)).meanColour(live: false)
      let against = try harness.render(lobeAxis: SIMD2(-1, 0)).meanColour(live: false)
      #expect(along.z < against.z - 0.005)
    }

    @Test func lobeAxisTurnsToFollowAMovingFinger() async throws {
      let harness = try await GameOfLifeRendererHarness()
      var params = harness.rippleParams(pressed: true)
      let resting = harness.renderer.updateLobeAxis(ripple: params)
      #expect(resting == GameOfLifeRenderer.lobeAxisAtRest)
      params.origins[0] = SIMD2(GameOfLifeRendererHarness.pressCell.x, GameOfLifeRendererHarness.pressCell.y - 0.5)
      var axis = resting
      for _ in 0..<60 { axis = harness.renderer.updateLobeAxis(ripple: params) }
      #expect(axis.y > 0.95)
      params.origins[0] = SIMD2(GameOfLifeRendererHarness.pressCell.x, GameOfLifeRendererHarness.pressCell.y)
      #expect(harness.renderer.updateLobeAxis(ripple: params) == axis)
    }

    @Test func hardPressRimShowsDarkTicksOnlyAlongItsSpokes() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, _ in false }
      let centre = SIMD2(harness.gridWidth / 2, harness.gridHeight / 2)
      let cell = centre / GameOfLifeRenderer.rippleTexelsPerCell
      let diagonal = SIMD2<Float>(0.70710678, 0.70710678)
      try harness.fillGap { texelX, _ in min(max(-0.3 + Float(texelX - centre.x - 2) * 0.045, -0.45), -0.15) }
      let onSpoke = try harness.render(lobeAxis: diagonal).colour(cellX: cell.x, cellY: cell.y)
      try harness.fillGap { _, texelY in min(max(-0.3 + Float(texelY - centre.y - 2) * 0.045, -0.45), -0.15) }
      let betweenSpokes = try harness.render(lobeAxis: diagonal).colour(cellX: cell.x, cellY: cell.y)
      #expect(onSpoke.y < betweenSpokes.y - 0.015)
    }

    @Test func liveCellsFadeWhereTheLiquidIsFlowing() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let rest = try harness.render()
      let restContrast = rest.meanColour(live: false).y - rest.meanColour(live: true).y
      try harness.fillGap(0, disturbance: 0.1)
      let stirred = try harness.render()
      let stirredContrast = stirred.meanColour(live: false).y - stirred.meanColour(live: true).y
      try harness.fillGap(0, disturbance: 0.4)
      let churned = try harness.render()
      let churnedContrast = churned.meanColour(live: false).y - churned.meanColour(live: true).y
      #expect(stirredContrast > restContrast * 0.9)
      #expect(churnedContrast < restContrast * 0.75 && churnedContrast > restContrast * 0.4)
      #expect(churned.meanColour(live: false).y < rest.meanColour(live: false).y - 0.01)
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
