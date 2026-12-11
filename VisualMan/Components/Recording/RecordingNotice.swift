//
//  RecordingNotice.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Accessibility
import Dependencies
import Foundation
import Observation

enum RecordingToast: Equatable {
  case saved
  case failed
  case couldNotStart

  var message: LocalizedStringResource {
    switch self {
    case .saved: "Recording Saved"
    case .failed: "Recording Couldn't Be Saved"
    case .couldNotStart: "Recording Couldn't Start"
    }
  }

  @MainActor
  func announce() {
    var announcement = AttributedString(localized: message)
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()
  }
}

@MainActor
@Observable
final class RecordingNotice {
  private(set) var toast: RecordingToast?

  @ObservationIgnored private var generation = 0
  @ObservationIgnored @Dependency(\.continuousClock) private var clock

  func show(_ toast: RecordingToast) async {
    toast.announce()
    generation += 1
    let shown = generation
    self.toast = toast
    try? await clock.sleep(for: .seconds(2))
    if shown == generation {
      self.toast = nil
    }
  }
}
