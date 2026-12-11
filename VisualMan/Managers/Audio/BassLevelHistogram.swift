//
//  BassLevelHistogram.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/3/26.
//

import Accelerate
import Foundation

nonisolated struct BassLevelHistogram {
  private typealias Constants = BassHapticAnalyzer.Constants

  private static let binCount = Int(
    ((Constants.histogramCeilingDecibels - Constants.histogramFloorDecibels) / Constants.histogramStepDecibels)
      .rounded(.up)
  )

  private var counts = [Double](repeating: 0, count: binCount)
  private var peak: Float = 0
  private(set) var sampleCount: Double = 0

  mutating func add(_ values: ArraySlice<Float>) {
    guard !values.isEmpty else { return }
    peak = max(peak, vDSP.maximum(values))
    sampleCount += Double(values.count)
    let floor = pow(10, Constants.histogramFloorDecibels / 20)
    let decibels = vDSP.amplitudeToDecibels(vDSP.clip(values, to: floor ... .greatestFiniteMagnitude), zeroReference: 1)
    for value in decibels {
      counts[Self.bin(for: value)] += 1
    }
  }

  mutating func add(_ other: BassLevelHistogram, weight: Double) {
    guard weight > 0 else { return }
    peak = max(peak, other.peak)
    sampleCount += other.sampleCount * weight
    counts = vDSP.add(multiplication: (other.counts, weight), counts)
  }

  func reference() -> Float? {
    guard peak > Constants.silenceAmplitude else { return nil }
    let threshold = Self.bin(for: 20 * log10(peak * Constants.activeFraction))
    let total = counts[threshold...].reduce(0, +)
    guard total > 0 else { return nil }

    let rank = max(0, total - 1) * Double(Constants.referencePercentile)
    var seen: Double = 0
    for bin in threshold ..< counts.count {
      seen += counts[bin]
      if seen > rank {
        let decibels = Constants.histogramFloorDecibels + (Float(bin) + 0.5) * Constants.histogramStepDecibels
        return min(peak, pow(10, decibels / 20))
      }
    }
    return peak
  }

  private static func bin(for decibels: Float) -> Int {
    let index = Int((decibels - Constants.histogramFloorDecibels) / Constants.histogramStepDecibels)
    return min(max(index, 0), binCount - 1)
  }
}
