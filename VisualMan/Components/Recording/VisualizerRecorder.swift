//
//  VisualizerRecorder.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

import AVFoundation
import Dependencies
import Foundation
import Metal
import Observation
import Photos
import Sharing
import UIKit
import os

@MainActor
@Observable
final class VisualizerRecorder {
  private(set) var isRecording = false

  @ObservationIgnored @Dependency(VisualizerSnapshotter.self) private var snapshotter
  @ObservationIgnored @Dependency(AudioEngineManager.self) private var audioManager
  @ObservationIgnored @Shared(.visualizerRecordingFormat) private var format
  @ObservationIgnored private var lifecycle: AppLifecycleObserver?
  @ObservationIgnored private var stopObservers: [any NSObjectProtocol] = []
  @ObservationIgnored private var recoveryObserver: (any NSObjectProtocol)?
  @ObservationIgnored private var hasStartedRecovery = false
  @ObservationIgnored var automaticStopHandler: (@MainActor (RecordingStopResult) -> Void)?
  @ObservationIgnored var lateSaveHandler: (@MainActor (Bool) -> Void)?
  @ObservationIgnored var lateSaves: [URL: Task<Void, Never>] = [:]
  #if DEBUG
  @ObservationIgnored var startOverride: (@MainActor () -> Bool)?
  @ObservationIgnored var stopOverride: (@MainActor () async -> RecordingStopResult)?
  #endif

  #if !targetEnvironment(simulator)
  @ObservationIgnored @Dependency(VisualizerRendererCache.self) private var rendererCache
  @ObservationIgnored private(set) var session: VisualizerRecordingSession?
  @ObservationIgnored private var viewCaptureStream: DisplayLinkStream?
  @ObservationIgnored private var viewCaptureTask: Task<Void, Never>?
  #endif

  init(observesAppEvents: Bool = true) {
    guard observesAppEvents else { return }
    lifecycle = AppLifecycleObserver(
      onBackground: { [weak self] in self?.stopAutomatically() },
      onForeground: {})
    let center = NotificationCenter.default
    stopObservers = [
      center.addObserver(forName: AVAudioSession.interruptionNotification,
                         object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] notification in
        let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
          .flatMap(AVAudioSession.InterruptionType.init) == .began
        MainActor.assumeIsolated {
          if began { self?.stopAutomatically() }
        }
      },
      center.addObserver(forName: UIApplication.willTerminateNotification, object: nil,
                         queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.stopForTermination() }
      },
    ]
    let launched = Date()
    if UIApplication.shared.applicationState == .active {
      startRecovery(createdBefore: launched)
    } else {
      recoveryObserver = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                            queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.startRecovery(createdBefore: launched) }
      }
    }
  }

  private func startRecovery(createdBefore launched: Date) {
    if let recoveryObserver {
      NotificationCenter.default.removeObserver(recoveryObserver)
      self.recoveryObserver = nil
    }
    guard !hasStartedRecovery else { return }
    hasStartedRecovery = true
    Task.detached(priority: .utility) {
      await Self.recoverInterruptedRecordings(createdBefore: launched)
    }
  }

  isolated deinit {
    stopObservers.forEach { NotificationCenter.default.removeObserver($0) }
    if let recoveryObserver { NotificationCenter.default.removeObserver(recoveryObserver) }
  }

  nonisolated static var recordingsDirectory: URL {
    URL.applicationSupportDirectory.appending(path: "Recordings", directoryHint: .isDirectory)
  }

  func start() -> Bool {
    #if DEBUG
    if let startOverride {
      guard !isRecording, startOverride() else { return false }
      isRecording = true
      return true
    }
    #endif
    #if targetEnvironment(simulator)
    return false
    #else
    guard session == nil, let view = snapshotter.captureView,
          view.bounds.width > 0, view.bounds.height > 0,
          let device = rendererCache.getOrCreateDevice(),
          let frameEncoder = RecordingFrameEncoder(device: device, isHDR: format.isHDR) else { return false }
    let scale = view.window?.windowScene?.screen.scale ?? view.traitCollection.displayScale
    let width = Int((view.bounds.width * scale).rounded()) & ~1
    let height = Int((view.bounds.height * scale).rounded()) & ~1
    try? FileManager.default.createDirectory(at: Self.recordingsDirectory, withIntermediateDirectories: true)
    let url = Self.recordingsDirectory.appending(path: "VisualMan Recording \(UUID().uuidString).mov")

    let writer: VisualizerVideoWriter
    do {
      writer = try VisualizerVideoWriter(url: url, width: width, height: height, format: format,
                                         audioFormat: audioManager.recordingAudioFormat)
    } catch {
      recordingLogger.error("Could not start recording: \(error.localizedDescription, privacy: .public)")
      return false
    }

    let session = VisualizerRecordingSession(writer: writer, frameEncoder: frameEncoder)
    self.session = session
    audioManager.recordingAudioSink.withLock {
      $0 = { buffer, when in
        guard when.isHostTimeValid else { return }
        writer.appendAudio(buffer, hostTime: when.hostTime)
      }
    }
    startViewCapture(session)
    isRecording = true
    recordingLogger.info("""
      Recording \(width)×\(height) \(self.format.rawValue, privacy: .public), \
      audio \(writer.hasAudio ? "on" : "off", privacy: .public)
      """)
    return true
    #endif
  }

  func stop() async -> RecordingStopResult {
    #if DEBUG
    if let stopOverride {
      guard isRecording else { return .failed }
      isRecording = false
      return await stopOverride()
    }
    #endif
    #if targetEnvironment(simulator)
    return .failed
    #else
    guard let session = detachSession() else { return .failed }
    let url = session.writer.url
    let writer = session.writer
    let finishing = Task.detached { await writer.finish() }
    switch await Self.value(of: finishing, within: Self.finishTimeout) {
    case let finished?:
      let saved = finished ? await Self.saveToPhotos(url) : await Self.saveFragments(of: url)
      if saved { try? FileManager.default.removeItem(at: url) }
      return saved ? .saved : .failed
    case nil:
      recordingLogger.info("Writer did not finish in time; saving the written fragments")
      guard await Self.saveFragments(of: url) else {
        saveLate(finishing, url: url)
        return .savingLate
      }
      let abandoned = url.appendingPathExtension(Self.abandonedExtension)
      try? FileManager.default.moveItem(at: url, to: abandoned)
      Task.detached {
        _ = await finishing.value
        try? FileManager.default.removeItem(at: abandoned)
      }
      return .saved
    }
    #endif
  }

  #if !targetEnvironment(simulator)
  private func detachSession() -> VisualizerRecordingSession? {
    guard let session else { return nil }
    self.session = nil
    isRecording = false
    audioManager.recordingAudioSink.withLock { $0 = nil }
    viewCaptureTask?.cancel()
    viewCaptureTask = nil
    viewCaptureStream?.stop()
    viewCaptureStream = nil
    return session
  }
  #endif

  private func stopForTermination() {
    #if !targetEnvironment(simulator)
    guard let session = detachSession() else { return }
    let url = session.writer.url
    let finished = DispatchSemaphore(value: 0)
    let completed = OSAllocatedUnfairLock(initialState: false)
    session.writer.finish { success in
      completed.withLock { $0 = success }
      finished.signal()
    }
    guard finished.wait(timeout: .now() + Self.terminationFinishTimeout) == .success,
          completed.withLock({ $0 }) else {
      recordingLogger.info("Recording left for recovery at termination")
      return
    }
    let saved = DispatchSemaphore(value: 0)
    PHPhotoLibrary.shared().performChanges({
      PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
    }, completionHandler: { success, error in
      if success {
        try? FileManager.default.removeItem(at: url)
      } else if let error {
        recordingLogger.error("Could not save at termination: \(error.localizedDescription, privacy: .public)")
      }
      saved.signal()
    })
    _ = saved.wait(timeout: .now() + Self.terminationSaveTimeout)
    #endif
  }

  private static let terminationFinishTimeout: Double = 2.5
  private static let terminationSaveTimeout: Double = 2
  private static let finishTimeout: Double = 4
  nonisolated private static let abandonedExtension = "saved"

  func recordShaderFrame(_ shader: StitchableShader, audio: SmoothedAudio) {
    #if !targetEnvironment(simulator)
    guard let session, let view = snapshotter.captureView else { return }
    session.encodeShaderFrame(.stitchable(shader), audio: audio, viewSize: view.bounds.size)
    #endif
  }

  func recordBarsFrame(levels: borrowing [32 of Float]) {
    #if !targetEnvironment(simulator)
    guard let session, let view = snapshotter.captureView else { return }
    var values = [Float]()
    values.reserveCapacity(levels.count)
    for index in levels.indices { values.append(levels[index]) }
    session.encodeShaderFrame(.bars, audio: SmoothedAudio(), payload: RecordingShaderPayload(data: values),
                              viewSize: view.bounds.size)
    #endif
  }

  func recordOscilloscopeFrame(waveform: [Float], trail: [Float], colors: [SIMD4<Float>]) {
    #if !targetEnvironment(simulator)
    guard let session, let view = snapshotter.captureView else { return }
    session.encodeShaderFrame(.oscilloscope, audio: SmoothedAudio(),
                              payload: RecordingShaderPayload(colors: colors, data: waveform + trail),
                              viewSize: view.bounds.size)
    #endif
  }

  #if !targetEnvironment(simulator)
  func recordExternalFrame(pixelFormat: MTLPixelFormat, width: Int, height: Int,
                           render: (any MTLTexture, any MTLSharedEvent, UInt64) -> Bool) {
    session?.encodeExternalFrame(pixelFormat: pixelFormat, width: width, height: height, render: render)
  }
  #endif

  private func stopAutomatically() {
    guard isRecording else { return }
    let application = UIApplication.shared
    let taskID = application.beginBackgroundTask(withName: "Finish Recording", expirationHandler: nil)
    Task {
      let result = await stop()
      automaticStopHandler?(result)
      application.endBackgroundTask(taskID)
    }
  }

  #if !targetEnvironment(simulator)
  private func startViewCapture(_ session: VisualizerRecordingSession) {
    let stream = DisplayLinkStream()
    viewCaptureStream = stream
    let frames = stream.frames
    viewCaptureTask = Task { [weak self] in
      for await _ in frames {
        guard let self else { return }
        session.captureViewFrame(snapshotter.captureView)
      }
    }
  }
  #endif
}
