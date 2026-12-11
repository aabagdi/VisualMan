//
//  DependencyKeys.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/14/26.
//

import Dependencies

extension AudioEngineManager: DependencyKey {
  static var liveValue: AudioEngineManager { AudioEngineManager() }
}

extension LockScreenControlManager: DependencyKey {
  static var liveValue: LockScreenControlManager { LockScreenControlManager() }
}

extension AudioPlaylistManager: DependencyKey {
  static var liveValue: AudioPlaylistManager { AudioPlaylistManager() }
  static var testValue: AudioPlaylistManager { AudioPlaylistManager() }
}

extension PlaybackController: DependencyKey {
  static var liveValue: PlaybackController { PlaybackController() }
}

extension MusicLibraryAccessManager: DependencyKey {
  static var liveValue: MusicLibraryAccessManager { MusicLibraryAccessManager() }
}

extension HapticsManager: DependencyKey {
  static var liveValue: HapticsManager { HapticsManager() }
}

extension AccessibilityManager: DependencyKey {
  static var liveValue: AccessibilityManager { AccessibilityManager() }
}

extension VisualizerQualityManager: DependencyKey {
  static var liveValue: VisualizerQualityManager { VisualizerQualityManager() }
  static var testValue: VisualizerQualityManager { VisualizerQualityManager() }
}

extension ExternalDisplayManager: DependencyKey {
  static var liveValue: ExternalDisplayManager { ExternalDisplayManager() }
}

extension VisualizerSelection: DependencyKey {
  static var liveValue: VisualizerSelection { VisualizerSelection() }
  static var testValue: VisualizerSelection { VisualizerSelection() }
}

extension VisualizerUsageManager: DependencyKey {
  static var liveValue: VisualizerUsageManager { VisualizerUsageManager() }
  static var testValue: VisualizerUsageManager { VisualizerUsageManager() }
}

extension VisualizerRendererCache: DependencyKey {
  static var liveValue: VisualizerRendererCache { VisualizerRendererCache() }
  static var testValue: VisualizerRendererCache { VisualizerRendererCache() }
}

extension VisualizerSnapshotter: DependencyKey {
  static var liveValue: VisualizerSnapshotter { VisualizerSnapshotter() }
  static var testValue: VisualizerSnapshotter { VisualizerSnapshotter() }
}

extension VisualizerRecorder: DependencyKey {
  static var liveValue: VisualizerRecorder { VisualizerRecorder() }
  static var testValue: VisualizerRecorder { VisualizerRecorder(observesAppEvents: false) }
}

extension RecordingNotice: DependencyKey {
  static var liveValue: RecordingNotice { RecordingNotice() }
  static var testValue: RecordingNotice { RecordingNotice() }
}

enum PlaybackEngineKey: DependencyKey {
  static var liveValue: any PlaybackEngine {
    @Dependency(AudioEngineManager.self) var audioManager
    return audioManager
  }
}

enum NowPlayingControlsKey: DependencyKey {
  static var liveValue: any NowPlayingControls {
    @Dependency(LockScreenControlManager.self) var lockScreen
    return lockScreen
  }
}

extension DependencyValues {
  nonisolated var playbackEngine: any PlaybackEngine {
    get { self[PlaybackEngineKey.self] }
    set { self[PlaybackEngineKey.self] = newValue }
  }

  nonisolated var nowPlayingControls: any NowPlayingControls {
    get { self[NowPlayingControlsKey.self] }
    set { self[NowPlayingControlsKey.self] = newValue }
  }
}
