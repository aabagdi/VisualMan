//
//  AudioEngineManagerTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Dependencies
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct AudioEngineManagerTests {
    let audioManager: AudioEngineManager

    init() {
      audioManager = withDependencies {
        $0[HapticsManager.self] = HapticsManager()
      } operation: {
        AudioEngineManager()
      }
    }

    @Test func completionReachesEveryListener() async {
      var firstCount = 0
      var secondCount = 0
      let first = Task { for await _ in audioManager.playbackCompletions() { firstCount += 1 } }
      let second = Task { for await _ in audioManager.playbackCompletions() { secondCount += 1 } }
      await Task.megaYield()

      audioManager.playbackState = .playing
      audioManager.handlePlaybackCompleted()
      #expect(await waitUntil { firstCount == 1 && secondCount == 1 })

      #expect(firstCount == 1)
      #expect(secondCount == 1)
      first.cancel()
      second.cancel()
    }

    @Test func cancellingOneListenerKeepsTheOthersAlive() async {
      var survivorCount = 0
      let cancelled = Task { for await _ in audioManager.playbackCompletions() {} }
      let survivor = Task { for await _ in audioManager.playbackCompletions() { survivorCount += 1 } }
      await Task.megaYield()

      cancelled.cancel()
      await Task.megaYield()
      audioManager.playbackState = .playing
      audioManager.handlePlaybackCompleted()
      #expect(await waitUntil { survivorCount == 1 })

      #expect(survivorCount == 1)
      #expect(audioManager.playbackCompletionContinuations.count == 1)
      survivor.cancel()
    }

    @Test func completionIsReportedOnlyOnce() async {
      var count = 0
      let listener = Task { for await _ in audioManager.playbackCompletions() { count += 1 } }
      await Task.megaYield()
      audioManager.duration = 120
      audioManager.playbackState = .playing

      audioManager.handlePlaybackCompleted()
      audioManager.handlePlaybackCompleted()
      #expect(!(await waitUntil { count > 1 }))

      #expect(count == 1)
      #expect(audioManager.playbackState == .completed)
      #expect(audioManager.currentTime == 120)
      listener.cancel()
    }

    @Test func staleScheduledCompletionIsIgnored() {
      audioManager.playbackState = .playing

      audioManager.handleScheduledAudioFinished(playbackID: UUID())

      #expect(audioManager.playbackState == .playing)
    }

    @Test func scheduledCompletionWithoutRenderedPositionIsIgnored() {
      audioManager.playbackState = .playing

      audioManager.handleScheduledAudioFinished(playbackID: audioManager.currentPlaybackID)

      #expect(audioManager.playbackState == .playing)
    }

    @Test func stopForTransitionResetsThePosition() {
      audioManager.playbackState = .playing
      audioManager.currentTime = 30
      audioManager.currentAudioSourceURL = URL(filePath: "/tmp/A.m4a")
      let previousID = audioManager.currentPlaybackID

      audioManager.stopForTransition()

      #expect(audioManager.playbackState == .idle)
      #expect(audioManager.currentTime == 0)
      #expect(!audioManager.hasPlaybackPosition)
      #expect(audioManager.currentAudioSourceURL == nil)
      #expect(audioManager.currentPlaybackID != previousID)
    }
  }
}
