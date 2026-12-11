//
//  AudioPlayoutClock.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

import Foundation

nonisolated struct AudioPlayoutClock {
  static let maxFrameInterval: Double = 0.1
  static let minimumChunk = 1024
  static let backlogTau: Double = 0.5
  static let maxRateCorrection: Double = 0.1
  static let maxBacklogChunks = 3

  private var lastTime: Double?
  private var averageBacklog: Double = 0
  private var remainder: Double = 0

  mutating func reset() {
    lastTime = nil
    averageBacklog = 0
    remainder = 0
  }

  mutating func samplesToConsume(available: Int, chunk: Int, sampleRate: Double, now: Double) -> Int {
    guard available > 0, sampleRate > 0 else { return 0 }
    let target = max(chunk, Self.minimumChunk)
    guard let lastTime else {
      self.lastTime = now
      averageBacklog = Double(target)
      return max(available - target, 0)
    }
    self.lastTime = now
    if available > target * Self.maxBacklogChunks {
      averageBacklog = Double(target)
      remainder = 0
      return available - target
    }

    let elapsed = min(max(now - lastTime, 0), Self.maxFrameInterval)
    averageBacklog += (Double(available) - averageBacklog) * (1 - exp(-elapsed / Self.backlogTau))
    let error = (averageBacklog - Double(target)) / Double(target)
    let correction = min(max(error * 0.5, -Self.maxRateCorrection), Self.maxRateCorrection)
    let exact = elapsed * sampleRate * (1 + correction) + remainder
    let whole = Int(exact)
    remainder = exact - Double(whole)
    return min(whole, available)
  }
}
