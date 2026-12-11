//
//  MusicPlayerViewModel.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Foundation
import Accessibility
import Dependencies
import os

@Observable
@MainActor
final class MusicPlayerViewModel {
  let audioSources: [any AudioSource]
  let startingIndex: Int

  var prefersHiddenControls = false
  var showsScreenshotToast = false
  var recordingToast: RecordingToast?

  @ObservationIgnored private var screenshotToastGeneration = 0
  @ObservationIgnored private var recordingToastGeneration = 0
  @ObservationIgnored private var isOnScreen = false

  @ObservationIgnored @Dependency(AudioEngineManager.self) var audioManager
  @ObservationIgnored @Dependency(\.playbackEngine) private var engine
  @ObservationIgnored @Dependency(AudioPlaylistManager.self) var playlistManager
  @ObservationIgnored @Dependency(PlaybackController.self) var playback
  @ObservationIgnored @Dependency(VisualizerSelection.self) var visualizerSelection
  @ObservationIgnored @Dependency(VisualizerRendererCache.self) private var rendererCache
  @ObservationIgnored @Dependency(VisualizerSnapshotter.self) var snapshotter
  @ObservationIgnored @Dependency(VisualizerRecorder.self) var recorder
  @ObservationIgnored @Dependency(RecordingNotice.self) private var recordingNotice
  @ObservationIgnored @Dependency(VisualizerUsageManager.self) private var usageManager
  @ObservationIgnored @Dependency(\.continuousClock) private var clock

  init(audioSources: [any AudioSource], startingIndex: Int) {
    self.audioSources = audioSources
    self.startingIndex = startingIndex
  }

  var currentAudioSource: (any AudioSource)? {
    playlistManager.currentAudioSource
  }

  func onAppear() {
    isOnScreen = true
    recorder.automaticStopHandler = { [weak self] result in
      Task { await self?.showRecordingToast(result.toast) }
    }
    recorder.lateSaveHandler = { [weak self, recordingNotice] saved in
      Task {
        let toast: RecordingToast = saved ? .saved : .failed
        if let self, self.isOnScreen {
          await self.showRecordingToast(toast)
        } else {
          await recordingNotice.show(toast)
        }
      }
    }
    playback.playerAppeared()
    playback.start(audioSources: audioSources, startingIndex: startingIndex)
  }

  func onDisappear() {
    playback.playerDisappeared()
    isOnScreen = false
    if recorder.isRecording {
      Task { [recorder, recordingNotice] in
        await recordingNotice.show(await recorder.stop().toast)
      }
    }
  }

  func task() async {
    let preWarmState = pointsOfInterest.beginInterval("Pre-Warm Renderers")
    await rendererCache.preWarm()
    pointsOfInterest.endInterval("Pre-Warm Renderers", preWarmState)
    seedPaletteForCurrentSong()
  }

  func currentSongChanged() {
    seedPaletteForCurrentSong()
  }

  func visualizerTapped() {
    prefersHiddenControls.toggle()
  }

  func controlsTapped() {
    prefersHiddenControls.toggle()
  }

  func magicTapped() {
    playback.togglePlayback()
  }

  func visualizerSelected(_ type: VMVisualizer) {
    pointsOfInterest.emitEvent("Visualizer Selected", "\(String(describing: type), privacy: .public)")
    if type != visualizerSelection.current {
      usageManager.recordSelection(type)
      OpenVisualizerIntent.donate(type)
    }
    visualizerSelection.current = type
  }

  func playingErrorOkayTapped() {
    playback.failedPlaying = false
    playback.playingError = nil
  }

  func initializationErrorOkayTapped() {
    engine.failedToInitialize = false
    engine.initializationError = nil
  }

  func screenshotButtonTapped() async {
    guard await snapshotter.capture() else { return }

    var announcement = AttributedString(localized: "Screenshot Saved")
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()

    screenshotToastGeneration += 1
    let generation = screenshotToastGeneration
    showsScreenshotToast = true
    try? await clock.sleep(for: .seconds(2))
    if generation == screenshotToastGeneration {
      showsScreenshotToast = false
    }
  }

  func recordButtonTapped() async {
    if recorder.isRecording {
      await showRecordingToast(await recorder.stop().toast)
    } else if recorder.start() {
      var announcement = AttributedString(localized: "Recording Started")
      announcement.accessibilitySpeechAnnouncementPriority = .high
      AccessibilityNotification.Announcement(announcement).post()
    } else {
      await showRecordingToast(.couldNotStart)
    }
  }

  private func showRecordingToast(_ toast: RecordingToast) async {
    toast.announce()

    recordingToastGeneration += 1
    let generation = recordingToastGeneration
    recordingToast = toast
    try? await clock.sleep(for: .seconds(2))
    if generation == recordingToastGeneration {
      recordingToast = nil
    }
  }

  #if !targetEnvironment(simulator)
  func clearCanvasButtonTapped() {
    rendererCache.renderer(AbstractExpressionismRenderer.self)?.reset()
  }

  private func seedPaletteForCurrentSong() {
    guard let renderer = rendererCache.renderer(AbstractExpressionismRenderer.self),
          let source = playlistManager.currentAudioSource else { return }
    let key = [source.title, source.artist, source.getPlaybackURL()?.lastPathComponent]
      .compactMap { $0 }
      .joined(separator: "|")
    renderer.beginSong(key: key)
  }
  #else
  private func seedPaletteForCurrentSong() {}
  #endif
}
