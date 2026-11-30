//
//  MusicPlayerViewModelTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Dependencies
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct MusicPlayerViewModelTests {
    let engine = FakePlaybackEngine()
    let playlist = AudioPlaylistManager()
    let selection = VisualizerSelection()
    let usage = VisualizerUsageManager()
    let snapshotter = VisualizerSnapshotter()
    let model: MusicPlayerViewModel

    init() {
      model = withDependencies { [engine, playlist, selection, usage, snapshotter] in
        $0.continuousClock = ImmediateClock()
        $0.playbackEngine = engine
        $0.nowPlayingControls = FakeNowPlayingControls()
        $0[AudioPlaylistManager.self] = playlist
        $0[VisualizerSelection.self] = selection
        $0[VisualizerUsageManager.self] = usage
        $0[VisualizerSnapshotter.self] = snapshotter
      } operation: {
        withDependencies {
          $0[PlaybackController.self] = PlaybackController()
        } operation: {
          MusicPlayerViewModel(audioSources: .songs("A", "B"), startingIndex: 1)
        }
      }
    }

    @Test func appearingStartsPlaybackAtTheStartingIndex() async {
      model.onAppear()
      await waitUntil { engine.isPlaying }

      #expect(model.currentAudioSource?.title == "B")
      #expect(model.playback.isPlayerOnScreen)
      #expect(engine.playedTitles == ["B"])

      model.onDisappear()
      #expect(!model.playback.isPlayerOnScreen)
    }

    @Test func selectingANewVisualizerRecordsTheSelection() {
      model.visualizerSelected(.plasma)

      #expect(selection.current == .plasma)
      #expect(usage.ranking(for: .plasma).timesSelected == 1)
    }

    @Test func reselectingTheCurrentVisualizerIsNotCounted() {
      selection.current = .plasma

      model.visualizerSelected(.plasma)

      #expect(usage.ranking(for: .plasma).timesSelected == 0)
    }

    @Test func tappingTogglesTheControls() {
      model.visualizerTapped()
      #expect(model.prefersHiddenControls)

      model.controlsTapped()
      #expect(!model.prefersHiddenControls)
    }

    @Test func magicTapTogglesPlayback() async {
      model.onAppear()
      await waitUntil { engine.isPlaying }

      model.magicTapped()

      #expect(!engine.isPlaying)
    }

    @Test func dismissingThePlaybackErrorClearsIt() async {
      engine.failsToPlay = true
      model.onAppear()
      await waitUntil { model.playback.failedPlaying }

      model.playingErrorOkayTapped()

      #expect(!model.playback.failedPlaying)
      #expect(model.playback.playingError == nil)
    }

    @Test func failedScreenshotShowsNoToast() async {
      snapshotter.captureOverride = { false }

      await model.screenshotButtonTapped()

      #expect(!model.showsScreenshotToast)
    }

    @Test func dismissingTheInitializationErrorClearsIt() {
      engine.failedToInitialize = true
      engine.initializationError = .unableToInitialize(underlying: CancellationError())

      model.initializationErrorOkayTapped()

      #expect(!engine.failedToInitialize)
      #expect(engine.initializationError == nil)
    }

    @Test func aSecondScreenshotKeepsTheToastForTwoSecondsFromThatPress() async {
      let clock = TestClock()
      var captures = 0
      snapshotter.captureOverride = {
        captures += 1
        return true
      }

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        let first = Task { await model.screenshotButtonTapped() }
        await waitUntil { model.showsScreenshotToast }
        await clock.advance(by: .seconds(1))

        let second = Task { await model.screenshotButtonTapped() }
        await waitUntil { captures == 2 }
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        await first.value
        #expect(model.showsScreenshotToast)

        await clock.advance(by: .seconds(1))
        await second.value
        #expect(!model.showsScreenshotToast)
      }
    }
  }
}
