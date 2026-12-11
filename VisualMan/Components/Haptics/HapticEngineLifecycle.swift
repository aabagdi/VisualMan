//
//  HapticEngineLifecycle.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/4/26.
//

import Foundation

struct HapticEngineLifecycle {
  enum State {
    case stopped
    case starting
    case running
  }

  enum StartOutcome: Equatable {
    case ignored
    case failed
    case running
    case stop
    case prewarmAndStop
  }

  let retryDelay: TimeInterval
  var wantsEngine = false
  private(set) var state = State.stopped
  private(set) var isPrewarming = false
  private(set) var retryTime: TimeInterval = 0

  var isRunning: Bool { state == .running }

  mutating func requestPrewarm() {
    isPrewarming = true
  }

  mutating func beginStart(at now: TimeInterval) -> Bool {
    guard state == .stopped, now >= retryTime else { return false }
    state = .starting
    return true
  }

  mutating func finishStart(failed: Bool, at now: TimeInterval) -> StartOutcome {
    guard state == .starting else { return .ignored }
    let wasPrewarming = isPrewarming
    isPrewarming = false

    if failed {
      markFailed(at: now)
      return .failed
    }
    if wantsEngine {
      state = .running
      return .running
    }
    state = .stopped
    return wasPrewarming ? .prewarmAndStop : .stop
  }

  mutating func halt() -> Bool {
    wantsEngine = false
    guard state == .running else { return false }
    state = .stopped
    return true
  }

  mutating func markStopped() {
    state = .stopped
  }

  mutating func markFailed(at now: TimeInterval) {
    state = .stopped
    retryTime = now + retryDelay
  }
}
