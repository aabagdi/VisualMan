//
//  FakePlaybackEngine.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Foundation
@testable import VisualMan

final class FakePlaybackEngine: PlaybackEngine {
  enum Call: Equatable {
    case play(String?)
    case pause
    case resume
    case seek(TimeInterval)
    case stopForTransition
    case stop
  }

  struct PlayFailure: Error {}

  var isPlaying = false
  var currentTime: TimeInterval = 0
  var duration: TimeInterval = 180
  var currentAudioSourceURL: URL?
  var failedToInitialize = false
  var initializationError: VMError?
  var failsToPlay = false
  var playFailure: any Error = PlayFailure()
  var holdsPlay = false

  private(set) var calls: [Call] = []
  private(set) var nowPlayingUpdateHandler: (@MainActor () -> Void)?
  private var completionContinuations: [AsyncStream<Void>.Continuation] = []
  private var heldPlay: CheckedContinuation<Void, Never>?

  var playedTitles: [String?] {
    calls.compactMap {
      if case let .play(title) = $0 { title } else { nil }
    }
  }

  func playbackCompletions() -> AsyncStream<Void> {
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    completionContinuations.append(continuation)
    return stream
  }

  func finishCurrentSong() {
    isPlaying = false
    for continuation in completionContinuations {
      continuation.yield()
    }
  }

  func releasePlay() {
    holdsPlay = false
    heldPlay?.resume()
    heldPlay = nil
  }

  func startNowPlayingTimer(updateHandler: @escaping @MainActor () -> Void) {
    nowPlayingUpdateHandler = updateHandler
  }

  func play(_ source: any AudioSource) async throws {
    calls.append(.play(source.title))
    if holdsPlay {
      await withCheckedContinuation { heldPlay = $0 }
    }
    if failsToPlay { throw playFailure }
    currentAudioSourceURL = source.getPlaybackURL()
    currentTime = 0
    isPlaying = true
  }

  func pause() {
    calls.append(.pause)
    isPlaying = false
  }

  func resume() async {
    calls.append(.resume)
    isPlaying = true
  }

  func seek(to time: TimeInterval) {
    calls.append(.seek(time))
    currentTime = time
  }

  func stopForTransition() {
    calls.append(.stopForTransition)
    isPlaying = false
    currentTime = 0
    currentAudioSourceURL = nil
  }

  func stop() {
    calls.append(.stop)
    isPlaying = false
    currentTime = 0
    currentAudioSourceURL = nil
  }
}
