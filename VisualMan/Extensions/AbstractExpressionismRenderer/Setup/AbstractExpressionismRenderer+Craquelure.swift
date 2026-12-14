//
//  AbstractExpressionismRenderer+Craquelure.swift
//  VisualMan
//
//  Created on 11/2/26.
//

#if !targetEnvironment(simulator)
import Metal
import os
import simd

extension AbstractExpressionismRenderer {
  nonisolated static let crackTileSize = 512
  nonisolated static let crackPrimaryCells = 17
  nonisolated static let crackSecondaryCells = 40

  nonisolated static func makeCrackPixels() -> [UInt8] {
    let size = crackTileSize
    var pixels = [UInt8](repeating: 0, count: size * size * 2)
    let primary = periodicWorleyEdges(size: size, cells: crackPrimaryCells, seed: 17)
    let secondary = periodicWorleyEdges(size: size, cells: crackSecondaryCells, seed: 41)
    for pixelIndex in 0..<(size * size) {
      pixels[pixelIndex * 2]     = UInt8(min(255, Int(primary[pixelIndex] * 2 * 255)))
      pixels[pixelIndex * 2 + 1] = UInt8(min(255, Int(secondary[pixelIndex] * 2 * 255)))
    }
    return pixels
  }

  static func makeCrackTexture(device: MTLDevice, pixels: [UInt8]) -> MTLTexture? {
    let size = crackTileSize
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rg8Unorm, width: size, height: size, mipmapped: false)
    desc.usage = .shaderRead
    desc.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: desc) else {
      logger.error("Could not create the craquelure texture")
      return nil
    }
    pixels.withUnsafeBytes { buf in
      texture.replace(region: MTLRegionMake2D(0, 0, size, size),
                      mipmapLevel: 0,
                      withBytes: buf.baseAddress!,
                      bytesPerRow: size * 2)
    }
    return texture
  }

  nonisolated private static func periodicWorleyEdges(size: Int, cells: Int, seed: Float) -> [Float] {
    func hash(_ cellX: Int, _ cellY: Int) -> SIMD2<Float> {
      var hashed = sin(Float(cellX) * 127.1 + Float(cellY) * 311.7 + seed) * 43758.5453
      let jitterX = hashed - hashed.rounded(.down)
      hashed = sin(Float(cellX) * 269.5 + Float(cellY) * 183.3 + seed * 1.7) * 43758.5453
      let jitterY = hashed - hashed.rounded(.down)
      return SIMD2(jitterX, jitterY)
    }
    var points = [SIMD2<Float>](repeating: .zero, count: cells * cells)
    for cellY in 0..<cells {
      for cellX in 0..<cells {
        points[cellY * cells + cellX] = SIMD2(Float(cellX), Float(cellY))
          + 0.5 + 0.8 * (hash(cellX, cellY) - 0.5)
      }
    }
    var out = [Float](repeating: 0, count: size * size)
    let scale = Float(cells) / Float(size)
    for pixelY in 0..<size {
      for pixelX in 0..<size {
        let cellPoint = SIMD2(Float(pixelX) + 0.5, Float(pixelY) + 0.5) * scale
        let distances = nearestFeatureDistances(to: cellPoint, points: points, cells: cells)
        out[pixelY * size + pixelX] = distances.second - distances.first
      }
    }
    return out
  }

  nonisolated private static func nearestFeatureDistances(to cellPoint: SIMD2<Float>,
                                                          points: [SIMD2<Float>],
                                                          cells: Int) -> (first: Float, second: Float) {
    let homeCellX = Int(cellPoint.x), homeCellY = Int(cellPoint.y)
    var nearestDistance: Float = 8, secondDistance: Float = 8
    for cellDy in -1...1 {
      for cellDx in -1...1 {
        let wrappedX = ((homeCellX + cellDx) % cells + cells) % cells
        let wrappedY = ((homeCellY + cellDy) % cells + cells) % cells
        var featurePoint = points[wrappedY * cells + wrappedX]
        if homeCellX + cellDx < 0 {
          featurePoint.x -= Float(cells)
        } else if homeCellX + cellDx >= cells {
          featurePoint.x += Float(cells)
        }
        if homeCellY + cellDy < 0 {
          featurePoint.y -= Float(cells)
        } else if homeCellY + cellDy >= cells {
          featurePoint.y += Float(cells)
        }
        let distance = simd_length(featurePoint - cellPoint)
        if distance < nearestDistance {
          secondDistance = nearestDistance
          nearestDistance = distance
        } else if distance < secondDistance {
          secondDistance = distance
        }
      }
    }
    return (nearestDistance, secondDistance)
  }
}

#endif
