//
//  HapticsManager.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import AVFoundation
import CoreHaptics
import os
import Sharing

@Observable
@MainActor
final class HapticsManager {
  enum Constants {
    static let chunkDuration: TimeInterval = 1.0
    static let scheduleAhead: TimeInterval = 0.75
    static let startLead: TimeInterval = 0.05
    static let discontinuityTolerance: TimeInterval = 0.04
    static let lateTransientTolerance: TimeInterval = 0.06
    static let playerLinger: TimeInterval = 0.5
    static let engineRetryDelay: TimeInterval = 1.0
    static let analysisRetryDelay: TimeInterval = 5.0
    static let analysisLookAhead: TimeInterval = 10
    static let surveyLookAhead: TimeInterval = 3
    static let surveyLead = 4
    static let seekLeadIn: TimeInterval = 1
    static let curvePointLimit = 16
    static let strengthRange: ClosedRange<Double> = 0.2...1.8
    nonisolated static let defaultStrength: Double = 1
    static let strengthSnapDistance: Double = 0.05
  }

  private struct ScheduledPlayer {
    let player: any CHHapticPatternPlayer
    let endTime: TimeInterval
  }

  @ObservationIgnored @Shared(.hapticsEnabled) private var storedIsEnabled
  @ObservationIgnored @Shared(.hapticsStrength) private var storedStrength

  var isEnabled: Bool {
    get { storedIsEnabled }
    set {
      $storedIsEnabled.withLock { $0 = newValue }
      if newValue {
        startAnalysis()
      } else {
        halt()
        stopAnalysis()
      }
    }
  }

  var strength: Double {
    get { min(max(storedStrength, Constants.strengthRange.lowerBound), Constants.strengthRange.upperBound) }
    set {
      let oldValue = strength
      $storedStrength.withLock { $0 = newValue }
      if strength != oldValue {
        cancelScheduledPlayers()
      }
    }
  }

  var isSupported: Bool { engine != nil }

  var isActive: Bool {
    get { isSupported && isEnabled }
    set { isEnabled = newValue }
  }

  @ObservationIgnored let logger = Logger(subsystem: "com.VisualMan", category: "HapticsManager")
  @ObservationIgnored let engine: CHHapticEngine?

  @ObservationIgnored var lifecycle = HapticEngineLifecycle(retryDelay: Constants.engineRetryDelay)
  @ObservationIgnored var track: BassHapticTrack?
  @ObservationIgnored var analysisStream: BassHapticStream?
  @ObservationIgnored var isSurveyComplete = false
  @ObservationIgnored var surveyedSnippets = 0
  @ObservationIgnored var analysisTarget: TimeInterval = 0
  @ObservationIgnored var analysisRetryTime: TimeInterval = 0
  @ObservationIgnored var analysisTask: Task<Void, Never>?
  @ObservationIgnored var analysisWake: AsyncStream<Void>.Continuation?
  @ObservationIgnored private var scheduledPlayers: [ScheduledPlayer] = []
  @ObservationIgnored var scheduledThrough: TimeInterval?
  @ObservationIgnored private var lastTick: (position: TimeInterval, time: TimeInterval)?
  @ObservationIgnored private var outputLatency: TimeInterval = 0
  @ObservationIgnored private var routeChangeObserver: (any NSObjectProtocol)?

  init() {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
          let engine = try? CHHapticEngine(audioSession: .sharedInstance()) else {
      engine = nil
      return
    }
    self.engine = engine

    engine.playsHapticsOnly = true
    engine.stoppedHandler = { @Sendable [weak self] _ in
      Task { @MainActor in
        self?.handleEngineStopped()
      }
    }
    engine.resetHandler = { @Sendable [weak self] in
      Task { @MainActor in
        self?.handleEngineStopped()
      }
    }

    routeChangeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.handleRouteChange()
      }
    }
  }

  isolated deinit {
    stopAnalysis()
    if let routeChangeObserver {
      NotificationCenter.default.removeObserver(routeChangeObserver)
    }
  }

  func loadTrack(at url: URL) {
    stopAnalysis()
    cancelScheduledPlayers()
    track = BassHapticTrack()
    analysisStream = BassHapticStream(url: url)
    isSurveyComplete = false
    surveyedSnippets = 0
    analysisTarget = 0
    analysisRetryTime = 0
    startAnalysis()
    if isEnabled {
      lifecycle.wantsEngine = true
      startEngine(at: AVAudioTime.seconds(forHostTime: mach_absolute_time()))
    }
  }

  func resync(at position: TimeInterval) {
    cancelScheduledPlayers()
    analysisTarget = position
    startAnalysis()
  }

  func advance(to position: TimeInterval, hostTime: UInt64) {
    let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
    let songNow = position + now - AVAudioTime.seconds(forHostTime: hostTime)
    analysisTarget = songNow
    guard isEnabled, let engine else { return }
    lifecycle.wantsEngine = true
    if !lifecycle.isRunning {
      startEngine(at: now)
    }
    guard track != nil else { return }

    if nextAnalysisRequest() != nil {
      startAnalysis(at: now)
    }
    guard lifecycle.isRunning else { return }
    scheduleNextChunk(songNow: songNow, now: now) { chunk, chunkStart, delay in
      try schedule(chunk.pulses, from: chunkStart, after: delay, on: engine, now: now)
    }
  }

  func prewarm() {
    guard isEnabled, engine != nil else { return }
    lifecycle.requestPrewarm()
    startEngine(at: AVAudioTime.seconds(forHostTime: mach_absolute_time()))
  }

  func halt() {
    let shouldStop = lifecycle.halt()
    cancelScheduledPlayers()
    guard shouldStop else { return }
    engine?.stop(completionHandler: nil)
  }

  private func schedule(
    _ pulses: [BassPulse],
    from chunkStart: TimeInterval,
    after delay: TimeInterval,
    on engine: CHHapticEngine,
    now: TimeInterval
  ) throws {
    let parts = HapticPatternParts(
      pulses: pulses,
      from: chunkStart,
      strength: strength,
      pointLimit: Constants.curvePointLimit
    )
    let startTime = engine.currentTime + delay
    let endTime = now + delay + parts.duration + Constants.playerLinger

    let sustainPlayer = try engine.makePlayer(with: parts.sustainPattern())
    try sustainPlayer.start(atTime: startTime)
    scheduledPlayers.append(ScheduledPlayer(player: sustainPlayer, endTime: endTime))

    guard let transientPattern = try parts.transientPattern() else { return }
    let transientPlayer = try engine.makePlayer(with: transientPattern)
    try transientPlayer.start(atTime: startTime)
    scheduledPlayers.append(ScheduledPlayer(player: transientPlayer, endTime: endTime))
  }
}

private extension HapticsManager {
  func startEngine(at now: TimeInterval) {
    guard let engine, lifecycle.beginStart(at: now) else { return }
    engine.start { @Sendable [weak self] error in
      Task { @MainActor in
        self?.handleEngineStarted(error: error)
      }
    }
  }

  func playSilentTransient() {
    guard let engine else { return }
    let event = CHHapticEvent(
      eventType: .hapticTransient,
      parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 0)],
      relativeTime: 0
    )
    do {
      try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: [])).start(atTime: CHHapticTimeImmediate)
    } catch {
      logger.error("Failed to prewarm haptics: \(error.localizedDescription)")
    }
  }
}

extension HapticsManager {
  func handleEngineStarted(error: (any Error)?) {
    let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
    switch lifecycle.finishStart(failed: error != nil, at: now) {
    case .failed:
      logger.error("Failed to start haptic engine: \(error?.localizedDescription ?? "")")
    case .prewarmAndStop:
      playSilentTransient()
      engine?.stop(completionHandler: nil)
    case .stop:
      engine?.stop(completionHandler: nil)
    case .ignored, .running:
      break
    }
  }

  func handleRouteChange() {
    outputLatency = AVAudioSession.sharedInstance().outputLatency
    cancelScheduledPlayers()
  }

  func scheduleNextChunk(
    songNow: TimeInterval,
    now: TimeInterval,
    using scheduler: (BassHapticTrack.Chunk, TimeInterval, TimeInterval) throws -> Void
  ) {
    if let lastTick,
       abs(songNow - (lastTick.position + now - lastTick.time)) > Constants.discontinuityTolerance {
      cancelScheduledPlayers()
    }
    lastTick = (songNow, now)
    scheduledPlayers.removeAll { $0.endTime < now }
    track?.pruneQueued(endedBy: songNow)

    let earliestStart = songNow + Constants.startLead
    if let scheduledThrough, scheduledThrough < earliestStart {
      cancelScheduledPlayers()
    }

    if scheduledThrough == nil {
      outputLatency = AVAudioSession.sharedInstance().outputLatency
    }
    let chunkStart = scheduledThrough ?? earliestStart
    guard let track, chunkStart - songNow < Constants.scheduleAhead,
          let coveredEnd = track.coveredEnd(at: chunkStart) else { return }

    let chunkEnd = min(chunkStart + Constants.chunkDuration, coveredEnd)
    let chunk = track.chunk(
      startingIn: chunkStart ..< chunkEnd,
      resumingActive: scheduledThrough == nil,
      keepingTransientWithin: Constants.lateTransientTolerance
    )
    scheduledThrough = chunkEnd
    guard !chunk.pulses.isEmpty else { return }

    do {
      try scheduler(chunk, chunkStart, chunkStart - songNow + outputLatency)
      self.track?.markQueued(chunk.sources)
    } catch {
      logger.error("Failed to schedule haptics: \(error.localizedDescription)")
      handleEngineStopped()
      lifecycle.markFailed(at: now)
    }
  }

  func handleEngineStopped() {
    lifecycle.markStopped()
    scheduledPlayers.removeAll()
    scheduledThrough = nil
    track?.clearQueued()
    lastTick = nil
  }

  func cancelScheduledPlayers() {
    for scheduled in scheduledPlayers {
      try? scheduled.player.cancel()
    }
    scheduledPlayers.removeAll()
    scheduledThrough = nil
    track?.clearQueued()
    lastTick = nil
  }
}
