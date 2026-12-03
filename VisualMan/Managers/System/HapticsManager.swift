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
    static let seekLeadIn: TimeInterval = 1
    static let curvePointLimit = 16
    static let strengthRange: ClosedRange<Double> = 0.2...1.8
    nonisolated static let defaultStrength: Double = 1
    static let strengthSnapDistance: Double = 0.05
  }

  private enum EngineState {
    case stopped
    case starting
    case running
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

  @ObservationIgnored private var engineState = EngineState.stopped
  @ObservationIgnored private var wantsEngine = false
  @ObservationIgnored private var isPrewarming = false
  @ObservationIgnored private var engineRetryTime: TimeInterval = 0
  @ObservationIgnored var track: BassHapticTrack?
  @ObservationIgnored var analysisStream: BassHapticStream?
  @ObservationIgnored var isSurveyComplete = false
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
    analysisTarget = 0
    analysisRetryTime = 0
    startAnalysis()
    if isEnabled {
      wantsEngine = true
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
    wantsEngine = true
    if engineState != .running {
      startEngine(at: now)
    }
    guard let track else { return }

    if nextAnalysisRequest() != nil {
      startAnalysis(at: now)
    }
    guard engineState == .running else { return }

    if let lastTick,
       abs(songNow - (lastTick.position + now - lastTick.time)) > Constants.discontinuityTolerance {
      cancelScheduledPlayers()
    }
    lastTick = (songNow, now)
    scheduledPlayers.removeAll { $0.endTime < now }

    let earliestStart = songNow + Constants.startLead
    if let scheduledThrough, scheduledThrough < earliestStart {
      cancelScheduledPlayers()
    }

    if scheduledThrough == nil {
      outputLatency = AVAudioSession.sharedInstance().outputLatency
    }
    let chunkStart = scheduledThrough ?? earliestStart
    guard chunkStart - songNow < Constants.scheduleAhead,
          let coveredEnd = track.coveredEnd(at: chunkStart) else { return }

    let chunkEnd = min(chunkStart + Constants.chunkDuration, coveredEnd)
    var pulses = track.pulses(startingIn: chunkStart ..< chunkEnd).map { $0.rated(against: track.reference) }
    if scheduledThrough == nil, let resumed = track.pulse(activeAt: chunkStart)?.resumed(
      at: chunkStart,
      keepingTransientWithin: Constants.lateTransientTolerance
    ) {
      pulses.insert(resumed.rated(against: track.reference), at: 0)
    }
    scheduledThrough = chunkEnd
    guard !pulses.isEmpty else { return }

    do {
      try schedule(pulses, from: chunkStart, after: chunkStart - songNow + outputLatency, on: engine, now: now)
    } catch {
      logger.error("Failed to schedule haptics: \(error.localizedDescription)")
      handleEngineStopped()
      engineRetryTime = now + Constants.engineRetryDelay
    }
  }

  func prewarm() {
    guard isEnabled, engine != nil else { return }
    isPrewarming = true
    startEngine(at: AVAudioTime.seconds(forHostTime: mach_absolute_time()))
  }

  func halt() {
    wantsEngine = false
    cancelScheduledPlayers()
    guard engineState == .running else { return }
    engineState = .stopped
    engine?.stop(completionHandler: nil)
  }

  private func schedule(
    _ pulses: [BassPulse],
    from chunkStart: TimeInterval,
    after delay: TimeInterval,
    on engine: CHHapticEngine,
    now: TimeInterval
  ) throws {
    var sustains: [CHHapticEvent] = []
    var curves: [CHHapticParameterCurve] = []
    var transients: [CHHapticEvent] = []
    var patternDuration: TimeInterval = 0
    let gain = Float(max(strength, 1))

    for pulse in pulses {
      let offset = pulse.start - chunkStart
      sustains.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(min(strength, 1))),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: pulse.sharpness)
          ],
          relativeTime: offset,
          duration: pulse.duration
        )
      )
      curves.append(contentsOf: pulse.intensityCurves(at: offset, gain: gain, pointLimit: Constants.curvePointLimit))
      if let transient = pulse.transient {
        transients.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(
                parameterID: .hapticIntensity,
                value: min(transient.intensity * Float(strength), 1)
              ),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: transient.sharpness)
            ],
            relativeTime: offset
          )
        )
      }
      patternDuration = max(patternDuration, offset + pulse.duration)
    }

    let startTime = engine.currentTime + delay
    let endTime = now + delay + patternDuration + Constants.playerLinger

    let sustainPlayer = try engine.makePlayer(with: CHHapticPattern(events: sustains, parameterCurves: curves))
    try sustainPlayer.start(atTime: startTime)
    scheduledPlayers.append(ScheduledPlayer(player: sustainPlayer, endTime: endTime))

    guard !transients.isEmpty else { return }
    let transientPlayer = try engine.makePlayer(with: CHHapticPattern(events: transients, parameters: []))
    try transientPlayer.start(atTime: startTime)
    scheduledPlayers.append(ScheduledPlayer(player: transientPlayer, endTime: endTime))
  }
}

private extension HapticsManager {
  func startEngine(at now: TimeInterval) {
    guard let engine, engineState == .stopped, now >= engineRetryTime else { return }
    engineState = .starting
    engine.start { @Sendable [weak self] error in
      Task { @MainActor in
        self?.handleEngineStarted(error: error)
      }
    }
  }

  func handleEngineStarted(error: (any Error)?) {
    guard engineState == .starting else { return }
    let wasPrewarming = isPrewarming
    isPrewarming = false

    if let error {
      logger.error("Failed to start haptic engine: \(error.localizedDescription)")
      engineState = .stopped
      engineRetryTime = AVAudioTime.seconds(forHostTime: mach_absolute_time()) + Constants.engineRetryDelay
    } else if wantsEngine {
      engineState = .running
    } else {
      if wasPrewarming {
        playSilentTransient()
      }
      engineState = .stopped
      engine?.stop(completionHandler: nil)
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

  func handleEngineStopped() {
    engineState = .stopped
    scheduledPlayers.removeAll()
    scheduledThrough = nil
    lastTick = nil
  }

  func handleRouteChange() {
    outputLatency = AVAudioSession.sharedInstance().outputLatency
    cancelScheduledPlayers()
  }

  func cancelScheduledPlayers() {
    for scheduled in scheduledPlayers {
      try? scheduled.player.cancel()
    }
    scheduledPlayers.removeAll()
    scheduledThrough = nil
    lastTick = nil
  }
}
