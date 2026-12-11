//
//  PlateBendKernel.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Foundation

enum PlateBendKernel {
  nonisolated static let radius = Int(GAME_OF_LIFE_BEND_RADIUS)
  nonisolated static let side = radius + 1
  nonisolated static let referenceStrength: Double = 0.07803250
  nonisolated static let taperStart = 0.5
  nonisolated static let taperWidth = 0.55
  nonisolated static let gridSize = 128
  nonisolated static let reference = weights(lengthScale: 1)

  nonisolated static func strength(lengthScale: Float) -> Double {
    referenceStrength * pow(Double(lengthScale), 6)
  }

  nonisolated static func exactResponse(lengthScale: Float, angleX: Double, angleY: Double) -> Double {
    let eigenvalue = 4 - 2 * cos(angleX) - 2 * cos(angleY)
    return 1 / (1 + strength(lengthScale: lengthScale) * eigenvalue * eigenvalue * eigenvalue)
  }

  @concurrent
  nonisolated static func backgroundWeights(lengthScale: Float) async -> [Float] {
    weights(lengthScale: lengthScale)
  }

  nonisolated static func weights(lengthScale: Float) -> [Float] {
    let cosines = (0..<side).map { index in
      (0..<gridSize).map { cos(Double(index) * 2 * .pi * Double($0) / Double(gridSize)) }
    }
    let alongX = partialTransform(strength: strength(lengthScale: lengthScale), cosines: cosines)

    var tapered = [Double](repeating: 0, count: side * side)
    var total = 0.0
    for row in 0..<side {
      for column in 0..<side {
        var sum = 0.0
        for wave in 0..<gridSize {
          sum += alongX[column * gridSize + wave] * cosines[row][wave]
        }
        let distance = (Double(row * row + column * column)).squareRoot()
        let fade = min(max((distance - Double(radius) * taperStart) / (Double(radius) * taperWidth), 0), 1)
        let window = cos(.pi / 2 * fade)
        let weight = sum * window * window
        tapered[row * side + column] = weight
        total += weight * multiplicity(row) * multiplicity(column)
      }
    }

    return tapered.map { Float($0 / total) }
  }

  nonisolated static func response(_ weights: [Float], angleX: Double, angleY: Double) -> Double {
    var result = 1.0
    for row in 0..<side {
      for column in 0..<side where row != 0 || column != 0 {
        let wave = cos(Double(column) * angleX) * cos(Double(row) * angleY)
        result += Double(weights[row * side + column]) * multiplicity(row) * multiplicity(column) * (wave - 1)
      }
    }
    return result
  }

  nonisolated private static func multiplicity(_ index: Int) -> Double {
    index == 0 ? 1 : 2
  }

  nonisolated private static func partialTransform(strength: Double, cosines: [[Double]]) -> [Double] {
    let waveCosines = cosines[1]
    var result = [Double](repeating: 0, count: side * gridSize)
    for waveY in 0..<gridSize {
      for waveX in 0..<gridSize {
        let eigenvalue = 4 - 2 * waveCosines[waveX] - 2 * waveCosines[waveY]
        let symbol = 1 / (1 + strength * eigenvalue * eigenvalue * eigenvalue)
          / Double(gridSize * gridSize)
        for column in 0..<side {
          result[column * gridSize + waveY] += symbol * cosines[column][waveX]
        }
      }
    }
    return result
  }
}
