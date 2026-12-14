//
//  HapticPatternParts.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/4/26.
//

import CoreHaptics

struct HapticPatternParts {
  private(set) var sustains: [CHHapticEvent] = []
  private(set) var curves: [CHHapticParameterCurve] = []
  private(set) var transients: [CHHapticEvent] = []
  private(set) var duration: TimeInterval = 0

  init(pulses: [BassPulse], from chunkStart: TimeInterval, strength: Double, pointLimit: Int) {
    let gain = Float(max(strength, 1))

    for pulse in pulses {
      let offset = pulse.start - chunkStart
      sustains.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(min(strength, 1))),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: pulse.sharpness),
          ],
          relativeTime: offset,
          duration: pulse.duration
        )
      )
      curves.append(contentsOf: pulse.intensityCurves(at: offset, gain: gain, pointLimit: pointLimit))
      if let transient = pulse.transient {
        transients.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(
                parameterID: .hapticIntensity,
                value: min(transient.intensity * Float(strength), 1)
              ),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: transient.sharpness),
            ],
            relativeTime: offset
          )
        )
      }
      duration = max(duration, offset + pulse.duration)
    }
  }

  func sustainPattern() throws -> CHHapticPattern {
    try CHHapticPattern(events: sustains, parameterCurves: curves)
  }

  func transientPattern() throws -> CHHapticPattern? {
    guard !transients.isEmpty else { return nil }
    return try CHHapticPattern(events: transients, parameters: [])
  }
}
