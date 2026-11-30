//
//  NowPlayingControls.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/27/26.
//

import UIKit

@MainActor
protocol NowPlayingControls: AnyObject, Sendable {
  var onPlay: (() -> Void)? { get set }
  var onPause: (() -> Void)? { get set }
  var onPlayPause: (() -> Void)? { get set }
  var onNext: (() -> Void)? { get set }
  var onPrevious: (() -> Void)? { get set }

  func activate()
  func cleanup()
  func updateTrackInfo(title: String?, artist: String?, albumArt: UIImage?, duration: TimeInterval)
  func updatePlaybackPosition(currentTime: TimeInterval, isPlaying: Bool)
}
