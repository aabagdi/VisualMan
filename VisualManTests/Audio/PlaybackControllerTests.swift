//
//  PlaybackControllerTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Dependencies
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct PlaybackControllerTests {
    let engine = FakePlaybackEngine()
    let controls = FakeNowPlayingControls()
    let playlist = AudioPlaylistManager()
    let playback: PlaybackController

    init() {
      playback = withDependencies { [engine, controls, playlist] in
        $0.continuousClock = ImmediateClock()
        $0.playbackEngine = engine
        $0.nowPlayingControls = controls
        $0[AudioPlaylistManager.self] = playlist
      } operation: {
        PlaybackController()
      }
    }

    @Test func startPlaysTheStartingSong() async {
      playback.start(audioSources: .songs("A", "B", "C"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })

      #expect(engine.playedTitles == ["B"])
      #expect(playlist.currentIndex == 1)
      #expect(controls.activateCount == 1)
      #expect(controls.trackTitles == ["B"])
    }

    @Test func startDoesNotRestartTheSongAlreadyLoaded() async {
      let songs: [TestAudioSource] = .songs("A", "B")
      playback.start(audioSources: songs, startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })

      playback.start(audioSources: songs, startingIndex: 0)
      await Task.megaYield()

      #expect(engine.playedTitles == ["A"])
    }

    @Test func skipBackwardsRestartsAfterThreeSeconds() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 42

      playback.skipBackwards()

      #expect(engine.calls.last == .seek(0))
      #expect(playlist.currentIndex == 1)
    }

    @Test func skipBackwardsGoesToThePreviousSongNearTheStart() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 1

      playback.skipBackwards()
      #expect(await waitUntil { engine.playedTitles.count == 2 })

      #expect(playlist.currentIndex == 0)
      #expect(engine.playedTitles == ["B", "A"])
      #expect(engine.calls.contains(.stopForTransition))
    }

    @Test func skipBackwardsOnTheFirstSongRestartsIt() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 1

      playback.skipBackwards()

      #expect(engine.calls.last == .seek(0))
      #expect(playlist.currentIndex == 0)
    }

    @Test func skipForwardsOnTheLastSongDoesNothing() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })

      playback.skipForwards()
      await Task.megaYield()

      #expect(playlist.currentIndex == 1)
      #expect(engine.playedTitles == ["B"])
      #expect(!engine.calls.contains(.stopForTransition))
    }

    @Test func finishedSongAdvancesToTheNextOne() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })

      engine.finishCurrentSong()
      #expect(await waitUntil { engine.playedTitles.count == 2 })

      #expect(playlist.currentIndex == 1)
      #expect(engine.playedTitles == ["A", "B"])
      #expect(controls.trackTitles == ["A", "B"])
    }

    @Test func finishedLastSongStopsAndRewindsThePlaylist() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })

      engine.finishCurrentSong()
      #expect(await waitUntil { engine.calls.contains(.stop) })

      #expect(playlist.currentIndex == 0)
      #expect(controls.cleanupCount == 1)
      #expect(engine.playedTitles == ["B"])
    }

    @Test func startDoesNotRestartTheSongStillLoading() async {
      let songs: [TestAudioSource] = .songs("A", "B")
      engine.holdsPlay = true
      playback.start(audioSources: songs, startingIndex: 0)
      #expect(await waitUntil { engine.playedTitles.count == 1 })

      playback.start(audioSources: songs, startingIndex: 0)
      await Task.megaYield()
      engine.releasePlay()
      #expect(await waitUntil { engine.isPlaying })

      #expect(engine.playedTitles == ["A"])
    }

    @Test func playAfterTheSongEndedRestartsIt() async {
      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })
      engine.stop()

      playback.play()
      #expect(await waitUntil { engine.playedTitles.count == 2 })

      #expect(engine.playedTitles == ["A", "A"])
      #expect(!engine.calls.contains(.resume))
      #expect(controls.activateCount == 2)
    }

    @Test func failedPlaybackWrapsTheError() async {
      engine.failsToPlay = true

      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { playback.failedPlaying })

      #expect(playback.failedPlaying)
      guard case .failedToPlay = playback.playingError else {
        Issue.record("Expected failedToPlay, got \(String(describing: playback.playingError))")
        return
      }
    }

    @Test func failedPlaybackKeepsAnAppError() async {
      engine.failsToPlay = true
      engine.playFailure = VMError.invalidURL

      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { playback.failedPlaying })

      #expect(playback.failedPlaying)
      guard case .invalidURL = playback.playingError else {
        Issue.record("Expected invalidURL, got \(String(describing: playback.playingError))")
        return
      }
    }

    @Test func togglePlaybackPausesAndResumes() async {
      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 30

      playback.togglePlayback()
      #expect(!engine.isPlaying)
      #expect(engine.calls.last == .pause)

      playback.togglePlayback()
      #expect(await waitUntil { engine.isPlaying })
      #expect(engine.calls.last == .resume)
      #expect(engine.playedTitles == ["A"])
    }

    @Test func lockScreenNextSkipsForwards() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })

      controls.onNext?()
      #expect(await waitUntil { engine.playedTitles.count == 2 })

      #expect(playlist.currentIndex == 1)
    }

    @Test func lockScreenPauseAndPlay() async {
      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 30

      controls.onPause?()
      #expect(engine.calls.last == .pause)

      controls.onPlay?()
      #expect(await waitUntil { engine.isPlaying })
      #expect(engine.calls.last == .resume)
    }

    @Test func lockScreenPlayPauseToggles() async {
      playback.start(audioSources: .songs("A"), startingIndex: 0)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 30

      controls.onPlayPause?()
      #expect(engine.calls.last == .pause)

      controls.onPlayPause?()
      #expect(await waitUntil { engine.isPlaying })
      #expect(engine.calls.last == .resume)
    }

    @Test func lockScreenPreviousSkipsBackwards() async {
      playback.start(audioSources: .songs("A", "B"), startingIndex: 1)
      #expect(await waitUntil { engine.isPlaying })
      engine.currentTime = 1

      controls.onPrevious?()
      #expect(await waitUntil { engine.playedTitles.count == 2 })

      #expect(playlist.currentIndex == 0)
      #expect(engine.playedTitles == ["B", "A"])
    }

    @Test func playerVisibilityNeverGoesNegative() {
      playback.playerDisappeared()
      #expect(!playback.isPlayerOnScreen)

      playback.playerAppeared()
      playback.playerAppeared()
      playback.playerDisappeared()
      #expect(playback.isPlayerOnScreen)

      playback.playerDisappeared()
      #expect(!playback.isPlayerOnScreen)
    }
  }
}
