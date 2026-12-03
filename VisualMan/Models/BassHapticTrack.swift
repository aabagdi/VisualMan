//
//  BassHapticTrack.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import Foundation

nonisolated struct BassPulse: Sendable {
  struct Point: Sendable {
    var time: TimeInterval
    var intensity: Float
  }

  struct Transient: Sendable {
    var attack: Float
    var peak: Float
    var sharpness: Float

    var intensity: Float { attack * min(peak, 1) }
  }

  var start: TimeInterval
  var duration: TimeInterval
  var sharpness: Float
  var transient: Transient?
  var envelope: [Point]
  var reference: Float

  var end: TimeInterval { start + duration }

  func rated(against newReference: Float?) -> BassPulse {
    guard let newReference, newReference > 0, newReference != reference else { return self }
    let constants = BassHapticAnalyzer.Constants.self
    let shift = 20 * log10(reference / newReference) / (constants.headroomDecibels - constants.floorDecibels)
    var pulse = self
    pulse.envelope = envelope.map {
      Point(time: $0.time, intensity: $0.intensity > 0 ? max(0, $0.intensity + shift) : 0)
    }
    if let transient {
      pulse.transient?.peak = max(0, transient.peak + shift)
    }
    pulse.reference = newReference
    return pulse
  }

  func resumed(at time: TimeInterval, keepingTransientWithin tolerance: TimeInterval = 0) -> BassPulse? {
    let offset = time - start
    guard offset > 0, offset < duration,
          let next = envelope.firstIndex(where: { $0.time > offset }), next > 0 else { return nil }

    let before = envelope[next - 1]
    let after = envelope[next]
    let fraction = Float((offset - before.time) / (after.time - before.time))
    let entry = Point(time: 0, intensity: before.intensity + (after.intensity - before.intensity) * fraction)
    let remainder = envelope[next...].map { Point(time: $0.time - offset, intensity: $0.intensity) }

    return BassPulse(
      start: time,
      duration: duration - offset,
      sharpness: sharpness,
      transient: offset <= tolerance ? transient : nil,
      envelope: [entry] + remainder,
      reference: reference
    )
  }
}

nonisolated struct BassHapticTrack: Sendable {
  private static let coverageTolerance: TimeInterval = 1e-6

  private(set) var pulses: [BassPulse] = []
  private(set) var coverage: [Range<TimeInterval>] = []
  var reference: Float?

  func coveredEnd(at time: TimeInterval) -> TimeInterval? {
    coverage.first { $0.contains(time) }?.upperBound
  }

  func coverageStart(after time: TimeInterval) -> TimeInterval {
    coverage.first { $0.lowerBound > time }?.lowerBound ?? .infinity
  }

  mutating func insert(_ newPulses: [BassPulse], covering range: Range<TimeInterval>) {
    if let first = newPulses.first {
      pulses.insert(contentsOf: newPulses, at: firstIndex(startingAtOrAfter: first.start))
    }
    guard !range.isEmpty else { return }

    var merged = range
    coverage.removeAll { other in
      guard other.lowerBound <= merged.upperBound + Self.coverageTolerance,
            merged.lowerBound <= other.upperBound + Self.coverageTolerance else { return false }
      merged = min(merged.lowerBound, other.lowerBound) ..< max(merged.upperBound, other.upperBound)
      return true
    }
    coverage.insert(merged, at: coverage.firstIndex { $0.lowerBound > merged.lowerBound } ?? coverage.count)
  }

  mutating func discard(from cut: TimeInterval) {
    pulses.removeSubrange(firstIndex(startingAtOrAfter: cut)...)
    coverage = coverage.compactMap { range in
      guard range.lowerBound < cut else { return nil }
      return range.lowerBound ..< min(range.upperBound, cut)
    }
  }

  func pulses(startingIn range: Range<TimeInterval>) -> ArraySlice<BassPulse> {
    pulses[firstIndex(startingAtOrAfter: range.lowerBound) ..< firstIndex(startingAtOrAfter: range.upperBound)]
  }

  func pulse(activeAt time: TimeInterval) -> BassPulse? {
    let index = firstIndex(startingAtOrAfter: time)
    guard index > 0, pulses[index - 1].end > time else { return nil }
    return pulses[index - 1]
  }

  private func firstIndex(startingAtOrAfter time: TimeInterval) -> Int {
    var low = 0
    var high = pulses.count
    while low < high {
      let middle = (low + high) / 2
      if pulses[middle].start < time {
        low = middle + 1
      } else {
        high = middle
      }
    }
    return low
  }
}
