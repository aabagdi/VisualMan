//
//  GameOfLifeResponseTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/13/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal
import Testing
@testable import VisualMan

private final class ResponseTouchMarker {}

extension BaseSuite {
  @MainActor
  @Suite struct GameOfLifeResponseTests {
    @Test func stepStoresTheDarknessEachCellHasReached() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      try harness.fillSim { column, row in row == 10 && (5...7).contains(column) }
      let first = try #require(renderer.simA)
      let second = try #require(renderer.simB)
      let response = try #require(renderer.cellResponseTexture)
      try harness.fillResponses(SIMD2(3, 3))
      var params = harness.lifeParams()
      params.previousStepSpan = 0.07
      try harness.frame { encoder in
        renderer.encodeCellResponse(encoder: encoder, response: response, params: params)
        renderer.encodeStep(encoder: encoder, simA: first, simB: second, params: params)
        renderer.encodeStep(encoder: encoder, simA: second, simB: first, params: params)
      }
      try harness.finish()

      func level(of texture: MTLTexture, column: Int, row: Int) -> Float {
        var cell = [UInt8](repeating: 0, count: 2)
        texture.getBytes(&cell, bytesPerRow: 2, from: MTLRegionMake2D(column, row, 1, 1), mipmapLevel: 0)
        return Float(cell[1]) / 255
      }
      #expect(level(of: second, column: 6, row: 9) == 0)
      #expect(level(of: second, column: 5, row: 10) == 1)
      #expect(level(of: second, column: 6, row: 10) == 1)
      #expect(abs(level(of: first, column: 6, row: 9) - (1 - exp(-0.07 / 0.03))) < 0.01)
      #expect(abs(level(of: first, column: 5, row: 10) - exp(-0.07 / 0.045)) < 0.01)
      #expect(level(of: first, column: 6, row: 10) == 1)
    }

    @Test func cellResponsePassWritesEachCellsSettleTimeScale() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let response = try #require(renderer.cellResponseTexture)
      try harness.fillResponses(SIMD2(3, 3))
      try harness.fillGap { _, texelY in texelY < harness.gridHeight / 2 ? -0.3 : 0.3 }
      try harness.fillWarmth(1)
      let params = harness.lifeParams()
      try harness.frame { renderer.encodeCellResponse(encoder: $0, response: response, params: params) }
      try harness.finish()

      let values = try harness.responses()
      let kelvin: Float = 6
      let fall = exp(-0.04 * kelvin)
      let rise = fall * exp(-0.022 * kelvin)
      let cellsWide = GameOfLifeRendererHarness.cellsWide
      for (row, film) in [(5, Float(0.7)), (40, Float(1.3))] {
        let expected = SIMD2(rise, fall) * film * film
        for column in [0, 11, cellsWide - 1] {
          let value = values[row * cellsWide + column]
          #expect(abs(value.x - expected.x) < 0.01 && abs(value.y - expected.y) < 0.01,
                  "cell (\(column), \(row)): \(value) vs \(expected)")
        }
      }
    }

    @Test func idleFramesLeaveTheCellResponseAloneAndTouchedFramesRefreshIt() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let width = GameOfLifeRendererHarness.cellsWide * GameOfLifeRendererHarness.cellPixels
      let height = GameOfLifeRendererHarness.cellsHigh * GameOfLifeRendererHarness.cellPixels
      try harness.fillResponses(SIMD2(3, 3))
      for _ in 0..<3 {
        _ = try harness.encodeFrame(drawableWidth: width, drawableHeight: height)
      }
      try harness.finish()
      let idle = try harness.responses()
      #expect(idle.allSatisfy { $0 == SIMD2<Float>(3, 3) })

      let marker = ResponseTouchMarker()
      renderer.setTouches([VisualizerTouch(id: ObjectIdentifier(marker), position: CGPoint(x: 0.5, y: 0.3),
                                           radius: 0.05, pressure: 1)])
      _ = try harness.encodeFrame(drawableWidth: width, drawableHeight: height)
      try harness.finish()
      let touched = try harness.responses()
      let largestShift = touched.map { (response: SIMD2<Float>) -> Float in
        max(abs(response.x - 1), abs(response.y - 1))
      }.max() ?? .infinity
      #expect(largestShift < 0.5)
    }

    @Test func cellsFadeBetweenStepsInsteadOfJumping() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      func liveLuma(stepElapsed: Float) throws -> Float {
        try harness.render(stepElapsed: stepElapsed).meanColour(live: true).y
      }
      func deadLuma(stepElapsed: Float) throws -> Float {
        try harness.render(stepElapsed: stepElapsed).meanColour(live: false).y
      }
      #expect(abs(try liveLuma(stepElapsed: 0) - liveLuma(stepElapsed: 0.2)) < 0.005)
      #expect(abs(try deadLuma(stepElapsed: 0) - deadLuma(stepElapsed: 0.2)) < 0.005)

      let texture = try #require(harness.renderer.simA)
      let cellCount = GameOfLifeRendererHarness.cellsWide * GameOfLifeRendererHarness.cellsHigh
      var cells = [UInt8](repeating: 0, count: cellCount * 2)
      for cellY in 0..<GameOfLifeRendererHarness.cellsHigh {
        for cellX in 0..<GameOfLifeRendererHarness.cellsWide {
          let index = (cellY * GameOfLifeRendererHarness.cellsWide + cellX) * 2
          let live = (cellX + cellY).isMultiple(of: 2)
          cells[index] = live ? 255 : 0
          cells[index + 1] = live ? 0 : 255
        }
      }
      texture.replace(region: MTLRegionMake2D(0, 0, GameOfLifeRendererHarness.cellsWide,
                                              GameOfLifeRendererHarness.cellsHigh),
                      mipmapLevel: 0, withBytes: &cells, bytesPerRow: GameOfLifeRendererHarness.cellsWide * 2)
      let bornStart = try liveLuma(stepElapsed: 0)
      let bornMiddle = try liveLuma(stepElapsed: 0.03)
      let bornEnd = try liveLuma(stepElapsed: 0.4)
      #expect(bornStart > bornMiddle + 0.05 && bornMiddle > bornEnd + 0.05)
      let diedStart = try deadLuma(stepElapsed: 0)
      let diedMiddle = try deadLuma(stepElapsed: 0.045)
      let diedEnd = try deadLuma(stepElapsed: 0.5)
      #expect(diedStart + 0.05 < diedMiddle && diedMiddle + 0.05 < diedEnd)
      #expect(abs(bornEnd - diedStart) < 0.01 && abs(bornStart - diedEnd) < 0.01)
    }

    @Test(arguments: [SIMD2(1206, 2622), SIMD2(1179, 2556), SIMD2(1320, 2868)])
    func everyCellBoundaryHasAGridLine(drawable: SIMD2<Int>) async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, _ in false }
      let board = try harness.render(width: drawable.x, height: drawable.y)
      let rowLines = (2..<drawable.y).count { pixelY in
        board.green(pixelX: 30, pixelY: pixelY) < board.green(pixelX: 30, pixelY: pixelY - 2) * 0.9
      }
      let columnLines = (2..<drawable.x).count { pixelX in
        board.green(pixelX: pixelX, pixelY: 30) < board.green(pixelX: pixelX - 2, pixelY: 30) * 0.9
      }
      #expect(rowLines == GameOfLifeRendererHarness.cellsHigh - 1)
      #expect(columnLines == GameOfLifeRendererHarness.cellsWide - 1)
    }

    private func fillBornBlock(_ texture: MTLTexture) {
      let cellsWide = GameOfLifeRendererHarness.cellsWide
      let cellsHigh = GameOfLifeRendererHarness.cellsHigh
      var cells = [UInt8](repeating: 0, count: cellsWide * cellsHigh * 2)
      for cellY in 20...21 {
        for cellX in 10...11 { cells[(cellY * cellsWide + cellX) * 2] = 255 }
      }
      texture.replace(region: MTLRegionMake2D(0, 0, cellsWide, cellsHigh), mipmapLevel: 0,
                      withBytes: &cells, bytesPerRow: cellsWide * 2)
    }

    @Test func thinnerGapSwitchesFasterAndThickerSlower() async throws {
      var levels = [Float]()
      for gap: Float in [-0.3, 0, 0.3] {
        let harness = try await GameOfLifeRendererHarness()
        let renderer = harness.renderer
        let source = try #require(renderer.simA)
        let target = try #require(renderer.simB)
        fillBornBlock(source)
        try harness.fillGap(gap)
        var params = harness.lifeParams()
        params.previousStepSpan = 0.03
        try harness.step(params: params)
        var cell = [UInt8](repeating: 0, count: 2)
        target.getBytes(&cell, bytesPerRow: 2, from: MTLRegionMake2D(10, 20, 1, 1), mipmapLevel: 0)
        let film = 1 + gap
        #expect(abs(Float(cell[1]) / 255 - (1 - exp(-1 / (film * film)))) < 0.01)
        levels.append(Float(cell[1]) / 255)
      }
      #expect(levels[0] > levels[1] + 0.1 && levels[1] > levels[2] + 0.1)
    }

    @Test func drawnLevelCarriesAcrossAStepUnderAnUnevenPress() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let source = try #require(renderer.simA)
      let target = try #require(renderer.simB)
      fillBornBlock(source)
      try harness.fillGap { texelX, _ in texelX % 4 < 2 ? -0.3 : 0.3 }
      let before = try harness.render(stepElapsed: 0.03)

      var params = harness.lifeParams()
      params.previousStepSpan = 0.03
      try harness.step(params: params)
      let cellsWide = GameOfLifeRendererHarness.cellsWide
      let cellsHigh = GameOfLifeRendererHarness.cellsHigh
      var stepped = [UInt8](repeating: 0, count: cellsWide * cellsHigh * 2)
      target.getBytes(&stepped, bytesPerRow: cellsWide * 2,
                      from: MTLRegionMake2D(0, 0, cellsWide, cellsHigh), mipmapLevel: 0)
      source.replace(region: MTLRegionMake2D(0, 0, cellsWide, cellsHigh), mipmapLevel: 0,
                     withBytes: &stepped, bytesPerRow: cellsWide * 2)
      let after = try harness.render(stepElapsed: 0)

      let cellPixels = GameOfLifeRendererHarness.cellPixels
      var largest: Float = 0
      for pixelY in (20 * cellPixels)..<(22 * cellPixels) {
        for pixelX in (10 * cellPixels)..<(12 * cellPixels) {
          largest = max(largest, abs(before.green(pixelX: pixelX, pixelY: pixelY)
                                     - after.green(pixelX: pixelX, pixelY: pixelY)))
        }
      }
      #expect(largest < 0.02)
    }

    @Test func warmPanelSwitchesFasterAndTurnsOnFasterThanOff() async throws {
      func levels(warmth: Float) async throws -> (born: Float, died: Float) {
        let harness = try await GameOfLifeRendererHarness()
        let renderer = harness.renderer
        let source = try #require(renderer.simA)
        let target = try #require(renderer.simB)
        let cellsWide = GameOfLifeRendererHarness.cellsWide
        let cellsHigh = GameOfLifeRendererHarness.cellsHigh
        var cells = [UInt8](repeating: 0, count: cellsWide * cellsHigh * 2)
        cells[(20 * cellsWide + 10) * 2] = 255
        cells[(30 * cellsWide + 10) * 2 + 1] = 255
        source.replace(region: MTLRegionMake2D(0, 0, cellsWide, cellsHigh), mipmapLevel: 0,
                       withBytes: &cells, bytesPerRow: cellsWide * 2)
        try harness.fillWarmth(warmth)
        var params = harness.lifeParams()
        params.previousStepSpan = 0.03
        try harness.step(params: params)
        var born = [UInt8](repeating: 0, count: 2)
        var died = [UInt8](repeating: 0, count: 2)
        target.getBytes(&born, bytesPerRow: 2, from: MTLRegionMake2D(10, 20, 1, 1), mipmapLevel: 0)
        target.getBytes(&died, bytesPerRow: 2, from: MTLRegionMake2D(10, 30, 1, 1), mipmapLevel: 0)
        return (Float(born[1]) / 255, Float(died[1]) / 255)
      }
      let cool = try await levels(warmth: 0)
      let warm = try await levels(warmth: 1)
      let kelvin: Float = 6
      let fallFactor = exp(-0.04 * kelvin)
      let riseFactor = fallFactor * exp(-0.022 * kelvin)
      #expect(abs(warm.born - (1 - exp(-1 / riseFactor))) < 0.01)
      #expect(abs(warm.died - exp(-(0.03 / 0.045) / fallFactor)) < 0.01)
      #expect(warm.born > cool.born + 0.05)
      #expect(warm.died < cool.died - 0.05)
    }
  }
}

#endif
