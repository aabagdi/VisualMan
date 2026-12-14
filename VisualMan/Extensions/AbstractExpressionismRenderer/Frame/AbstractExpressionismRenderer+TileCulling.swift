//
//  AbstractExpressionismRenderer+TileCulling.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/29/26.
//

#if !targetEnvironment(simulator)
import Foundation
import simd

extension AbstractExpressionismRenderer {
  static let tileGridDim: Int = 16
  static let tileGridCount: Int = tileGridDim * tileGridDim
  static let maxStrokesPerTile: Int = 8

  struct TileMap {
    var counts: [UInt32]
    var indices: [UInt32]

    static var empty: TileMap {
      TileMap(
        counts: [UInt32](repeating: 0, count: tileGridCount),
        indices: [UInt32](repeating: 0,
                          count: tileGridCount * maxStrokesPerTile))
    }
  }

  struct StrokeBox {
    var center: SIMD2<Float>
    var dir: SIMD2<Float>
    var halfAlong: Float
    var halfAcross: Float

    var aabb: SIMD4<Float> {
      let cosineMagnitude = abs(dir.x)
      let sineMagnitude = abs(dir.y)
      let halfX = halfAlong * cosineMagnitude + halfAcross * sineMagnitude
      let halfY = halfAlong * sineMagnitude + halfAcross * cosineMagnitude
      return SIMD4((center.x - halfX) + 0.5, (center.x + halfX) + 0.5,
                   (center.y - halfY) + 0.5, (center.y + halfY) + 0.5)
    }

    func padded(by pad: Float) -> StrokeBox {
      StrokeBox(center: center, dir: dir, halfAlong: halfAlong + pad, halfAcross: halfAcross + pad)
    }

    func touchesTile(x tileX: Int, y tileY: Int, dim: Int) -> Bool {
      let half = 0.5 / Float(dim)
      let slack = half + 1e-4
      let tileCenter = SIMD2<Float>((Float(tileX) + 0.5) / Float(dim), (Float(tileY) + 0.5) / Float(dim))
      let offset = tileCenter - 0.5 - center
      let reach = slack * (abs(dir.x) + abs(dir.y))
      return abs(offset.x * dir.x + offset.y * dir.y) <= halfAlong + reach
          && abs(offset.y * dir.x - offset.x * dir.y) <= halfAcross + reach
    }

    func forEachTile(dim: Int, _ body: (Int) -> Void) {
      let boundingBox = aabb
      if boundingBox.y < 0 || boundingBox.x > 1 || boundingBox.w < 0 || boundingBox.z > 1 { return }
      let dimF = Float(dim)
      let dimMax = dim - 1
      let minTileX = max(0, min(dimMax, Int(floor(boundingBox.x * dimF))))
      let maxTileX = max(0, min(dimMax, Int(floor(boundingBox.y * dimF))))
      let minTileY = max(0, min(dimMax, Int(floor(boundingBox.z * dimF))))
      let maxTileY = max(0, min(dimMax, Int(floor(boundingBox.w * dimF))))
      for tileY in minTileY...maxTileY {
        for tileX in minTileX...maxTileX where touchesTile(x: tileX, y: tileY, dim: dim) {
          body(tileY * dim + tileX)
        }
      }
    }
  }

  func strokeBox(_ stroke: AbExStroke) -> StrokeBox {
    let center = SIMD2<Float>(stroke.posAngle.x, stroke.posAngle.y)
    let angle = stroke.posAngle.z
    let dir = SIMD2<Float>(cos(angle), sin(angle))

    var alongOffset: Float = 0
    var halfAlong: Float
    var halfAcross: Float

    switch stroke.type {
    case .wash:
      halfAlong = max(stroke.posAngle.w, 0.01) * 1.8
      halfAcross = max(stroke.sizeOpacity.x, 0.01) * 1.8
    case .splatter:
      let radius = max(stroke.posAngle.w, 0.002) * 1.6
      let isElongated = (Int(floor(stroke.color.w)) & 3) == 1
      halfAlong = isElongated ? radius / 0.22 : radius
      halfAcross = radius
    case .pollockTrail:
      let trailLen = max(stroke.posAngle.w, 0.02)
      let topWidth = max(stroke.sizeOpacity.x, 0.003)
      alongOffset = trailLen * 0.5
      halfAlong = trailLen * 0.54 + topWidth * 11.0
      halfAcross = trailLen * 0.13 + topWidth * 14.0
    case .scumble:
      halfAlong = max(stroke.posAngle.w, 0.01) * 1.05
      halfAcross = max(stroke.sizeOpacity.x, 0.01) * 1.05
    case .line:
      let halfLen = max(stroke.posAngle.w, 0.01)
      let halfWd = max(stroke.sizeOpacity.x, 0.001)
      halfAlong = halfLen * 1.05
      halfAcross = halfWd * 3.7 + abs(stroke.animation.w) * halfLen * 0.35
    case .gestural, .knife:
      let halfLen = max(stroke.posAngle.w, 0.01)
      let halfWd = max(stroke.sizeOpacity.x, 0.002)
      let wCurve = stroke.animation.w
      let amp: Float = abs(wCurve) >= 1.0
        ? sign(wCurve) * (abs(wCurve) - 1.0)
        : wCurve
      halfAlong = halfLen * 1.30
      halfAcross = halfWd * 1.5 + abs(amp) * halfLen * 0.5
    }

    return StrokeBox(center: center + dir * alongOffset, dir: dir,
                     halfAlong: halfAlong, halfAcross: halfAcross)
  }

  func strokeAabb(_ stroke: AbExStroke) -> SIMD4<Float> {
    strokeBox(stroke).aabb
  }

  func buildTileMap(strokes: [AbExStroke]) -> TileMap {
    var map = TileMap.empty
    if strokes.isEmpty { return map }

    let cap = Self.maxStrokesPerTile

    for (idx, stroke) in strokes.enumerated() {
      if idx >= 65535 { break }
      let strokeIdx = UInt32(idx)
      strokeBox(stroke).forEachTile(dim: Self.tileGridDim) { tileIdx in
        let count = Int(map.counts[tileIdx])
        if count < cap {
          map.indices[tileIdx * cap + count] = strokeIdx
          map.counts[tileIdx] = UInt32(count + 1)
        }
      }
    }

    return map
  }

  struct CanvasRegion {
    var originX: Int
    var originY: Int
    var width: Int
    var height: Int

    var origin: SIMD2<UInt32> { SIMD2(UInt32(originX), UInt32(originY)) }
    var halved: CanvasRegion {
      CanvasRegion(originX: originX / 2, originY: originY / 2, width: width / 2, height: height / 2)
    }
  }

  func paintRegion(full: Bool,
                   strokes: [AbExStroke]) -> (CanvasRegion, [AbExStroke]) {
    let size = canvasSize
    let whole = CanvasRegion(originX: 0, originY: 0, width: size, height: size)
    guard Self.cullHiddenCanvas, !full,
          lastDisplayWidth > 0, lastDisplayHeight > 0 else { return (whole, strokes) }

    let displayWidth = Float(lastDisplayWidth), displayHeight = Float(lastDisplayHeight)
    let coverScale = displayWidth >= displayHeight
      ? SIMD2<Float>(1, displayHeight / displayWidth)
      : SIMD2<Float>(displayWidth / displayHeight, 1)
    let margin: Float = 0.012 + 0.02
    let halfExtent = 0.5 * coverScale / Self.cameraMinZoom + Self.cameraMaxPan + margin

    let visible = SIMD4<Float>(0.5 - halfExtent.x, 0.5 + halfExtent.x,
                               0.5 - halfExtent.y, 0.5 + halfExtent.y)
    var paintRect = visible
    var kept: [AbExStroke] = []
    kept.reserveCapacity(strokes.count)
    for stroke in strokes {
      let strokeBounds = strokeAabb(stroke)
      let touchesVisible = strokeBounds.x < visible.y && strokeBounds.y > visible.x
                        && strokeBounds.z < visible.w && strokeBounds.w > visible.z
      guard touchesVisible else { continue }
      kept.append(stroke)
      paintRect = SIMD4(min(paintRect.x, strokeBounds.x - margin), max(paintRect.y, strokeBounds.y + margin),
                        min(paintRect.z, strokeBounds.z - margin), max(paintRect.w, strokeBounds.w + margin))
    }

    func span(_ lowerUV: Float, _ upperUV: Float) -> (Int, Int) {
      var startPixel = Int((max(0, lowerUV) * Float(size)).rounded(.down))
      var endPixel = Int((min(1, upperUV) * Float(size)).rounded(.up))
      startPixel = max(0, startPixel - (startPixel & 1))
      endPixel = min(size, endPixel + (endPixel & 1))
      return (startPixel, max(startPixel, endPixel))
    }
    let (minX, maxX) = span(paintRect.x, paintRect.y)
    let (minY, maxY) = span(paintRect.z, paintRect.w)
    return (CanvasRegion(originX: minX, originY: minY, width: maxX - minX, height: maxY - minY), kept)
  }
}

#endif
