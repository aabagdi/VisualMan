//
//  BassPulse+HapticCurves.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/3/26.
//

import CoreHaptics

extension BassPulse {
  func intensityCurves(at offset: TimeInterval, gain: Float, pointLimit: Int) -> [CHHapticParameterCurve] {
    let points = envelope
    var curves: [CHHapticParameterCurve] = []
    var index = 0

    while index < points.count - 1 {
      let end = min(index + pointLimit, points.count)
      let first = points[index]
      let controlPoints = points[index ..< end].map {
        CHHapticParameterCurve.ControlPoint(
          relativeTime: $0.time - first.time,
          value: min($0.intensity * gain, 1)
        )
      }
      curves.append(
        CHHapticParameterCurve(
          parameterID: .hapticIntensityControl,
          controlPoints: controlPoints,
          relativeTime: offset + first.time
        )
      )
      index = end - 1
    }

    return curves
  }
}
