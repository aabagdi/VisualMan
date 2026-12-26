//
//  TiltTrackerTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Testing
import UIKit
import simd
@testable import VisualMan

@MainActor
private final class FakeTiltSource: TiltMotionSource {
  var isAvailable = true
  var rotationRate: SIMD3<Float>?
  var gravity: SIMD3<Float>?
  var startIntervals: [TimeInterval] = []
  var stops = 0

  func start(updateInterval: TimeInterval) { startIntervals.append(updateInterval) }
  func stop() { stops += 1 }
}

extension BaseSuite {
  @Suite struct TiltTrackerTests {
    @MainActor @Test func trackerStaysOffWithoutDeviceMotion() {
      let source = FakeTiltSource()
      source.isAvailable = false
      source.rotationRate = SIMD3(0, 1, 0)
      let tracker = TiltTracker(source: source)
      tracker.start()
      #expect(!tracker.isRunning && source.startIntervals.isEmpty)
      #expect(tracker.update(seconds: 0.1, orientation: .portrait) == .zero)
    }

    @MainActor @Test func trackerStartsAndStopsItsSourceOnce() {
      let source = FakeTiltSource()
      let tracker = TiltTracker(source: source)
      tracker.stop()
      tracker.start()
      tracker.start()
      #expect(tracker.isRunning && source.startIntervals == [TiltTracker.updateInterval])
      tracker.stop()
      tracker.stop()
      #expect(!tracker.isRunning && source.stops == 1)
    }

    @MainActor @Test func trackerIntegratesTheRotationRateIntoScreenTilt() {
      let source = FakeTiltSource()
      let tracker = TiltTracker(source: source)
      tracker.start()
      #expect(tracker.update(seconds: 1.0 / 60.0, orientation: .portrait) == .zero)

      source.rotationRate = SIMD3(0, 0.6, 0)
      var tilt = SIMD2<Float>.zero
      for _ in 0..<30 {
        tilt = tracker.update(seconds: 1.0 / 60.0, orientation: .portrait)
      }
      #expect(abs(tilt.x + sin(0.3)) < 0.03 && abs(tilt.y) < 1e-4)
    }

    @MainActor @Test func turnReportsTheSpinAndWhichScreenEdgeIsLowest() {
      let source = FakeTiltSource()
      source.rotationRate = SIMD3(0.2, 0.3, -1.5)
      source.gravity = SIMD3(0, -1, 0)
      let tracker = TiltTracker(source: source)
      #expect(tracker.turn(orientation: .portrait) == DeviceTurn())
      tracker.start()
      #expect(tracker.turn(orientation: .portrait) == DeviceTurn(rate: -1.5, down: SIMD2(0, 1)))
      source.gravity = SIMD3(1, 0, 0)
      #expect(tracker.turn(orientation: .portrait).down == SIMD2(1, 0))
      #expect(tracker.turn(orientation: .landscapeLeft).down == SIMD2(0, 1))
      source.gravity = SIMD3(-1, 0, 0)
      #expect(tracker.turn(orientation: .landscapeRight).down == SIMD2(0, 1))
      tracker.stop()
      #expect(tracker.turn(orientation: .portrait) == DeviceTurn())
    }

    @MainActor @Test func repeatedSampleTurnsTheEyeByRateTimesElapsedTime() {
      let coarse = FakeTiltSource()
      let fine = FakeTiltSource()
      coarse.rotationRate = SIMD3(0, 0.6, 0)
      fine.rotationRate = SIMD3(0, 0.6, 0)
      let coarseTracker = TiltTracker(source: coarse)
      let fineTracker = TiltTracker(source: fine)
      coarseTracker.start()
      fineTracker.start()
      _ = coarseTracker.update(seconds: 0, orientation: .portrait)
      _ = fineTracker.update(seconds: 0, orientation: .portrait)
      var coarseTilt = SIMD2<Float>.zero
      var fineTilt = SIMD2<Float>.zero
      for _ in 0..<30 {
        coarseTilt = coarseTracker.update(seconds: 1.0 / 60.0, orientation: .portrait)
        _ = fineTracker.update(seconds: 1.0 / 120.0, orientation: .portrait)
        fineTilt = fineTracker.update(seconds: 1.0 / 120.0, orientation: .portrait)
      }
      #expect(abs(coarseTilt.x - fineTilt.x) < 0.005)
    }

    @MainActor @Test func stoppingRecentresTheEye() {
      let source = FakeTiltSource()
      source.rotationRate = SIMD3(0, 0.6, 0)
      let tracker = TiltTracker(source: source)
      tracker.start()
      for _ in 0..<30 { _ = tracker.update(seconds: 1.0 / 60.0, orientation: .portrait) }
      tracker.stop()
      source.rotationRate = .zero
      tracker.start()
      #expect(simd_length(tracker.update(seconds: 1.0 / 60.0, orientation: .portrait)) < 1e-4)
    }

    @MainActor @Test func firstStepAfterAStartIgnoresTheStaleFrameTime() {
      let source = FakeTiltSource()
      source.rotationRate = SIMD3(0, 2, 0)
      let tracker = TiltTracker(source: source)
      tracker.start()
      #expect(tracker.update(seconds: 0.1, orientation: .portrait) == .zero)
      #expect(tracker.update(seconds: 0.1, orientation: .portrait).x < -0.1)
    }

    @MainActor @Test func settlingStopsTheSourceAndEasesTheTiltToRest() {
      let source = FakeTiltSource()
      source.rotationRate = SIMD3(0, 0.6, 0)
      let tracker = TiltTracker(source: source)
      tracker.start()
      for _ in 0..<31 { _ = tracker.update(seconds: 1.0 / 60.0, orientation: .portrait) }

      let first = tracker.settle(seconds: 1.0 / 60.0, orientation: .portrait)
      #expect(!tracker.isRunning && source.stops == 1 && !tracker.isSettled)
      #expect(first.x < -0.2 && first.x > -0.3)

      var tilt = first
      for _ in 0..<120 { tilt = tracker.settle(seconds: 1.0 / 60.0, orientation: .portrait) }
      #expect(tilt == .zero && tracker.isSettled && source.stops == 1)
    }

    @MainActor @Test func resumingMidSettleContinuesFromTheEasedTilt() {
      let source = FakeTiltSource()
      source.rotationRate = SIMD3(0, 0.6, 0)
      let tracker = TiltTracker(source: source)
      tracker.start()
      for _ in 0..<31 { _ = tracker.update(seconds: 1.0 / 60.0, orientation: .portrait) }
      let eased = tracker.settle(seconds: 0.1, orientation: .portrait)

      source.rotationRate = .zero
      tracker.start()
      let resumed = tracker.update(seconds: 0.1, orientation: .portrait)
      #expect(abs(resumed.x - eased.x) < 1e-5 && source.startIntervals.count == 2)
    }

    private func turned(about axis: SIMD3<Float>, radians: Float, steps: Int = 60) -> SIMD3<Float> {
      var eye = TiltTracker.restEye
      let seconds: Float = 0.5 / Float(steps)
      for _ in 0..<steps {
        eye = TiltTracker.advance(eye: eye, rotationRate: axis * (radians / 0.5), seconds: seconds)
      }
      return eye
    }

    @Test func turningTheRightEdgeAwayPutsTheEyeOnTheLeft() {
      let eye = turned(about: SIMD3(0, 1, 0), radians: 0.3)
      #expect(abs(eye.x + sin(0.3)) < 0.03)
      #expect(abs(eye.y) < 1e-4)
    }

    @Test func tippingTheTopAwayPutsTheEyeBelowInPortrait() {
      let eye = turned(about: SIMD3(-1, 0, 0), radians: 0.3)
      let tilt = TiltTracker.screenTilt(eye: eye, orientation: .portrait)
      #expect(abs(tilt.y - sin(0.3)) < 0.03)
      #expect(abs(tilt.x) < 1e-4)
    }

    @Test func eyeStaysUnitLengthAndDriftsBackToRest() {
      var eye = turned(about: SIMD3(0, 1, 0), radians: 0.4)
      #expect(abs(simd_length(eye) - 1) < 1e-4)
      for _ in 0..<3600 {
        eye = TiltTracker.advance(eye: eye, rotationRate: .zero, seconds: 1.0 / 60.0)
      }
      #expect(simd_length(SIMD2(eye.x, eye.y)) < 0.01)
    }

    @Test func aLongerMemoryHoldsTheTilt() {
      let start = turned(about: SIMD3(0, 1, 0), radians: 0.4)
      var brief = start
      var lasting = start
      for _ in 0..<600 {
        brief = TiltTracker.advance(eye: brief, rotationRate: .zero, seconds: 1.0 / 60.0)
        lasting = TiltTracker.advance(eye: lasting, rotationRate: .zero, seconds: 1.0 / 60.0, memorySeconds: 30)
      }
      #expect(abs(brief.x) < abs(start.x) * 0.45)
      #expect(abs(lasting.x) > abs(start.x) * 0.65)
    }

    @Test func screenAxesFollowTheInterfaceOrientation() {
      let eye = SIMD3<Float>(0.2, 0.1, 0.97)
      #expect(TiltTracker.screenTilt(eye: eye, orientation: .portrait) == SIMD2(0.2, -0.1))
      #expect(TiltTracker.screenTilt(eye: eye, orientation: .portraitUpsideDown) == SIMD2(-0.2, 0.1))
      #expect(TiltTracker.screenTilt(eye: eye, orientation: .landscapeRight) == SIMD2(-0.1, -0.2))
      #expect(TiltTracker.screenTilt(eye: eye, orientation: .landscapeLeft) == SIMD2(0.1, 0.2))
    }

    @Test func tiltIsCapped() {
      let tilt = TiltTracker.screenTilt(eye: SIMD3(0.9, 0.3, 0.3), orientation: .portrait)
      #expect(abs(simd_length(tilt) - TiltTracker.maxTilt) < 1e-5)
    }
  }
}
