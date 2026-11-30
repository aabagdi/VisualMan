//
//  PlaybackEngine.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Foundation

@MainActor
protocol PlaybackEngine: AnyObject, Sendable {
  var isPlaying: Bool { get }
  var currentTime: TimeInterval { get }
  var duration: TimeInterval { get }
  var currentAudioSourceURL: URL? { get }
  var failedToInitialize: Bool { get set }
  var initializationError: VMError? { get set }

  func playbackCompletions() -> AsyncStream<Void>
  func startNowPlayingTimer(updateHandler: @escaping @MainActor () -> Void)
  func play(_ source: any AudioSource) async throws
  func pause()
  func resume() async
  func seek(to time: TimeInterval)
  func stopForTransition()
  func stop()
}
