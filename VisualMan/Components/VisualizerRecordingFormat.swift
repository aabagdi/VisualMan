//
//  VisualizerRecordingFormat.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

import Foundation

nonisolated enum VisualizerRecordingFormat: String, CaseIterable, Sendable {
  case hdr
  case sdr

  var displayName: LocalizedStringResource {
    switch self {
    case .hdr: "HDR"
    case .sdr: "SDR"
    }
  }

  var isHDR: Bool { self == .hdr }
}
