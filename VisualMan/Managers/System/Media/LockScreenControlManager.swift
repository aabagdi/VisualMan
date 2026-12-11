//
//  LockScreenControlManager.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/2/25.
//

import MediaPlayer
import Dependencies

@MainActor
final class LockScreenControlManager: NowPlayingControls {
  @Dependency(AudioEngineManager.self) private var audioManager
  private let placeholder = UIImage(resource: .artPlaceholder)
  
  var onPlay: (() -> Void)?
  var onPause: (() -> Void)?
  var onPlayPause: (() -> Void)?
  var onNext: (() -> Void)?
  var onPrevious: (() -> Void)?

  private var commandTargets: [Any] = []

  init() {
    setupRemoteTransportControls()
  }

  isolated deinit {
    cleanup()
  }

  private func setupRemoteTransportControls() {
    let commandCenter = MPRemoteCommandCenter.shared()

    commandCenter.playCommand.isEnabled = true
    commandCenter.pauseCommand.isEnabled = true
    commandCenter.togglePlayPauseCommand.isEnabled = true
    commandCenter.previousTrackCommand.isEnabled = true
    commandCenter.nextTrackCommand.isEnabled = true
    commandCenter.changePlaybackPositionCommand.isEnabled = true

    commandTargets.append(commandCenter.playCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.onPlay?() }
      return .success
    })

    commandTargets.append(commandCenter.pauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.onPause?() }
      return .success
    })

    commandTargets.append(commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.onPlayPause?() }
      return .success
    })

    commandTargets.append(commandCenter.nextTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.onNext?() }
      return .success
    })

    commandTargets.append(commandCenter.previousTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.onPrevious?() }
      return .success
    })

    commandTargets.append(commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      let position = positionEvent.positionTime
      Task { @MainActor in self?.seek(to: position) }
      return .success
    })
  }
  
  private func seek(to time: TimeInterval) {
    audioManager.seek(to: time)
  }
  
  func updateTrackInfo(title: String?,
                       artist: String?,
                       albumArt: UIImage?,
                       duration: TimeInterval) {
    let artwork: UIImage = albumArt ?? placeholder
    
    var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
    nowPlayingInfo[MPMediaItemPropertyTitle] = title ?? "Unknown"
    nowPlayingInfo[MPMediaItemPropertyArtist] = artist ?? "Unknown"
    nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = duration
    nowPlayingInfo[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { @Sendable _ in
      artwork
    }
    
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
  }
  
  func updatePlaybackPosition(currentTime: TimeInterval, isPlaying: Bool) {
    var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
    nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
    nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
    
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
  }
  
  func activate() {
    if commandTargets.isEmpty {
      setupRemoteTransportControls()
    } else {
      let commandCenter = MPRemoteCommandCenter.shared()
      commandCenter.playCommand.isEnabled = true
      commandCenter.pauseCommand.isEnabled = true
      commandCenter.togglePlayPauseCommand.isEnabled = true
      commandCenter.previousTrackCommand.isEnabled = true
      commandCenter.nextTrackCommand.isEnabled = true
      commandCenter.changePlaybackPositionCommand.isEnabled = true
    }
  }
  
  func cleanup() {
    let commandCenter = MPRemoteCommandCenter.shared()
    for target in commandTargets {
      commandCenter.playCommand.removeTarget(target)
      commandCenter.pauseCommand.removeTarget(target)
      commandCenter.togglePlayPauseCommand.removeTarget(target)
      commandCenter.previousTrackCommand.removeTarget(target)
      commandCenter.nextTrackCommand.removeTarget(target)
      commandCenter.changePlaybackPositionCommand.removeTarget(target)
    }
    commandTargets.removeAll()

    commandCenter.playCommand.isEnabled = false
    commandCenter.pauseCommand.isEnabled = false
    commandCenter.togglePlayPauseCommand.isEnabled = false
    commandCenter.previousTrackCommand.isEnabled = false
    commandCenter.nextTrackCommand.isEnabled = false
    commandCenter.changePlaybackPositionCommand.isEnabled = false

    onPlay = nil
    onPause = nil
    onPlayPause = nil
    onNext = nil
    onPrevious = nil

    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }
}
