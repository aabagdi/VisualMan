//
//  HapticPatternPartsTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/4/26.
//

import CoreHaptics
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct HapticPatternPartsTests {
    private func pulse(
      at start: TimeInterval,
      duration: TimeInterval = 0.5,
      knock: Bool = true,
      points: Int = 3
    ) -> BassPulse {
      let step = duration / Double(points - 1)
      return BassPulse(
        start: start,
        duration: duration,
        sharpness: 0.3,
        transient: knock ? BassPulse.Transient(attack: 0.5, peak: 0.8, sharpness: 0.8) : nil,
        envelope: (0 ..< points).map {
          BassPulse.Point(time: Double($0) * step, intensity: $0 == 0 || $0 == points - 1 ? 0 : 0.8)
        },
        reference: 1
      )
    }

    private func value(_ id: CHHapticEvent.ParameterID, of event: CHHapticEvent) -> Float? {
      event.eventParameters.first { $0.parameterID == id }?.value
    }

    @Test func eachPulseBecomesOneSustainPlacedFromTheChunkStart() {
      let parts = HapticPatternParts(
        pulses: [pulse(at: 10.25), pulse(at: 11, duration: 0.25)],
        from: 10,
        strength: 1,
        pointLimit: 16
      )

      #expect(parts.sustains.map(\.type) == [.hapticContinuous, .hapticContinuous])
      #expect(parts.sustains.map(\.relativeTime) == [0.25, 1])
      #expect(parts.sustains.map(\.duration) == [0.5, 0.25])
      #expect(parts.sustains.map { value(.hapticSharpness, of: $0) } == [0.3, 0.3])
      #expect(parts.sustains.map { value(.hapticIntensity, of: $0) } == [1, 1])
      #expect(parts.duration == 1.25)
    }

    @Test func aStrengthAboveOneRaisesTheCurvesAndKnocksButNotTheSustain() {
      let parts = HapticPatternParts(pulses: [pulse(at: 0)], from: 0, strength: 1.5, pointLimit: 16)

      #expect(value(.hapticIntensity, of: parts.sustains[0]) == 1)
      #expect(parts.curves[0].controlPoints.map(\.value) == [0, 1, 0])
      #expect(abs((value(.hapticIntensity, of: parts.transients[0]) ?? 0) - 0.6) < 1e-6)
    }

    @Test func aStrengthBelowOneLowersTheSustainAndKnocksButNotTheCurves() {
      let parts = HapticPatternParts(pulses: [pulse(at: 0)], from: 0, strength: 0.5, pointLimit: 16)

      #expect(value(.hapticIntensity, of: parts.sustains[0]) == 0.5)
      #expect(parts.curves[0].controlPoints.map(\.value) == [0, 0.8, 0])
      #expect(abs((value(.hapticIntensity, of: parts.transients[0]) ?? 0) - 0.2) < 1e-6)
    }

    @Test func onlyPulsesWithAKnockGetATransient() throws {
      let parts = HapticPatternParts(
        pulses: [pulse(at: 0.5), pulse(at: 1.5, knock: false)],
        from: 0,
        strength: 1,
        pointLimit: 16
      )
      #expect(parts.transients.map(\.type) == [.hapticTransient])
      #expect(parts.transients.map(\.relativeTime) == [0.5])
      #expect(parts.transients.map { value(.hapticSharpness, of: $0) } == [0.8])
      #expect(try parts.transientPattern() != nil)

      let silent = HapticPatternParts(pulses: [pulse(at: 0, knock: false)], from: 0, strength: 1, pointLimit: 16)
      #expect(try silent.transientPattern() == nil)
    }

    @Test func aLongEnvelopeIsSplitIntoJoinedCurvesWithinThePointLimit() throws {
      let parts = HapticPatternParts(
        pulses: [pulse(at: 2, duration: 3.9, points: 40)],
        from: 1,
        strength: 1,
        pointLimit: 16
      )

      #expect(parts.curves.map(\.controlPoints.count) == [16, 16, 10])
      #expect(parts.curves.allSatisfy { $0.parameterID == .hapticIntensityControl })
      #expect(parts.curves.allSatisfy { $0.controlPoints.first?.relativeTime == 0 })
      let starts = parts.curves.map(\.relativeTime)
      #expect(abs(starts[0] - 1) < 1e-9)
      #expect(abs(starts[1] - 2.5) < 1e-9)
      #expect(abs(starts[2] - 4) < 1e-9)
      for (curve, next) in zip(parts.curves, parts.curves.dropFirst()) {
        let end = curve.relativeTime + (curve.controlPoints.last?.relativeTime ?? 0)
        #expect(abs(end - next.relativeTime) < 1e-9)
      }
      _ = try parts.sustainPattern()
    }
  }
}
