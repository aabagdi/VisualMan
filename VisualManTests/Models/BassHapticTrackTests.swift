//
//  BassHapticTrackTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/3/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct BassHapticTrackTests {
    private func pulse(at start: TimeInterval, duration: TimeInterval = 0.2, reference: Float = 1) -> BassPulse {
      BassPulse(
        start: start,
        duration: duration,
        sharpness: 0.2,
        transient: BassPulse.Transient(attack: 0.5, peak: 0.8, sharpness: 0.5),
        envelope: [
          BassPulse.Point(time: 0, intensity: 0),
          BassPulse.Point(time: duration / 2, intensity: 0.8),
          BassPulse.Point(time: duration, intensity: 0)
        ],
        reference: reference
      )
    }

    @Test func discardKeepsPulsesStartingBeforeTheCut() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 1), pulse(at: 2.9, duration: 0.5), pulse(at: 4)], covering: 0 ..< 6)
      track.insert([pulse(at: 9)], covering: 8 ..< 10)
      track.discard(from: 3)

      #expect(track.pulses.map(\.start) == [1, 2.9])
      #expect(track.coverage == [0 ..< 3])
      #expect(track.coveredEnd(at: 2) == 3)
      #expect(track.coveredEnd(at: 3) == nil)
    }

    @Test func discardInsideInfiniteCoverageClipsIt() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 1)], covering: 0 ..< .infinity)
      track.discard(from: 5)
      #expect(track.coverage == [0 ..< 5])
    }

    @Test func adjacentRegionsMergeAndStraddlingPulsesStaySorted() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 5.5)], covering: 5 ..< 8)
      track.insert([pulse(at: 2), pulse(at: 4.9, duration: 0.4)], covering: 0 ..< 5)

      #expect(track.coverage == [0 ..< 8])
      #expect(track.pulses.map(\.start) == [2, 4.9, 5.5])
      #expect(track.pulse(activeAt: 5.1)?.start == 4.9)
    }

    @Test func ratingAgainstALouderReferenceLowersIntensity() {
      let original = pulse(at: 0, reference: 1)
      let rated = original.rated(against: 2)
      let range = BassHapticAnalyzer.Constants.headroomDecibels - BassHapticAnalyzer.Constants.floorDecibels
      let shift = 20 * log10(Float(0.5)) / range

      #expect(rated.reference == 2)
      #expect(abs(rated.envelope[1].intensity - (0.8 + shift)) < 1e-5)
      #expect(rated.envelope[0].intensity == 0)
      #expect(abs((rated.transient?.peak ?? 0) - (0.8 + shift)) < 1e-5)
    }

    @Test func ratingKeepsFloorPointsAtZero() {
      let rated = pulse(at: 0, reference: 2).rated(against: 1)
      #expect(rated.envelope.first?.intensity == 0)
      #expect(rated.envelope.last?.intensity == 0)
      #expect(rated.envelope[1].intensity > 0.8)
    }

    @Test func ratingWithoutAReferenceChangesNothing() {
      let original = pulse(at: 0, reference: 1)
      #expect(original.rated(against: nil).envelope[1].intensity == 0.8)
    }
  }
}
