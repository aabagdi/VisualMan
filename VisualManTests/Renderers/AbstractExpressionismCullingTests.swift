//
//  AbstractExpressionismCullingTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

private typealias Harness = AbstractExpressionismRendererHarness
private typealias Renderer = AbstractExpressionismRenderer

extension BaseSuite {
  @MainActor
  @Suite struct AbstractExpressionismCullingTests {
    private func tiles(of box: Renderer.StrokeBox) -> Set<Int> {
      var hit = Set<Int>()
      box.forEachTile(dim: Renderer.tileGridDim) { hit.insert($0) }
      return hit
    }

    @Test func diagonalStrokeSkipsTheCornersOfItsBoundingBox() {
      let dim = Renderer.tileGridDim
      let diagonal = Renderer.StrokeBox(center: .zero, dir: SIMD2<Float>(1, 1) / Float(2).squareRoot(),
                                        halfAlong: 0.4, halfAcross: 0.005)
      let hit = tiles(of: diagonal)
      for step in 3...12 {
        #expect(hit.contains(step * dim + step), "diagonal tile \(step)")
      }
      #expect(!hit.contains(4 * dim + 12) && !hit.contains(12 * dim + 4))
      let aabb = diagonal.aabb
      #expect(aabb.x < 12.5 / 16 && aabb.y > 12.5 / 16 && aabb.z < 4.5 / 16 && aabb.w > 4.5 / 16)
    }

    @Test func horizontalStrokeOnlyTouchesItsOwnRows() {
      let dim = Renderer.tileGridDim
      let box = Renderer.StrokeBox(center: .zero, dir: SIMD2(1, 0), halfAlong: 0.3, halfAcross: 0.01)
      let rows = Set(tiles(of: box).map { $0 / dim })
      #expect(rows == [7, 8])
      let columns = tiles(of: box).map { $0 % dim }
      #expect(columns.min() == 3 && columns.max() == 12)
    }

    @Test func tileMapCapsCrowdedTilesAndIgnoresOffCanvasStrokes() async throws {
      let renderer = try await Harness().renderer
      let crowd = Array(repeating: Harness.stroke(.splatter, length: 0.004), count: 12)
      let map = renderer.buildTileMap(strokes: crowd)
      let cap = Renderer.maxStrokesPerTile
      let centre = 8 * Renderer.tileGridDim + 8
      #expect(map.counts[centre] == UInt32(cap))
      #expect(Array(map.indices[(centre * cap)..<((centre + 1) * cap)]) == (0..<UInt32(cap)).map { $0 })

      let offCanvas = renderer.buildTileMap(strokes: [Harness.stroke(.gestural, at: SIMD2(2, 2))])
      #expect(offCanvas.counts.allSatisfy { $0 == 0 })
      #expect(renderer.buildTileMap(strokes: []).counts.allSatisfy { $0 == 0 })
    }

    @Test func strokesOutsideThePortraitViewAreCulled() async throws {
      let renderer = try await Harness().renderer
      renderer.canvasSize = 1700
      renderer.lastDisplayWidth = 1000
      renderer.lastDisplayHeight = 2000
      let visible = Harness.stroke(.gestural)
      let hidden = Harness.stroke(.splatter, at: SIMD2(-0.45, 0), length: 0.01)

      let (region, kept) = renderer.paintRegion(full: false, strokes: [visible, hidden])
      #expect(kept.count == 1 && kept[0].type == .gestural)
      #expect(region.originX > 0 && region.originX + region.width < 1700)
      #expect(region.originY == 0 && region.height == 1700)
      #expect(region.originX.isMultiple(of: 2) && region.width.isMultiple(of: 2))

      let (whole, all) = renderer.paintRegion(full: true, strokes: [visible, hidden])
      #expect(whole.width == 1700 && whole.height == 1700 && all.count == 2)
    }

    @Test func pigmentBandsSweepTheWholeRegionOnce() async throws {
      let renderer = try await Harness().renderer
      renderer.canvasSize = 512
      renderer.isFirstFrame = false
      renderer.pigmentFullRefreshFrames = 0
      renderer.pigmentBandIndex = 0
      let whole = Renderer.CanvasRegion(originX: 0, originY: 0, width: 512, height: 512)
      var rows = [Int](repeating: 0, count: 512)
      for _ in 0..<Renderer.pigmentBands {
        for region in renderer.pigmentRegions(paintRegion: whole, strokes: []) {
          #expect(region.originX == 0 && region.width == 512)
          for row in region.originY..<(region.originY + region.height) { rows[row] += 1 }
        }
      }
      #expect(rows.allSatisfy { $0 == 1 })

      renderer.isFirstFrame = true
      let first = renderer.pigmentRegions(paintRegion: whole, strokes: [])
      #expect(first.count == 1 && first[0].width == 512 && first[0].height == 512)
    }

    @Test func freshStrokesRefreshTheirPigmentTiles() async throws {
      let renderer = try await Harness().renderer
      renderer.canvasSize = 512
      renderer.isFirstFrame = false
      renderer.pigmentFullRefreshFrames = 0
      renderer.pigmentBandIndex = 0
      let whole = Renderer.CanvasRegion(originX: 0, originY: 0, width: 512, height: 512)
      let regions = renderer.pigmentRegions(paintRegion: whole, strokes: [Harness.stroke(.gestural)])
      func covered(_ pixelX: Int, _ pixelY: Int) -> Bool {
        regions.contains { region in
          pixelX >= region.originX && pixelX < region.originX + region.width
            && pixelY >= region.originY && pixelY < region.originY + region.height
        }
      }
      #expect(covered(256, 256))
      #expect(!covered(500, 500))
    }

    @Test func smearRegionFollowsRecentSmearsAndExpires() async throws {
      let renderer = try await Harness().renderer
      renderer.canvasSize = 1000
      renderer.smearDirtyHistory = []
      let whole = Renderer.CanvasRegion(originX: 0, originY: 0, width: 1000, height: 1000)
      #expect(renderer.smearPassRegion(within: whole) == nil)

      let stroke = Harness.stroke(.gestural)
      renderer.recordSmearBounds([stroke])
      let region = try #require(renderer.smearPassRegion(within: whole))
      let box = renderer.strokeAabb(stroke)
      #expect(Float(region.originX) <= box.x * 1000 && Float(region.originX + region.width) >= box.y * 1000)
      #expect(Float(region.originY) <= box.z * 1000 && Float(region.originY + region.height) >= box.w * 1000)
      #expect(region.originX.isMultiple(of: 2) && region.width.isMultiple(of: 2))

      for _ in 0..<(Renderer.smearDirtyFrames - 1) { renderer.recordSmearBounds([]) }
      #expect(renderer.smearPassRegion(within: whole) != nil)
      renderer.recordSmearBounds([])
      #expect(renderer.smearPassRegion(within: whole) == nil)
    }

    @Test func quietFramesSkipPaintButNeverTwiceInARow() async throws {
      let renderer = try await Harness().renderer
      let quiet = Renderer.SplitStrokes(deposit: [], smear: [])
      renderer.isFirstFrame = false
      renderer.pendingResample = false
      renderer.animatingStrokes = []
      renderer.framesSinceSmear = 20
      renderer.lastFrameSkippedPaint = false
      renderer.skippedPaintDt = 0
      renderer.frameDt = 1.0 / 120.0
      #expect(renderer.shouldSkipPaint(split: quiet, fullCanvas: false, isClearing: false))

      renderer.lastFrameSkippedPaint = true
      #expect(!renderer.shouldSkipPaint(split: quiet, fullCanvas: false, isClearing: false))
      renderer.lastFrameSkippedPaint = false

      renderer.frameDt = 1.0 / 30.0
      renderer.skippedPaintDt = 1.0 / 30.0
      #expect(!renderer.shouldSkipPaint(split: quiet, fullCanvas: false, isClearing: false))
      renderer.frameDt = 1.0 / 120.0
      renderer.skippedPaintDt = 0

      let busy = Renderer.SplitStrokes(deposit: [Harness.stroke(.wash)], smear: [])
      #expect(!renderer.shouldSkipPaint(split: busy, fullCanvas: false, isClearing: false))
      #expect(!renderer.shouldSkipPaint(split: quiet, fullCanvas: true, isClearing: false))
      #expect(!renderer.shouldSkipPaint(split: quiet, fullCanvas: false, isClearing: true))
      renderer.framesSinceSmear = 5
      #expect(!renderer.shouldSkipPaint(split: quiet, fullCanvas: false, isClearing: false))
    }
  }
}

#endif
