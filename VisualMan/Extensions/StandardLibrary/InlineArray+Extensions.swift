//
//  InlineArray+Extensions.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/10/26.
//

import Accelerate
import Foundation

extension InlineArray: @retroactive Equatable where Element: Equatable {
  public static func == (lhs: Self, rhs: Self) -> Bool {
    (0..<Self.count).allSatisfy { lhs[$0] == rhs[$0] }
  }
}

extension InlineArray<1024, Float> {
  private enum FrequencyBands {
    static let bassRange = 1..<10
    static let midRange = 10..<50
    static let highRange = 50..<350
  }

  var bassLevel: Float {
    var bassResult: Float = 0.0
    for binIndex in FrequencyBands.bassRange { bassResult += self[binIndex] }
    return bassResult / Float(FrequencyBands.bassRange.count)
  }

  var midLevel: Float {
    withUnsafeBorrowedElementPointer { levels in
      let band = levels + FrequencyBands.midRange.lowerBound
      let count = vDSP_Length(FrequencyBands.midRange.count)
      var midAvg: Float = 0.0
      var midMax: Float = 0.0
      vDSP_meanv(band, 1, &midAvg, count)
      vDSP_maxv(band, 1, &midMax, count)
      return midAvg * 0.5 + midMax * 0.5
    }
  }

  var highLevel: Float {
    withUnsafeBorrowedElementPointer { levels in
      let band = levels + FrequencyBands.highRange.lowerBound
      let count = vDSP_Length(FrequencyBands.highRange.count)
      var highAvg: Float = 0.0
      var highMax: Float = 0.0
      vDSP_meanv(band, 1, &highAvg, count)
      vDSP_maxv(band, 1, &highMax, count)
      return highMax * 0.7 + highAvg * 0.3
    }
  }
}

extension InlineArray where Element: BitwiseCopyable {
  nonisolated mutating func withUnsafeElementPointer<Result>(
    _ body: (UnsafeMutablePointer<Element>) throws -> Result
  ) rethrows -> Result {
    try withUnsafeMutablePointer(to: &self) { ptr in
      try body(UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: Element.self))
    }
  }

  nonisolated borrowing func withUnsafeBorrowedElementPointer<Result>(
    _ body: (UnsafePointer<Element>) throws -> Result
  ) rethrows -> Result {
    try withUnsafePointer(to: self) { ptr in
      try body(UnsafeRawPointer(ptr).assumingMemoryBound(to: Element.self))
    }
  }
}
