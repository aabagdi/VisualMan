//
//  AudioCAMetalLayerView+Thermal.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

#if !targetEnvironment(simulator)
import Foundation
import QuartzCore

extension AudioCAMetalLayerView.Coordinator {
  func thermalStateChanged() {
    let newState = ProcessInfo.processInfo.thermalState
    guard newState != currentThermalState else { return }
    currentThermalState = newState
    applyThermalPolicy()
  }

  func applyThermalPolicy() {
    switch currentThermalState {
    case .nominal:
      targetFPS = 120
      drawableScaleFactor = 1.0
    case .fair:
      targetFPS = 120
      drawableScaleFactor = 0.9
    case .serious:
      targetFPS = 60
      drawableScaleFactor = 0.7
    case .critical:
      targetFPS = 60
      drawableScaleFactor = 0.55
    @unknown default:
      targetFPS = 60
      drawableScaleFactor = 1.0
    }
    displayLink?.preferredFrameRateRange = makeFrameRateRange()
  }
}

#endif
