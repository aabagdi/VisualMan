//
//  GameOfLifeFrameTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

private final class TouchMarker {}

extension BaseSuite {
  @MainActor
  @Suite struct GameOfLifeFrameTests {
    private static let drawableWidth = GameOfLifeRendererHarness.cellsWide * GameOfLifeRendererHarness.cellPixels
    private static let drawableHeight = GameOfLifeRendererHarness.cellsHigh * GameOfLifeRendererHarness.cellPixels

    private func touch(_ marker: TouchMarker, x: Double = 0.5, y: Double = 0.3,
                       radius: Double = 0.05) -> VisualizerTouch {
      VisualizerTouch(id: ObjectIdentifier(marker), position: CGPoint(x: x, y: y), radius: radius, pressure: 1)
    }

    @Test func stepTurnsABlinker() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      try harness.fillSim { x, y in y == 10 && (5...7).contains(x) }
      let source = try #require(renderer.simA)
      let target = try #require(renderer.simB)
      let params = harness.lifeParams()
      try harness.frame { renderer.encodeStep(encoder: $0, simA: source, simB: target, params: params) }
      try harness.finish()
      #expect(harness.liveCells(of: target) == [SIMD2(6, 9), SIMD2(6, 10), SIMD2(6, 11)])
    }

    @Test func lineLoadCountsSwitchesAlongColumnsAndRows() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, y in y == 20 }
      let load = try harness.runLineLoad()
      let high = Float(GameOfLifeRendererHarness.cellsHigh)
      for column in 0..<GameOfLifeRendererHarness.cellsWide {
        #expect(abs(load[0][column] - 2 / high) < 1e-5)
      }
      for row in 0..<GameOfLifeRendererHarness.cellsHigh {
        #expect(abs(load[1][row] - (row == 20 || row == 21 ? 1 : 0)) < 1e-5)
      }
      #expect(abs(load[2][0] - 2 / high) < 1e-5)
      #expect(abs(load[2][1] - 2 / high) < 1e-5)
    }

    @Test func evenBoardHasNoCrosstalkGradient() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let load = try harness.runLineLoad()
      #expect(abs(load[0][0] - 1) < 1e-5 && abs(load[2][0] - 1) < 1e-5)
      let board = try harness.render()
      let near = board.colour(cellX: 1, cellY: 0)
      let far = board.colour(cellX: GameOfLifeRendererHarness.cellsWide - 2,
                             cellY: GameOfLifeRendererHarness.cellsHigh - 1)
      #expect(abs(near.y - far.y) < 0.01, "near \(near), far \(far)")
    }

    @Test func bendSpreadsABumpAndKeepsItsVolume() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let scale = GameOfLifeRenderer.rippleTexelsPerCell
      try harness.fillGap { x, y in x / scale == 11 && y / scale == 24 ? 0.2 : 0 }
      let before = try harness.gaps()
      let press = try #require(renderer.pressTexture)
      let params = harness.rippleParams(pressed: false)
      try harness.frame {
        renderer.encodeBend(encoder: $0, press: press, address: renderer.writeUniform(params),
                            grid: MTLSize(width: harness.gridWidth, height: harness.gridHeight, depth: 1))
      }
      try harness.finish()
      let after = try harness.gaps()
      #expect(harness.value(after, cellX: 11.5, cellY: 24.5) < harness.value(before, cellX: 11.5, cellY: 24.5) - 0.05)
      #expect(harness.value(after, cellX: 12.5, cellY: 24.5) > 0.005)
      #expect(abs(after.reduce(0, +) - before.reduce(0, +)) < before.reduce(0, +) * 1e-3)
    }

    @Test func frameRendersAtTheDrawableSize() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let texture = try #require(renderer.encodeFrame(bass: 0, mid: 0, high: 0,
                                                      drawableWidth: Self.drawableWidth,
                                                      drawableHeight: Self.drawableHeight))
      renderer.commitCompute()
      try harness.finish()
      #expect(texture.width == Self.drawableWidth && texture.height == Self.drawableHeight)
      #expect(renderer.sharedEvent.signaledValue == renderer.frameNumber)
    }

    @Test func touchedFramesDentTheGapUnderTheFinger() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let marker = TouchMarker()
      renderer.setTouches([touch(marker)])
      for _ in 0..<90 {
        guard renderer.encodeFrame(bass: 0, mid: 0, high: 0, drawableWidth: Self.drawableWidth,
                                   drawableHeight: Self.drawableHeight) != nil else { continue }
        renderer.commitCompute()
      }
      try harness.finish()
      let gap = try harness.gaps()
      #expect(harness.value(gap, cellX: 11, cellY: 14.4) < -0.01)
      #expect(abs(harness.value(gap, cellX: 11, cellY: 40)) < 0.005)
    }

    @Test func touchesAreTrackedUpdatedReleasedAndCapped() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      let markers = (0..<10).map { _ in TouchMarker() }

      renderer.setTouches([touch(markers[0], radius: 0.05)])
      renderer.setTouches([touch(markers[0], x: 0.6, radius: 0.08)])
      #expect(renderer.rippleTouches.count == 1)
      #expect(renderer.rippleTouches[0].position.x == 0.6)
      #expect(renderer.rippleTouches[0].radius == 0.08)
      #expect(renderer.rippleTouches[0].lightestRadius == 0.05)

      renderer.setTouches([])
      #expect(renderer.rippleTouches.count == 1)
      #expect(!renderer.rippleTouches[0].isDown)

      renderer.setTouches([touch(markers[0])])
      #expect(renderer.rippleTouches.count == 2)
      #expect(renderer.rippleTouches[1].isDown)

      renderer.setTouches(markers.map { touch($0) })
      #expect(renderer.rippleTouches.count == GameOfLifeRenderer.rippleMaxTouches)
    }

    @Test func tiltReachesTheRenderParams() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.setTilt(SIMD2(0.2, -0.1))
      #expect(renderer.updateAudioAndParams(bass: 0, mid: 0).params.tilt == SIMD2(0.2, -0.1))
    }

    @Test func missingViewTableFallsBackToOneTexelAndIsReported() throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      for data in [nil, Data(count: 12)] {
        let tables = try #require(GameOfLifeRenderer.makeViewTables(device: device, data: data))
        #expect(!tables.isLoaded)
        #expect(tables.off.width == 1 && tables.on.depth == 1)
      }
    }

    @Test func cellsStretchSlightlyToFillTheDrawable() throws {
      let phone = try #require(GameOfLifeRenderer.cellLayout(drawableWidth: 1206, drawableHeight: 2622,
                                                             simWidth: 22, simHeight: 48))
      #expect(abs(phone.size.x - 1206.0 / 22) < 1e-3 && abs(phone.size.y - 2622.0 / 48) < 1e-3)
      #expect(abs(phone.origin.x) < 1e-2 && abs(phone.origin.y) < 1e-2)

      let pad = try #require(GameOfLifeRenderer.cellLayout(drawableWidth: 2388, drawableHeight: 1668,
                                                           simWidth: 34, simHeight: 48))
      #expect(pad.isLandscape)
      #expect(abs(pad.size.x - 2388.0 / 48) < 1e-3 && abs(pad.size.y - 1668.0 / 34) < 1e-3)
      #expect(abs(pad.origin.x) < 1e-2 && abs(pad.origin.y) < 1e-2)
    }

    @Test func narrowWindowsCropInsteadOfStretchingPastTheLimit() throws {
      let layout = try #require(GameOfLifeRenderer.cellLayout(drawableWidth: 400, drawableHeight: 2400,
                                                              simWidth: 12, simHeight: 48))
      #expect(abs(layout.size.y - 50) < 1e-3)
      #expect(abs(layout.size.x - 50 / GameOfLifeRenderer.cellMaxStretch) < 1e-3)
      #expect(layout.origin.x < -80 && abs(layout.origin.y) < 1e-2)
    }

    @Test func idleRippleRestartsTheBendCadence() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.lastDrawableWidth = Self.drawableWidth
      renderer.lastDrawableHeight = Self.drawableHeight
      renderer.bendStepCount = 3
      renderer.rippleActiveUntil = 0
      #expect(renderer.updateRipple().steps == 0)
      #expect(renderer.bendStepCount == 0)
    }
  }
}

#endif
