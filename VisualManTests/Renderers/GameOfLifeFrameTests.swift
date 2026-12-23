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

    private func touch(_ marker: TouchMarker, x touchX: Double = 0.5, y touchY: Double = 0.3,
                       radius: Double = 0.05) -> VisualizerTouch {
      VisualizerTouch(id: ObjectIdentifier(marker), position: CGPoint(x: touchX, y: touchY),
                      radius: radius, pressure: 1)
    }

    @Test func stepTurnsABlinker() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      try harness.fillSim { column, row in row == 10 && (5...7).contains(column) }
      let source = try #require(renderer.simA)
      let target = try #require(renderer.simB)
      let params = harness.lifeParams()
      try harness.frame { renderer.encodeStep(encoder: $0, simA: source, simB: target, params: params) }
      try harness.finish()
      #expect(harness.liveCells(of: target) == [SIMD2(6, 9), SIMD2(6, 10), SIMD2(6, 11)])
    }

    @Test func lineLoadCountsSwitchesAlongColumnsAndRows() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, row in row == 20 }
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
      try harness.fillGap { texelX, texelY in texelX / scale == 11 && texelY / scale == 24 ? 0.2 : 0 }
      let before = try harness.gaps()
      let press = try #require(renderer.pressTexture)
      let params = harness.rippleParams(pressed: false)
      try harness.frame {
        renderer.encodeBend(encoder: $0, press: press, address: renderer.writeUniform(params),
                            kernel: renderer.writeUniformArray(renderer.bendKernel.weights),
                            grid: MTLSize(width: harness.gridWidth, height: harness.gridHeight, depth: 1))
      }
      try harness.finish()
      let after = try harness.gaps()
      #expect(harness.value(after, cellX: 11.5, cellY: 24.5) < harness.value(before, cellX: 11.5, cellY: 24.5) - 0.05)
      #expect(harness.value(after, cellX: 12.5, cellY: 24.5) > 0.005)
      let volumeBefore: Float = before.reduce(0, +)
      let volumeAfter: Float = after.reduce(0, +)
      #expect(abs(volumeAfter - volumeBefore) < volumeBefore * 1e-3)
    }

    @Test func frameRendersAtTheDrawableSize() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let texture = try harness.encodeFrame(drawableWidth: Self.drawableWidth,
                                            drawableHeight: Self.drawableHeight)
      try harness.finish()
      #expect(texture.width == Self.drawableWidth && texture.height == Self.drawableHeight)
      #expect(renderer.sharedEvent.signaledValue == renderer.frameNumber)
    }

    @Test func touchedFramesDentTheGapUnderTheFinger() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      let marker = TouchMarker()
      renderer.setTouches([touch(marker)])
      let start = harness.clock.time
      for _ in 0..<90 {
        _ = try harness.encodeFrame(drawableWidth: Self.drawableWidth, drawableHeight: Self.drawableHeight)
      }
      #expect(abs(harness.clock.time - start - 1.5) < 1e-9)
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
      #expect(renderer.updateAudioAndParams(bass: 0, mid: 0, high: 0).params.tilt == SIMD2(0.2, -0.1))
    }

    @Test func missingViewTableFallsBackToTheHeadOnSliceAndIsReported() throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      let gaps = GameOfLifeRenderer.viewTableGaps
      for data in [nil, Data(count: 12)] {
        let tables = try #require(GameOfLifeRenderer.makeViewTables(device: device, data: data))
        #expect(!tables.isLoaded)
        for (table, expected) in [(tables.offTable, GameOfLifeRenderer.headOnOffTable),
                                  (tables.onTable, GameOfLifeRenderer.headOnOnTable)] {
          #expect(table.width == gaps && table.height == 1 && table.depth == 1)
          var bytes = [UInt8](repeating: 0, count: gaps * 4)
          table.getBytes(&bytes, bytesPerRow: gaps * 4, bytesPerImage: gaps * 4,
                         from: MTLRegionMake3D(0, 0, 0, gaps, 1, 1), mipmapLevel: 0, slice: 0)
          #expect(bytes == expected)
        }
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

    @Test func narrowWindowsGrowTheLongAxisSoTheBoardStillFits() throws {
      let phone = try #require(GameOfLifeRenderer.gridCells(drawableWidth: 1206, drawableHeight: 2622))
      #expect(phone.short == 22 && phone.long == GameOfLifeRenderer.longAxisCells)

      for (width, height) in [(400, 2400), (2400, 400), (320, 1366), (300, 3000)] {
        let cells = try #require(GameOfLifeRenderer.gridCells(drawableWidth: width, drawableHeight: height))
        #expect(cells.short == GameOfLifeRenderer.minShortAxisCells)
        #expect(cells.long > GameOfLifeRenderer.longAxisCells)
        let layout = try #require(GameOfLifeRenderer.cellLayout(drawableWidth: width, drawableHeight: height,
                                                                simWidth: cells.short, simHeight: cells.long))
        #expect(layout.origin.x > -0.01 && layout.origin.y > -0.01, "\(width)x\(height) overflows")
        #expect(max(layout.size.x, layout.size.y) / min(layout.size.x, layout.size.y)
                <= GameOfLifeRenderer.cellMaxStretch + 1e-4)
      }
    }

    @Test func narrowWindowRebuildsTheBoardWithMoreRows() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.ensureSimTextures(drawableWidth: 400, drawableHeight: 2400)
      #expect(renderer.simWidth == 12 && renderer.simHeight == 72)
      #expect(renderer.gapA?.height == 72 * GameOfLifeRenderer.rippleTexelsPerCell)
      #expect(renderer.lineLoadTexture?.width == 72)
    }

    @Test func stripsPastTheLongestBoardCropInsteadOfStretchingPastTheLimit() throws {
      #expect(GameOfLifeRenderer.gridCells(drawableWidth: 0, drawableHeight: 0) == nil)
      let empty = try #require(GameOfLifeRenderer.gridCells(drawableWidth: 0, drawableHeight: 100))
      #expect(empty.long == GameOfLifeRenderer.maxLongAxisCells)

      let cells = try #require(GameOfLifeRenderer.gridCells(drawableWidth: 100, drawableHeight: 10_000))
      #expect(cells.short == 12 && cells.long == GameOfLifeRenderer.maxLongAxisCells)
      let layout = try #require(GameOfLifeRenderer.cellLayout(drawableWidth: 100, drawableHeight: 10_000,
                                                              simWidth: cells.short, simHeight: cells.long))
      let fit = Float(10_000) / Float(cells.long)
      #expect(abs(layout.size.y - fit) < 1e-3)
      #expect(abs(layout.size.x - fit / GameOfLifeRenderer.cellMaxStretch) < 1e-3)
      #expect(layout.origin.x < -100 && abs(layout.origin.y) < 1e-2)
    }

    @Test func bendKernelIsRebuiltInTheBackgroundAndOneAtATime() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.refreshBendKernel(for: 1)
      #expect(renderer.bendKernelTask == nil)

      renderer.refreshBendKernel(for: 0.6)
      let rebuild = try #require(renderer.bendKernelTask)
      #expect(renderer.bendKernel.lengthScale == 1)
      renderer.refreshBendKernel(for: 0.7)
      renderer.refreshBendKernel(for: 0.8)
      await rebuild.value
      #expect(renderer.bendKernel.lengthScale == 0.6)
      #expect(renderer.bendKernel.weights == PlateBendKernel.weights(lengthScale: 0.6))

      let queued = try #require(renderer.bendKernelTask)
      #expect(renderer.queuedBendLengthScale == nil)
      await queued.value
      #expect(renderer.bendKernelTask == nil)
      #expect(renderer.bendKernel.lengthScale == 0.8)
      #expect(renderer.bendKernel.weights == PlateBendKernel.weights(lengthScale: 0.8))
    }

    @Test func askingForTheScaleBeingBuiltClearsTheQueueAndACancelledRebuildIsDropped() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.refreshBendKernel(for: 0.6)
      let rebuild = try #require(renderer.bendKernelTask)
      renderer.refreshBendKernel(for: 0.8)
      #expect(renderer.queuedBendLengthScale == 0.8)
      renderer.refreshBendKernel(for: 0.6)
      #expect(renderer.queuedBendLengthScale == nil)

      rebuild.cancel()
      await rebuild.value
      #expect(renderer.bendKernel.lengthScale == 1)
      #expect(renderer.bendKernel.weights == PlateBendKernel.reference)
    }

    @Test func renderedPictureShowsExactlyTheBoardAndIsRepeatable() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let isLive: (Int, Int) -> Bool = { column, row in
        (column * 7 + row * 3) % 5 == 0 || (column == 3 && row > 30)
      }
      try harness.fillSim(isLive)
      _ = try harness.runLineLoad()
      let board = try harness.render()
      #expect(try harness.render().pixels == board.pixels)

      func luma(_ column: Int, _ row: Int) -> Float {
        let colour = board.colour(cellX: column, cellY: row)
        return 0.2126 * colour.x + 0.7152 * colour.y + 0.0722 * colour.z
      }
      var compared = 0
      for row in 0..<GameOfLifeRendererHarness.cellsHigh {
        for column in 0..<(GameOfLifeRendererHarness.cellsWide - 1)
        where isLive(column, row) != isLive(column + 1, row) {
          let live = isLive(column, row) ? luma(column, row) : luma(column + 1, row)
          let dead = isLive(column, row) ? luma(column + 1, row) : luma(column, row)
          #expect(live < dead * 0.7,
                  "cells (\(column), \(row)) and (\(column + 1), \(row)): live \(live), dead \(dead)")
          compared += 1
        }
      }
      #expect(compared > 300)
    }

    @Test func idleRippleRestartsTheBendCadenceAndTheLobeAxis() async throws {
      let renderer = try await GameOfLifeRendererHarness().renderer
      renderer.lastDrawableWidth = Self.drawableWidth
      renderer.lastDrawableHeight = Self.drawableHeight
      renderer.bendStepCount = 3
      renderer.lobeAxis = SIMD2(-1, 0)
      renderer.rippleActiveUntil = 0
      #expect(renderer.updateRipple().steps == 0)
      #expect(renderer.bendStepCount == 0)
      #expect(renderer.lobeAxis == GameOfLifeRenderer.lobeAxisAtRest)
    }
  }
}

#endif
