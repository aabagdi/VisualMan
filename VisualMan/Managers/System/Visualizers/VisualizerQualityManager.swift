//
//  VisualizerQualityManager.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

import Foundation
import Observation
import Sharing

@Observable
@MainActor
final class VisualizerQualityManager {
  let recommended: VisualizerQuality

  @ObservationIgnored @Shared(.visualizerQualityOverride) private var override

  var selection: VisualizerQuality? {
    get { override }
    set { $override.withLock { $0 = newValue } }
  }

  var level: VisualizerQuality {
    override ?? recommended
  }

  init() {
    recommended = VisualizerQuality.recommended(
      modelIdentifier: Self.modelIdentifier,
      physicalMemory: ProcessInfo.processInfo.physicalMemory)
  }

  private static var modelIdentifier: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { bytes in
      String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""
    }
  }
}
