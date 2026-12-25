//
//  AccessibilityManager.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import Foundation
import MediaAccessibility
import Sharing
import UIKit

nonisolated enum VisualizerIntensity: String, CaseIterable, Sendable {
  case calm
  case normal
  case intense

  var displayName: LocalizedStringResource {
    switch self {
    case .calm: "Calm"
    case .normal: "Normal"
    case .intense: "Intense"
    }
  }

  var gain: Float {
    switch self {
    case .calm: 0.6
    case .normal, .intense: 1.0
    }
  }

  var transientBoost: Float {
    switch self {
    case .intense: 0.6
    case .calm, .normal: 0
    }
  }

  var waveformGain: Float {
    switch self {
    case .calm: 0.6
    case .normal: 1.0
    case .intense: 1.3
    }
  }

  var riseSeconds: Float {
    switch self {
    case .calm: 0.3
    case .normal, .intense: 0
    }
  }

  var fallSeconds: Float {
    switch self {
    case .calm: 0.5
    case .normal, .intense: 0
    }
  }
}

@Observable
@MainActor
final class AccessibilityManager {
  private(set) var systemDimsFlashingLights = MADimFlashingLightsEnabled()
  private(set) var systemReducesMotion = UIAccessibility.isReduceMotionEnabled

  @ObservationIgnored @Shared(.reducesFlashingOverride) private var reducesFlashingOverride
  @ObservationIgnored @Shared(.visualizerIntensityOverride) private var intensityOverride
  @ObservationIgnored @Shared(.keepsControlsVisible) private var storedKeepsControlsVisible
  @ObservationIgnored @Shared(.visualizerInteractionEnabled) private var storedAllowsVisualizerInteraction

  var reducesFlashing: Bool {
    get { reducesFlashingOverride ?? systemDimsFlashingLights }
    set { $reducesFlashingOverride.withLock { $0 = newValue == systemDimsFlashingLights ? nil : newValue } }
  }

  var intensity: VisualizerIntensity {
    get { intensityOverride ?? systemIntensity }
    set { $intensityOverride.withLock { $0 = newValue == systemIntensity ? nil : newValue } }
  }

  private var systemIntensity: VisualizerIntensity {
    systemReducesMotion ? .calm : .normal
  }

  var keepsControlsVisible: Bool {
    get { storedKeepsControlsVisible }
    set { $storedKeepsControlsVisible.withLock { $0 = newValue } }
  }

  var allowsVisualizerInteraction: Bool {
    get { storedAllowsVisualizerInteraction }
    set { $storedAllowsVisualizerInteraction.withLock { $0 = newValue } }
  }

  @ObservationIgnored private var observers: [any NSObjectProtocol] = []

  init() {
    clearOverridesMatchingSystem()

    let names = [
      Notification.Name(kMADimFlashingLightsChangedNotification as String),
      UIAccessibility.reduceMotionStatusDidChangeNotification,
      UIApplication.didBecomeActiveNotification,
    ]
    observers = names.map { name in
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.refreshSystemSettings()
        }
      }
    }
  }

  isolated deinit {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func refreshSystemSettings() {
    let dimsFlashingLights = MADimFlashingLightsEnabled()
    if dimsFlashingLights != systemDimsFlashingLights {
      systemDimsFlashingLights = dimsFlashingLights
    }
    let reducesMotion = UIAccessibility.isReduceMotionEnabled
    if reducesMotion != systemReducesMotion {
      systemReducesMotion = reducesMotion
    }
    clearOverridesMatchingSystem()
  }

  private func clearOverridesMatchingSystem() {
    if reducesFlashingOverride == systemDimsFlashingLights {
      $reducesFlashingOverride.withLock { $0 = nil }
    }
    if intensityOverride == systemIntensity {
      $intensityOverride.withLock { $0 = nil }
    }
  }
}
