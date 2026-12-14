//
//  AbstractExpressionismRenderer+Pigment.swift
//  VisualMan
//
//  Created on 11/2/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd

extension AbstractExpressionismRenderer {
  static let pigmentHotFrames: UInt8 = 24
  static let pigmentWarmFrames: UInt8 = 200
  static let pigmentWarmInterval = 4
  static let pigmentBands = 16
  static let pigmentDirtyPad: Float = 0.05
  static let pigmentTileDim = 32

  func pigmentRegions(paintRegion region: CanvasRegion,
                      strokes: [AbExStroke]) -> [CanvasRegion] {
    if isFirstFrame || pigmentFullRefreshFrames > 0 {
      pigmentFullRefreshFrames = max(0, pigmentFullRefreshFrames - 1)
      pigmentDirtyTiles = []
      return [CanvasRegion(originX: 0, originY: 0, width: canvasSize, height: canvasSize)]
    }

    var regions: [CanvasRegion] = []
    let bands = Self.pigmentBands
    let bandH = (region.height + bands - 1) / bands
    let bandIndex = pigmentBandIndex % bands
    pigmentBandIndex &+= 1
    let bandY0 = region.originY + bandIndex * bandH
    let bandY1 = min(bandY0 + bandH, region.originY + region.height)
    if bandY1 > bandY0 {
      regions.append(CanvasRegion(originX: region.originX, originY: bandY0, width: region.width,
                                  height: bandY1 - bandY0))
    }

    markPigmentDirty(strokes)
    for tileRect in dirtyTileRects() {
      let overlapMinX = max(region.originX, tileRect.originX)
      let overlapMaxX = min(region.originX + region.width, tileRect.originX + tileRect.width)
      let overlapMinY = max(region.originY, tileRect.originY)
      let overlapMaxY = min(region.originY + region.height, tileRect.originY + tileRect.height)
      guard overlapMaxX > overlapMinX else { continue }
      let upperEnd = min(overlapMaxY, bandY0)
      if upperEnd > overlapMinY {
        regions.append(CanvasRegion(originX: overlapMinX, originY: overlapMinY,
                                    width: overlapMaxX - overlapMinX, height: upperEnd - overlapMinY))
      }
      let lowerStart = max(overlapMinY, bandY1)
      if overlapMaxY > lowerStart {
        regions.append(CanvasRegion(originX: overlapMinX, originY: lowerStart,
                                    width: overlapMaxX - overlapMinX, height: overlapMaxY - lowerStart))
      }
    }
    return regions
  }

  private func markPigmentDirty(_ strokes: [AbExStroke]) {
    let dim = Self.pigmentTileDim
    if pigmentDirtyTiles.count != dim * dim {
      pigmentDirtyTiles = [UInt8](repeating: 0, count: dim * dim)
    }
    for tileIndex in pigmentDirtyTiles.indices where pigmentDirtyTiles[tileIndex] > 0 {
      pigmentDirtyTiles[tileIndex] -= 1
    }
    for stroke in strokes {
      strokeBox(stroke).padded(by: Self.pigmentDirtyPad).forEachTile(dim: dim) { tile in
        pigmentDirtyTiles[tile] = Self.pigmentHotFrames + Self.pigmentWarmFrames
      }
    }
  }

  private func tileNeedsRefresh(x tileX: Int, y tileY: Int) -> Bool {
    let age = pigmentDirtyTiles[tileY * Self.pigmentTileDim + tileX]
    if age > Self.pigmentWarmFrames { return true }
    return age > 0 && (pigmentBandIndex + tileY) % Self.pigmentWarmInterval == 0
  }

  private struct TileRun {
    var startTileX: Int
    var endTileX: Int
    var startTileY: Int
  }

  private func dirtyTileRuns(row tileY: Int) -> [TileRun] {
    let dim = Self.pigmentTileDim
    var runs: [TileRun] = []
    var tileX = 0
    while tileX < dim {
      guard tileNeedsRefresh(x: tileX, y: tileY) else { tileX += 1; continue }
      let start = tileX
      while tileX < dim, tileNeedsRefresh(x: tileX, y: tileY) { tileX += 1 }
      runs.append(TileRun(startTileX: start, endTileX: tileX, startTileY: tileY))
    }
    return runs
  }

  private func dirtyTileRects() -> [CanvasRegion] {
    let dim = Self.pigmentTileDim
    let size = canvasSize
    var done: [CanvasRegion] = []
    var open: [TileRun] = []
    for tileY in 0...dim {
      let runs = tileY < dim ? dirtyTileRuns(row: tileY) : []
      var next: [TileRun] = []
      for openRun in open {
        if runs.contains(where: { $0.startTileX == openRun.startTileX && $0.endTileX == openRun.endTileX }) {
          next.append(openRun)
        } else {
          let px0 = openRun.startTileX * size / dim, px1 = openRun.endTileX * size / dim
          let py0 = openRun.startTileY * size / dim, py1 = tileY * size / dim
          done.append(CanvasRegion(originX: px0, originY: py0, width: px1 - px0, height: py1 - py0))
        }
      }
      for run in runs where !open.contains(where: { $0.startTileX == run.startTileX && $0.endTileX == run.endTileX }) {
        next.append(run)
      }
      open = next
    }
    return done
  }

  func renderPigment(encoder: GPUComputeEncoder,
                     wet: MTLTexture, dry: MTLTexture,
                     heightWet: MTLTexture, substrate: MTLTexture,
                     params: AbExParams, regions: [CanvasRegion]) {
    guard let pig = pigmentTexture, let mat = materialTexture, let shadow = shadowTexture,
          let lut = mixboxLUT, let cracks = crackTexture,
          let grain = grainNoiseTexture, let field = fieldNoiseTexture, !regions.isEmpty else { return }
    encoder.setComputePipelineState(pigmentPipeline)
    argumentTable.setTexture(wet, index: 0)
    argumentTable.setTexture(dry, index: 1)
    argumentTable.setTexture(pig, index: 2)
    argumentTable.setTexture(lut, index: 3)
    argumentTable.setTexture(heightWet, index: 4)
    argumentTable.setTexture(substrate, index: 5)
    argumentTable.setTexture(cracks, index: 6)
    argumentTable.setTexture(mat, index: 7)
    argumentTable.setTexture(shadow, index: 8)
    argumentTable.setTexture(grain, index: 9)
    argumentTable.setTexture(field, index: 10)
    argumentTable.setAddress(writeUniform(params), index: 0)
    for pigmentRegion in regions where pigmentRegion.width > 0 && pigmentRegion.height > 0 {
      argumentTable.setAddress(writeUniform(pigmentRegion.origin), index: 1)
      dispatch(encoder: encoder, pipeline: pigmentPipeline,
               width: pigmentRegion.width, height: pigmentRegion.height)
    }
  }
}

#endif
