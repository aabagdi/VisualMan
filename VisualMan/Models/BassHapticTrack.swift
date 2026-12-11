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

  var peakIntensity: Float { envelope.lazy.map(\.intensity).max() ?? 0 }

  func rated(against newReference: Float?) -> BassPulse? {
    let constants = BassHapticAnalyzer.Constants.self
    var pulse = self
    if let newReference, newReference > 0, newReference != reference {
      let shift = 20 * log10(reference / newReference) / (constants.headroomDecibels - constants.floorDecibels)
      pulse.envelope = envelope.map {
        Point(time: $0.time, intensity: $0.intensity > 0 ? max(0, $0.intensity + shift) : 0)
      }
      pulse.transient?.peak = max(0, (transient?.peak ?? 0) + shift)
      pulse.reference = newReference
    }
    guard pulse.peakIntensity >= constants.minimumPulseIntensity else { return nil }
    if let transient = pulse.transient, transient.intensity < constants.minimumTransientIntensity {
      pulse.transient = nil
    }
    return pulse
  }

  func ended(at time: TimeInterval) -> BassPulse? {
    let offset = time - start
    guard offset > 0 else { return nil }
    guard offset < duration, let next = envelope.firstIndex(where: { $0.time >= offset }), next > 0 else {
      return self
    }

    let before = envelope[next - 1]
    let after = envelope[next]
    let fraction = Float((offset - before.time) / (after.time - before.time))
    var pulse = self
    pulse.duration = offset
    pulse.envelope = Array(envelope[..<next])
      + [Point(time: offset, intensity: before.intensity + (after.intensity - before.intensity) * fraction)]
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
  struct Chunk: Sendable {
    var pulses: [BassPulse] = []
    var sources: [Range<TimeInterval>] = []
  }

  private static let coverageTolerance: TimeInterval = 1e-6

  private(set) var pulses: [BassPulse] = []
  private(set) var coverage: [Range<TimeInterval>] = []
  private var queued: [TimeInterval: TimeInterval] = [:]
  var reference: Float?

  func coveredEnd(at time: TimeInterval) -> TimeInterval? {
    coverage.first { $0.contains(time) }?.upperBound
  }

  func coverageStart(after time: TimeInterval) -> TimeInterval {
    coverage.first { $0.lowerBound > time }?.lowerBound ?? .infinity
  }

  func chunk(
    startingIn range: Range<TimeInterval>,
    resumingActive: Bool,
    keepingTransientWithin tolerance: TimeInterval
  ) -> Chunk {
    var chunk = Chunk()
    if resumingActive, let active = pulse(activeAt: range.lowerBound), let rated = active.resumed(
      at: range.lowerBound,
      keepingTransientWithin: tolerance
    )?.rated(against: reference) {
      chunk.pulses.append(rated)
      chunk.sources.append(active.start ..< active.end)
    }
    for pulse in pulses(startingIn: range) {
      guard let rated = pulse.rated(against: reference) else { continue }
      chunk.pulses.append(rated)
      chunk.sources.append(pulse.start ..< pulse.end)
    }
    return chunk
  }

  func isQueued(startingAt start: TimeInterval) -> Bool {
    queued[start] != nil
  }

  mutating func markQueued(_ sources: [Range<TimeInterval>]) {
    for source in sources {
      queued[source.lowerBound] = source.upperBound
    }
  }

  mutating func pruneQueued(endedBy time: TimeInterval) {
    guard queued.values.contains(where: { $0 <= time }) else { return }
    queued = queued.filter { $0.value > time }
  }

  mutating func clearQueued() {
    queued.removeAll()
  }

  mutating func insert(_ newPulses: [BassPulse], covering range: Range<TimeInterval>) {
    for pulse in newPulses {
      place(pulse)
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

  private mutating func place(_ newPulse: BassPulse) {
    var pulse = newPulse
    let index = firstIndex(startingAtOrAfter: pulse.start)

    if index > 0, pulses[index - 1].end > pulse.start + Self.coverageTolerance {
      let previous = pulses[index - 1]
      if holds(previous) {
        guard let resumed = pulse.resumed(at: previous.end) else { return }
        pulse = resumed
      } else {
        pulses[index - 1] = previous.ended(at: pulse.start) ?? previous
      }
    }

    while index < pulses.count, pulse.end > pulses[index].start + Self.coverageTolerance {
      let following = pulses[index]
      if holds(following) {
        guard let ended = pulse.ended(at: following.start) else { return }
        pulse = ended
        break
      }
      if let resumed = following.resumed(at: pulse.end) {
        pulses[index] = resumed
        break
      }
      pulses.remove(at: index)
    }

    pulses.insert(pulse, at: index)
  }

  private func holds(_ pulse: BassPulse) -> Bool {
    isQueued(startingAt: pulse.start) || pulse.rated(against: reference) != nil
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
