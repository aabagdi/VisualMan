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
    private func pulse(
      at start: TimeInterval,
      duration: TimeInterval = 0.2,
      reference: Float = 1,
      peak: Float = 0.8
    ) -> BassPulse {
      BassPulse(
        start: start,
        duration: duration,
        sharpness: 0.2,
        transient: BassPulse.Transient(attack: 0.5, peak: peak, sharpness: 0.5),
        envelope: [
          BassPulse.Point(time: 0, intensity: 0),
          BassPulse.Point(time: duration / 2, intensity: peak),
          BassPulse.Point(time: duration, intensity: 0),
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

    @Test func ratingAgainstALouderReferenceLowersIntensity() throws {
      let original = pulse(at: 0, reference: 1)
      let rated = try #require(original.rated(against: 2))
      let range = BassHapticAnalyzer.Constants.headroomDecibels - BassHapticAnalyzer.Constants.floorDecibels
      let shift = 20 * log10(Float(0.5)) / range

      #expect(rated.reference == 2)
      #expect(abs(rated.envelope[1].intensity - (0.8 + shift)) < 1e-5)
      #expect(rated.envelope[0].intensity == 0)
      #expect(abs((rated.transient?.peak ?? 0) - (0.8 + shift)) < 1e-5)
    }

    @Test func ratingKeepsFloorPointsAtZero() throws {
      let rated = try #require(pulse(at: 0, reference: 2).rated(against: 1))
      #expect(rated.envelope.first?.intensity == 0)
      #expect(rated.envelope.last?.intensity == 0)
      #expect(rated.envelope[1].intensity > 0.8)
    }

    @Test func ratingWithoutAReferenceKeepsIntensitiesButAppliesTheLimits() {
      let original = pulse(at: 0, reference: 1)
      #expect(original.rated(against: nil)?.envelope[1].intensity == 0.8)
      #expect(pulse(at: 0, peak: 0.08).rated(against: nil) == nil)
    }

    @Test func ratingBelowThePulseLimitDropsThePulse() {
      let range = BassHapticAnalyzer.Constants.headroomDecibels - BassHapticAnalyzer.Constants.floorDecibels
      let louder = pow(10, (0.75 * range) / 20)
      #expect(pulse(at: 0, reference: 1).rated(against: louder) == nil)
    }

    @Test func ratingBelowTheTransientLimitDropsOnlyTheTransient() throws {
      let range = BassHapticAnalyzer.Constants.headroomDecibels - BassHapticAnalyzer.Constants.floorDecibels
      let louder = pow(10, (0.65 * range) / 20)
      let rated = try #require(pulse(at: 0, reference: 1).rated(against: louder))
      #expect(rated.transient == nil)
      #expect(abs(rated.peakIntensity - 0.15) < 1e-4)
    }

    @Test func insertClipsNewPulsesOverlappingAKeptPulse() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 2.9, duration: 0.5)], covering: 0 ..< 6)
      track.discard(from: 3)
      track.insert([pulse(at: 3.1, duration: 0.4), pulse(at: 3.6)], covering: 3 ..< 6)

      #expect(track.pulses.map(\.start) == [2.9, 3.4, 3.6])
      #expect(track.pulses[1].transient == nil)
      #expect(abs(track.pulses[1].end - 3.5) < 1e-9)
    }

    @Test func insertEndsANewPulseWhereTheFollowingPulseStarts() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 5)], covering: 5 ..< 8)
      track.insert([pulse(at: 4.6), pulse(at: 4.9, duration: 0.4)], covering: 0 ..< 5)

      #expect(track.pulses.map(\.start) == [4.6, 4.9, 5])
      #expect(abs(track.pulses[1].end - 5) < 1e-9)
      #expect(abs((track.pulses[1].envelope.last?.intensity ?? 0) - 0.4) < 1e-5)
      #expect(track.pulses[1].transient != nil)
      #expect(track.pulses[2].transient != nil)
    }

    @Test func aCutPartIsRatedByItsOwnPeak() throws {
      let whole = pulse(at: 0)
      #expect(whole.rated(against: 1) != nil)

      let tail = try #require(whole.resumed(at: 0.19))
      let head = try #require(whole.ended(at: 0.01))
      #expect(abs(tail.peakIntensity - 0.08) < 1e-5)
      #expect(abs(head.peakIntensity - 0.08) < 1e-5)
      #expect(tail.rated(against: 1) == nil)
      #expect(head.rated(against: 1) == nil)
    }

    @Test func runPulsesAfterAFollowingPulseAreKept() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 5)], covering: 5 ..< 6)
      track.insert([pulse(at: 4.6), pulse(at: 5.3)], covering: 0 ..< 5)
      #expect(track.pulses.map(\.start) == [4.6, 5, 5.3])
    }

    @Test func aFaintPrecedingPulseGivesWay() {
      var track = BassHapticTrack()
      track.reference = 1
      track.insert([pulse(at: 2.9, duration: 0.5, peak: 0.08)], covering: 0 ..< 6)
      track.discard(from: 3)
      track.insert([pulse(at: 3.1)], covering: 3 ..< 6)

      #expect(track.pulses.map(\.start) == [2.9, 3.1])
      #expect(abs(track.pulses[0].end - 3.1) < 1e-9)
      #expect(track.pulses[1].transient != nil)
    }

    @Test func aQueuedPulseHoldsEvenWhenItHasTurnedFaint() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 2.9, duration: 0.5)], covering: 0 ..< 6)
      track.markQueued([2.9 ..< 3.4])
      track.discard(from: 3)
      track.reference = 100
      track.insert([pulse(at: 3.1, duration: 0.4, reference: 100)], covering: 3 ..< 6)

      #expect(abs(track.pulses[0].end - 3.4) < 1e-9)
      #expect(abs(track.pulses[1].start - 3.4) < 1e-9)
    }

    @Test func aFaintPulseGivesWayOnceTheQueueIsCleared() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 2.9, duration: 0.5)], covering: 0 ..< 6)
      track.markQueued([2.9 ..< 3.4])
      track.clearQueued()
      track.discard(from: 3)
      track.reference = 100
      track.insert([pulse(at: 3.1, duration: 0.4, reference: 100)], covering: 3 ..< 6)

      #expect(abs(track.pulses[0].end - 3.1) < 1e-9)
      #expect(track.pulses[1].start == 3.1)
    }

    @Test func aQueuedPulseIsKeptUntilItsOwnEnd() {
      var track = BassHapticTrack()
      track.markQueued([0 ..< 20.02])
      track.pruneQueued(endedBy: 20.01)
      #expect(track.isQueued(startingAt: 0))
      track.pruneQueued(endedBy: 20.02)
      #expect(!track.isQueued(startingAt: 0))
    }

    @Test func aChunkResumesTheActivePulseAndListsItsWholeSpan() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 0.75, duration: 0.5), pulse(at: 1.5, duration: 0.25)], covering: 0 ..< 3)
      let chunk = track.chunk(startingIn: 1 ..< 2, resumingActive: true, keepingTransientWithin: 0)

      #expect(chunk.pulses.map(\.start) == [1, 1.5])
      #expect(chunk.pulses[0].transient == nil)
      #expect(chunk.sources == [0.75 ..< 1.25, 1.5 ..< 1.75])
    }

    @Test func aChunkLeavesOutFaintPulsesAndTheActivePulseWhenNotResuming() {
      var track = BassHapticTrack()
      track.reference = 1
      track.insert(
        [pulse(at: 0.75, duration: 0.5), pulse(at: 1.25, duration: 0.125, peak: 0.08), pulse(at: 1.5, duration: 0.25)],
        covering: 0 ..< 3
      )
      let chunk = track.chunk(startingIn: 1 ..< 2, resumingActive: false, keepingTransientWithin: 0)

      #expect(chunk.pulses.map(\.start) == [1.5])
      #expect(chunk.sources == [1.5 ..< 1.75])
    }

    @Test func aNewPulseInsideAHeldPrecedingPulseIsDropped() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 2.9, duration: 0.5)], covering: 0 ..< 6)
      track.discard(from: 3)
      track.insert([pulse(at: 3.05), pulse(at: 3.5)], covering: 3 ..< 6)
      #expect(track.pulses.map(\.start) == [2.9, 3.5])
    }

    @Test func aNewPulseStartingWithAHeldFollowingPulseIsDropped() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 5)], covering: 5 ..< 6)
      track.insert([pulse(at: 5)], covering: 0 ..< 5)
      #expect(track.pulses.count == 1)
      #expect(track.pulses[0].transient != nil)
    }

    @Test func aFaintFollowingPulseInsideTheNewOneIsRemoved() {
      var track = BassHapticTrack()
      track.reference = 1
      track.insert([pulse(at: 5, duration: 0.1, peak: 0.08), pulse(at: 5.3)], covering: 5 ..< 6)
      track.insert([pulse(at: 4.9, duration: 0.5)], covering: 0 ..< 5)

      #expect(track.pulses.map(\.start) == [4.9, 5.3])
      #expect(abs(track.pulses[0].end - 5.3) < 1e-9)
    }

    @Test func aQueuedFaintFollowingPulseHolds() {
      var track = BassHapticTrack()
      track.reference = 1
      track.insert([pulse(at: 5, duration: 0.4, peak: 0.08)], covering: 5 ..< 6)
      track.markQueued([5 ..< 5.4])
      track.insert([pulse(at: 4.9)], covering: 0 ..< 5)

      #expect(track.pulses.map(\.start) == [4.9, 5])
      #expect(abs(track.pulses[0].end - 5) < 1e-9)
    }

    @Test func aFaintFollowingPulseGivesWay() {
      var track = BassHapticTrack()
      track.reference = 1
      track.insert([pulse(at: 5, duration: 0.4, peak: 0.08)], covering: 5 ..< 6)
      track.insert([pulse(at: 4.9)], covering: 0 ..< 5)

      #expect(track.pulses.count == 2)
      #expect(abs(track.pulses[0].end - 5.1) < 1e-9)
      #expect(abs(track.pulses[1].start - 5.1) < 1e-9)
      #expect(track.pulses[0].transient != nil)
    }

    @Test func aFallingReferenceRestoresAQuietKnockAndPulse() throws {
      var quiet = pulse(at: 0)
      quiet.envelope[1].intensity = 0.08
      quiet.transient?.peak = 0.08
      #expect(quiet.rated(against: 1) == nil)

      let range = BassHapticAnalyzer.Constants.headroomDecibels - BassHapticAnalyzer.Constants.floorDecibels
      let quieter = pow(10, -(0.2 * range) / 20)
      let rated = try #require(quiet.rated(against: quieter))
      #expect(abs(rated.peakIntensity - 0.28) < 1e-4)
      #expect(rated.transient != nil)
    }

    @Test func insertKeepsAbuttingPulsesWhole() {
      var track = BassHapticTrack()
      track.insert([pulse(at: 1, duration: 0.5)], covering: 0 ..< 2)
      track.insert([pulse(at: 1.5)], covering: 2 ..< 4)
      #expect(track.pulses[1].start == 1.5)
      #expect(track.pulses[1].transient != nil)
    }
  }
}
