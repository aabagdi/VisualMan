//
//  FramePacer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/15/26.
//

import QuartzCore
import os

nonisolated final class FramePacer: Sendable {
  static let rates = [120, 80, 60]
  static let startRate = 80
  static let window = 60
  static let stepDownLoad = 0.99
  static let stepUpLoad = 0.95
  static let blockedDrawableLoad = 0.5
  static let offGridPeriod = 0.9

  struct TickStats {
    static let shortSpacing: CFTimeInterval = 0.0104
    static let slowWait: CFTimeInterval = 0.002

    var count = 0
    var short = 0
    var skipped = 0
    var slowWaits = 0
    var longestWait: CFTimeInterval = 0
    var first: CFTimeInterval = 0
    var last: CFTimeInterval = 0

    var meanSpacing: CFTimeInterval {
      count > 1 ? (last - first) / Double(count - 1) : 0
    }

    mutating func note(_ timestamp: CFTimeInterval) {
      if count == 0 {
        first = timestamp
      } else if timestamp - last < Self.shortSpacing {
        short += 1
      }
      last = timestamp
      count += 1
    }

    mutating func noteWait(_ wait: CFTimeInterval) {
      if wait > Self.slowWait { slowWaits += 1 }
      longestWait = max(longestWait, wait)
    }
  }

  private struct State {
    var lastCompletion: CFTimeInterval = 0
    var costs: [CFTimeInterval] = []
    var skipsNextFrame = false
    var drawableWait: CFTimeInterval = 0
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  var lastDrawableWait: CFTimeInterval {
    state.withLock { $0.drawableWait }
  }

  func acquireDrawable<Drawable>(skipsAfterWait limit: CFTimeInterval?, _ acquire: () -> Drawable?) -> Drawable? {
    let start = CACurrentMediaTime()
    let drawable = acquire()
    let waited = CACurrentMediaTime() - start
    state.withLock { state in
      state.drawableWait = waited
      state.skipsNextFrame = limit.map { waited > $0 } ?? false
    }
    return drawable
  }

  func takeFrameSkip() -> Bool {
    state.withLock { state in
      defer { state.skipsNextFrame = false }
      return state.skipsNextFrame
    }
  }

  func frameCompleted(submitted: CFTimeInterval) {
    let now = CACurrentMediaTime()
    state.withLock { state in
      state.costs.append(now - max(submitted, state.lastCompletion))
      state.lastCompletion = now
    }
  }

  func takeFrameCost() -> CFTimeInterval? {
    state.withLock { state in
      guard state.costs.count >= Self.window else { return nil }
      state.costs.sort()
      let median = state.costs[state.costs.count / 2]
      state.costs.removeAll(keepingCapacity: true)
      return median
    }
  }

  func reset() {
    state.withLock { $0 = State() }
  }

  nonisolated struct Governor {
    static let overloadedWindows = 2
    static let probeLoad = 1.1
    static let firstProbeWait = 4
    static let longestProbeWait = 64
    static let provenWindows = 4

    private(set) var rate: Int
    private(set) var isSettling = true
    private(set) var isProbing = false
    private var raised = false
    private var overloaded = 0
    private var calm = 0
    private var proven = 0
    private var probeWait = Governor.firstProbeWait
    private var regridWait = 1

    private var isSettlingUp: Bool { raised && isSettling }

    var allowsFrameSkip: Bool { !isSettlingUp }

    init(rate: Int) {
      self.rate = rate
    }

    mutating func restart() {
      isSettling = true
      raised = false
      overloaded = 0
      calm = 0
    }

    mutating func update(cost: CFTimeInterval, displayPeriod: CFTimeInterval, isOffGrid: Bool) -> Int {
      if isOffGrid, !isSettlingUp, let lower = FramePacer.rates.first(where: { $0 < rate }) {
        return regrid(to: lower)
      }
      guard !isSettling else {
        isSettling = false
        return rate
      }
      guard cost <= displayPeriod * FramePacer.stepDownLoad else { return stepDown(cost: cost) }
      overloaded = 0
      if isProbing {
        proven += 1
        if proven >= Self.provenWindows {
          isProbing = false
          probeWait = Self.firstProbeWait
          regridWait = 1
        }
      }
      return stepUp(cost: cost)
    }

    private mutating func stepDown(cost: CFTimeInterval) -> Int {
      overloaded += 1
      calm = 0
      guard overloaded >= (isProbing ? 1 : Self.overloadedWindows) else { return rate }
      let lower = FramePacer.rates.filter { $0 < rate }
      guard let next = lower.first(where: { cost <= FramePacer.stepDownLoad / Double($0) }) ?? lower.last else {
        return rate
      }
      if isProbing { probeWait = min(max(probeWait * 2, Self.firstProbeWait), Self.longestProbeWait) }
      return move(to: next, probing: false)
    }

    private mutating func regrid(to lower: Int) -> Int {
      probeWait = regridWait
      regridWait = min(regridWait * 2, Self.longestProbeWait)
      return move(to: lower, probing: false)
    }

    private mutating func stepUp(cost: CFTimeInterval) -> Int {
      guard let higher = FramePacer.rates.last(where: { $0 > rate }) else { return rate }
      let probes = higher <= FramePacer.startRate
      guard cost < (probes ? Self.probeLoad : FramePacer.stepUpLoad) / Double(higher) else {
        calm = 0
        return rate
      }
      calm += 1
      guard calm >= (probes ? probeWait : 1) else { return rate }
      return move(to: higher, probing: probes)
    }

    private mutating func move(to next: Int, probing: Bool) -> Int {
      raised = next > rate
      rate = next
      isSettling = true
      isProbing = probing
      overloaded = 0
      calm = 0
      proven = 0
      return rate
    }
  }
}
