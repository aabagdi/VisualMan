//
//  VisualizerQuality.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

import Foundation

nonisolated enum VisualizerQuality: String, CaseIterable, Sendable {
  case full
  case balanced
  case light

  var displayName: LocalizedStringResource {
    switch self {
    case .full: "Full"
    case .balanced: "Balanced"
    case .light: "Light"
    }
  }

  var resolutionScale: Float {
    switch self {
    case .full: 1.0
    case .balanced: 0.8
    case .light: 0.6
    }
  }

  var simulationDetail: Float {
    switch self {
    case .full: 1.0
    case .balanced: 0.65
    case .light: 0.4
    }
  }

  var maxFramesPerSecond: Int {
    switch self {
    case .full, .balanced: 120
    case .light: 60
    }
  }

  static func recommended(modelIdentifier: String, physicalMemory: UInt64) -> VisualizerQuality {
    if let generation = iPhoneGeneration(modelIdentifier) {
      switch generation {
      case 16...: return .full
      case 14...15: return .balanced
      default: return .light
      }
    }
    let gigabytes = Double(physicalMemory) / 1_073_741_824
    if gigabytes >= 7 { return .full }
    if gigabytes >= 5 { return .balanced }
    return .light
  }

  private static func iPhoneGeneration(_ modelIdentifier: String) -> Int? {
    guard modelIdentifier.hasPrefix("iPhone") else { return nil }
    return Int(modelIdentifier.dropFirst(6).prefix { $0.isNumber })
  }
}
