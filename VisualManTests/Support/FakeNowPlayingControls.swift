//
//  FakeNowPlayingControls.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import UIKit
@testable import VisualMan

final class FakeNowPlayingControls: NowPlayingControls {
  var onPlay: (() -> Void)?
  var onPause: (() -> Void)?
  var onPlayPause: (() -> Void)?
  var onNext: (() -> Void)?
  var onPrevious: (() -> Void)?

  private(set) var activateCount = 0
  private(set) var cleanupCount = 0
  private(set) var trackTitles: [String?] = []
  private(set) var lastPosition: (currentTime: TimeInterval, isPlaying: Bool)?

  func activate() {
    activateCount += 1
  }

  func cleanup() {
    cleanupCount += 1
    onPlay = nil
    onPause = nil
    onPlayPause = nil
    onNext = nil
    onPrevious = nil
  }

  func updateTrackInfo(title: String?, artist: String?, albumArt: UIImage?, duration: TimeInterval) {
    trackTitles.append(title)
  }

  func updatePlaybackPosition(currentTime: TimeInterval, isPlaying: Bool) {
    lastPosition = (currentTime, isPlaying)
  }
}
