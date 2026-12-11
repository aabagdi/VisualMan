//
//  HapticEngineLifecycleTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/4/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct HapticEngineLifecycleTests {
    private func lifecycle(wanting wantsEngine: Bool = true) -> HapticEngineLifecycle {
      var lifecycle = HapticEngineLifecycle(retryDelay: 1)
      lifecycle.wantsEngine = wantsEngine
      return lifecycle
    }

    @Test func startsOnlyOnceAtATime() {
      var lifecycle = lifecycle()
      let started = lifecycle.beginStart(at: 0)
      #expect(started)
      #expect(lifecycle.state == .starting)
      let startedAgain = lifecycle.beginStart(at: 0)
      #expect(!startedAgain)
    }

    @Test func aWantedEngineRunsOnceStarted() {
      var lifecycle = lifecycle()
      _ = lifecycle.beginStart(at: 0)
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .running)
      #expect(lifecycle.isRunning)
      let startedAgain = lifecycle.beginStart(at: 0)
      #expect(!startedAgain)
    }

    @Test func anEngineNoLongerWantedIsStoppedOnceStarted() {
      var lifecycle = lifecycle()
      _ = lifecycle.beginStart(at: 0)
      let stopped = lifecycle.halt()
      #expect(!stopped)
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .stop)
      #expect(lifecycle.state == .stopped)
    }

    @Test func aPrewarmPlaysSilenceAndStopsWhenNothingWantsTheEngine() {
      var lifecycle = lifecycle(wanting: false)
      lifecycle.requestPrewarm()
      _ = lifecycle.beginStart(at: 0)
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .prewarmAndStop)
      #expect(!lifecycle.isPrewarming)
      #expect(lifecycle.state == .stopped)
    }

    @Test func aPrewarmKeepsRunningWhenPlaybackWantsTheEngine() {
      var lifecycle = lifecycle()
      lifecycle.requestPrewarm()
      _ = lifecycle.beginStart(at: 0)
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .running)
      #expect(!lifecycle.isPrewarming)
    }

    @Test func aFailedStartWaitsForTheRetryDelay() {
      var lifecycle = lifecycle()
      _ = lifecycle.beginStart(at: 10)
      let outcome = lifecycle.finishStart(failed: true, at: 10)
      #expect(outcome == .failed)
      #expect(lifecycle.state == .stopped)
      let retriedEarly = lifecycle.beginStart(at: 10.5)
      #expect(!retriedEarly)
      let retried = lifecycle.beginStart(at: 11)
      #expect(retried)
    }

    @Test func aCompletionAfterTheEngineStoppedIsIgnored() {
      var lifecycle = lifecycle()
      _ = lifecycle.beginStart(at: 0)
      lifecycle.markStopped()
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .ignored)
      #expect(lifecycle.state == .stopped)
    }

    @Test func haltStopsOnlyARunningEngine() {
      var lifecycle = lifecycle()
      let stoppedIdle = lifecycle.halt()
      #expect(!stoppedIdle)
      #expect(!lifecycle.wantsEngine)

      lifecycle.wantsEngine = true
      _ = lifecycle.beginStart(at: 0)
      _ = lifecycle.finishStart(failed: false, at: 0)
      let stoppedRunning = lifecycle.halt()
      #expect(stoppedRunning)
      #expect(lifecycle.state == .stopped)
      #expect(!lifecycle.wantsEngine)
    }

    @Test func aFailureWhileRunningStopsAndDelaysTheRestart() {
      var lifecycle = lifecycle()
      _ = lifecycle.beginStart(at: 0)
      _ = lifecycle.finishStart(failed: false, at: 0)
      lifecycle.markFailed(at: 5)

      #expect(lifecycle.state == .stopped)
      let retriedEarly = lifecycle.beginStart(at: 5.5)
      #expect(!retriedEarly)
      let retried = lifecycle.beginStart(at: 6)
      #expect(retried)
    }

    @Test func anIgnoredAnswerLeavesThePrewarmForTheNextStart() {
      var lifecycle = lifecycle(wanting: false)
      lifecycle.requestPrewarm()
      _ = lifecycle.beginStart(at: 0)
      lifecycle.markStopped()
      let ignored = lifecycle.finishStart(failed: false, at: 0)
      #expect(ignored == .ignored)
      #expect(lifecycle.isPrewarming)

      _ = lifecycle.beginStart(at: 0)
      let outcome = lifecycle.finishStart(failed: false, at: 0)
      #expect(outcome == .prewarmAndStop)
      #expect(!lifecycle.isPrewarming)
    }
  }
}
