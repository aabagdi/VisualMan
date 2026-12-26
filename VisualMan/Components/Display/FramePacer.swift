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
  static let offGridTicks = 24
  static let offGridWindowShare = 0.5

  private struct State {
    var lastCompletion: CFTimeInterval = 0
    var costs: [CFTimeInterval] = []
    var computeCost: CFTimeInterval = 0
    var skipsNextFrame = false
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  func acquireDrawable<Drawable>(skipsAfterWait limit: CFTimeInterval?, _ acquire: () -> Drawable?) -> Drawable? {
    let start = CACurrentMediaTime()
    let drawable = acquire()
    let waited = CACurrentMediaTime() - start
    state.withLock { state in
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

  func computeCompleted(submitted: CFTimeInterval) {
    let now = CACurrentMediaTime()
    state.withLock { state in
      state.computeCost += max(now - max(submitted, state.lastCompletion), 0)
      state.lastCompletion = max(now, state.lastCompletion)
    }
  }

  func frameCompleted(submitted: CFTimeInterval) {
    let now = CACurrentMediaTime()
    state.withLock { state in
      state.costs.append(state.computeCost + max(now - max(submitted, state.lastCompletion), 0))
      state.computeCost = 0
      state.lastCompletion = max(now, state.lastCompletion)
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
    private let startRate: Int
    private(set) var isSettling = true
    private(set) var isProbing = false
    private var raised = false
    private var overloaded = 0
    private var calm = 0
    private var proven = 0
    private var probeWait = Governor.firstProbeWait
    private var regridWait = 1
    private var offGridTicks = 0
    private var windowTicks = 0
    private var windowOffGridTicks = 0

    private var isSettlingUp: Bool { raised && isSettling }

    var allowsFrameSkip: Bool { !isSettlingUp }

    init(startRate: Int) {
      self.init(rate: startRate, startRate: startRate)
    }

    init(rate: Int, startRate: Int = FramePacer.startRate) {
      self.rate = rate
      self.startRate = startRate
    }

    mutating func restart() {
      self = Governor(rate: rate, startRate: startRate)
    }

    mutating func tick(isOffGrid: Bool) -> Int {
      windowTicks += 1
      guard isOffGrid else {
        offGridTicks = 0
        return rate
      }
      offGridTicks += 1
      windowOffGridTicks += 1
      guard offGridTicks >= FramePacer.offGridTicks,
            let lower = FramePacer.rates.first(where: { $0 < rate }) else { return rate }
      return regrid(to: lower)
    }

    mutating func update(cost: CFTimeInterval, displayPeriod: CFTimeInterval) -> Int {
      let offGridShare = windowTicks > 0 ? Double(windowOffGridTicks) / Double(windowTicks) : 0
      windowTicks = 0
      windowOffGridTicks = 0
      if offGridShare >= FramePacer.offGridWindowShare, let lower = FramePacer.rates.first(where: { $0 < rate }) {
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
      let probes = higher <= startRate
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
      offGridTicks = 0
      windowTicks = 0
      windowOffGridTicks = 0
      return rate
    }
  }
}
