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
    let recorder = VisualizerRecorder(observesAppEvents: false)
    let notice = RecordingNotice()
    let model: MusicPlayerViewModel

    init() {
      model = Self.makeModel(engine: engine, playlist: playlist, selection: selection, usage: usage,
                             snapshotter: snapshotter, recorder: recorder, notice: notice)
    }

    @Test func appearingStartsPlaybackAtTheStartingIndex() async {
      model.onAppear()
      #expect(await waitUntil { engine.isPlaying })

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
      #expect(await waitUntil { engine.isPlaying })

      model.magicTapped()

      #expect(!engine.isPlaying)
    }

    @Test func dismissingThePlaybackErrorClearsIt() async {
      engine.failsToPlay = true
      model.onAppear()
      #expect(await waitUntil { model.playback.failedPlaying })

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
        #expect(await waitUntil { model.showsScreenshotToast })
        await clock.advance(by: .seconds(1))

        let second = Task { await model.screenshotButtonTapped() }
        #expect(await waitUntil { captures == 2 })
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        await first.value
        #expect(model.showsScreenshotToast)

        await clock.advance(by: .seconds(1))
        await second.value
        #expect(!model.showsScreenshotToast)
      }
    }

    @Test func recordingThatCannotStartShowsTheCouldNotStartToast() async {
      let clock = TestClock()
      recorder.startOverride = { false }

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        let tap = Task { await model.recordButtonTapped() }
        #expect(await waitUntil { model.recordingToast == .couldNotStart })
        #expect(!recorder.isRecording)

        await clock.advance(by: .seconds(2))
        await tap.value
        #expect(model.recordingToast == nil)
      }
    }

    @Test func startingARecordingShowsNoToast() async {
      recorder.startOverride = { true }

      await model.recordButtonTapped()

      #expect(recorder.isRecording)
      #expect(model.recordingToast == nil)
    }

    @Test(arguments: [(RecordingStopResult.saved, RecordingToast.saved), (.failed, .failed),
                      (.savingLate, .stillSaving)])
    func stoppingARecordingShowsWhetherItWasSaved(result: RecordingStopResult, toast: RecordingToast) async {
      let clock = TestClock()
      recorder.startOverride = { true }
      recorder.stopOverride = { result }

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        await model.recordButtonTapped()
        #expect(recorder.isRecording)

        let stop = Task { await model.recordButtonTapped() }
        #expect(await waitUntil { model.recordingToast == toast })
        #expect(!recorder.isRecording)

        await clock.advance(by: .seconds(2))
        await stop.value
        #expect(model.recordingToast == nil)
      }
    }

    @Test func anAutomaticStopShowsTheRecordingToast() async {
      let clock = TestClock()

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        model.onAppear()
        recorder.automaticStopHandler?(.failed)
        #expect(await waitUntil { model.recordingToast == .failed })

        await clock.advance(by: .seconds(2))
        #expect(await waitUntil { model.recordingToast == nil })
        model.onDisappear()
      }
    }

    @Test func aSecondRecordingToastStaysForTwoSecondsFromItsOwnStart() async {
      let clock = TestClock()
      var canStart = true
      recorder.startOverride = { canStart }
      recorder.stopOverride = { .saved }

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        await model.recordButtonTapped()
        let stop = Task { await model.recordButtonTapped() }
        #expect(await waitUntil { model.recordingToast == .saved })
        await clock.advance(by: .seconds(1))

        canStart = false
        let failedStart = Task { await model.recordButtonTapped() }
        #expect(await waitUntil { model.recordingToast == .couldNotStart })
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        await stop.value
        #expect(model.recordingToast == .couldNotStart)

        await clock.advance(by: .seconds(1))
        await failedStart.value
        #expect(model.recordingToast == nil)
      }
    }

    @Test(arguments: [(true, RecordingToast.saved), (false, .failed)])
    func disappearingStopsARecordingAndShowsTheResultOutsideThePlayer(saved: Bool, toast: RecordingToast) async {
      let clock = TestClock()
      var stops = 0
      recorder.startOverride = { true }
      recorder.stopOverride = {
        stops += 1
        return saved ? .saved : .failed
      }

      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        await model.recordButtonTapped()
        #expect(recorder.isRecording)

        model.onDisappear()

        #expect(await waitUntil { notice.toast == toast })
        #expect(stops == 1)
        #expect(!recorder.isRecording)
        #expect(model.recordingToast == nil)

        await clock.advance(by: .seconds(2))
        #expect(await waitUntil { notice.toast == nil })
      }
    }
  }
}

extension BaseSuite.MusicPlayerViewModelTests {
  @Test func aLateSaveShowsItsResultInThePlayerWhileItIsOnScreen() async {
    let clock = TestClock()

    await withDependencies {
      $0.continuousClock = clock
    } operation: {
      model.onAppear()
      recorder.lateSaveHandler?(true)
      #expect(await waitUntil { model.recordingToast == .saved })
      #expect(notice.toast == nil)

      await clock.advance(by: .seconds(2))
      #expect(await waitUntil { model.recordingToast == nil })
      model.onDisappear()
    }
  }

  @Test func aLateSaveShowsItsResultOutsideThePlayerOnceItHasDisappeared() async {
    let clock = TestClock()

    await withDependencies {
      $0.continuousClock = clock
    } operation: {
      model.onAppear()
      model.onDisappear()
      recorder.lateSaveHandler?(false)
      #expect(await waitUntil { notice.toast == .failed })
      #expect(model.recordingToast == nil)

      await clock.advance(by: .seconds(2))
      #expect(await waitUntil { notice.toast == nil })
    }
  }

  @Test func aLateSaveStillShowsItsResultAfterThePlayerIsReleased() async {
    let clock = TestClock()

    await withDependencies {
      $0.continuousClock = clock
    } operation: {
      var released: MusicPlayerViewModel? = Self.makeModel(
        engine: engine, playlist: playlist, selection: selection, usage: usage,
        snapshotter: snapshotter, recorder: recorder, notice: notice)
      weak let weakModel = released
      released?.onAppear()
      released?.onDisappear()
      released = nil
      #expect(weakModel == nil)

      recorder.lateSaveHandler?(true)
      #expect(await waitUntil { notice.toast == .saved })
      #expect(model.recordingToast == nil)

      await clock.advance(by: .seconds(2))
      #expect(await waitUntil { notice.toast == nil })
    }
  }
}

extension BaseSuite.MusicPlayerViewModelTests {
  fileprivate static func makeModel(engine: FakePlaybackEngine, playlist: AudioPlaylistManager,
                                    selection: VisualizerSelection, usage: VisualizerUsageManager,
                                    snapshotter: VisualizerSnapshotter, recorder: VisualizerRecorder,
                                    notice: RecordingNotice) -> MusicPlayerViewModel {
    withDependencies { [engine, playlist, selection, usage, snapshotter, recorder, notice] in
      $0.continuousClock = ImmediateClock()
      $0.playbackEngine = engine
      $0.nowPlayingControls = FakeNowPlayingControls()
      $0[AudioPlaylistManager.self] = playlist
      $0[VisualizerSelection.self] = selection
      $0[VisualizerUsageManager.self] = usage
      $0[VisualizerSnapshotter.self] = snapshotter
      $0[VisualizerRecorder.self] = recorder
      $0[RecordingNotice.self] = notice
    } operation: {
      withDependencies {
        $0[PlaybackController.self] = PlaybackController()
      } operation: {
        MusicPlayerViewModel(audioSources: .songs("A", "B"), startingIndex: 1)
      }
    }
  }
}
