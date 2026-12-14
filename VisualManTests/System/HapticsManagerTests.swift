//
//  HapticsManagerTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/4/26.
//

import CoreHaptics
import Foundation
import Testing
@testable import VisualMan

private struct SchedulingFailed: Error {}

@MainActor
private func managerWithQueuedPulse() -> HapticsManager {
  let manager = HapticsManager()
  var track = BassHapticTrack()
  track.markQueued([1 ..< 2])
  manager.track = track
  manager.scheduledThrough = 2
  return manager
}

private func pulse(at start: TimeInterval, duration: TimeInterval = 0.25, knock: Bool = false) -> BassPulse {
  BassPulse(
    start: start,
    duration: duration,
    sharpness: 0.2,
    transient: knock ? BassPulse.Transient(attack: 0.5, peak: 0.8, sharpness: 0.5) : nil,
    envelope: [
      BassPulse.Point(time: 0, intensity: 0),
      BassPulse.Point(time: duration / 2, intensity: 0.8),
      BassPulse.Point(time: duration, intensity: 0),
    ],
    reference: 1
  )
}

@MainActor
private func manager(with pulses: [BassPulse]) -> HapticsManager {
  let manager = HapticsManager()
  var track = BassHapticTrack()
  track.insert(pulses, covering: 0 ..< 10)
  manager.track = track
  return manager
}

private func waitFor(_ condition: () -> Bool) async {
  for _ in 0 ..< 300 where !condition() {
    try? await Task.sleep(for: .milliseconds(10))
  }
}

extension BaseSuite {
  @MainActor
  @Suite struct HapticsManagerSchedulingTests {
    @Test func aScheduledChunkMarksItsPulsesQueued() {
      let manager = manager(with: [pulse(at: 0.5), pulse(at: 2)])
      var scheduled: [BassHapticTrack.Chunk] = []
      manager.scheduleNextChunk(songNow: 0, now: 100) { chunk, _, _ in scheduled.append(chunk) }

      #expect(scheduled.map { $0.pulses.map(\.start) } == [[0.5]])
      #expect(manager.track?.isQueued(startingAt: 0.5) == true)
      #expect(manager.track?.isQueued(startingAt: 2) == false)
      let constants = HapticsManager.Constants.self
      #expect(manager.scheduledThrough == 0 + constants.startLead + constants.chunkDuration)
    }

    @Test func aResumedPulseIsQueuedUnderItsOwnStart() {
      let manager = manager(with: [pulse(at: 0, duration: 0.5)])
      var starts: [TimeInterval] = []
      manager.scheduleNextChunk(songNow: 0.125, now: 100) { chunk, chunkStart, _ in
        starts = chunk.pulses.map(\.start)
        #expect(chunkStart == 0.125 + HapticsManager.Constants.startLead)
      }

      #expect(starts == [0.125 + HapticsManager.Constants.startLead])
      #expect(manager.track?.isQueued(startingAt: 0) == true)
    }

    @Test func pulsesAreMarkedOnlyAfterTheScheduleSucceeds() {
      let manager = manager(with: [pulse(at: 0.5)])
      var queuedDuringSchedule: Bool?
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, _, _ in
        queuedDuringSchedule = manager.track?.isQueued(startingAt: 0.5)
      }
      #expect(queuedDuringSchedule == false)
      #expect(manager.track?.isQueued(startingAt: 0.5) == true)
    }

    @Test func aFailedScheduleQueuesNothing() {
      let manager = manager(with: [pulse(at: 0.5)])
      var queuedDuringSchedule: Bool?
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, _, _ in
        queuedDuringSchedule = manager.track?.isQueued(startingAt: 0.5)
        throw SchedulingFailed()
      }

      #expect(queuedDuringSchedule == false)
      #expect(manager.track?.isQueued(startingAt: 0.5) == false)
      #expect(manager.scheduledThrough == nil)
      #expect(manager.lifecycle.retryTime == 100 + HapticsManager.Constants.engineRetryDelay)
    }

    @Test func advanceRecordsTheAnalysisTargetEvenWhenDisabled() {
      let manager = manager(with: [])
      manager.isEnabled = false
      manager.advance(to: 3, hostTime: mach_absolute_time())

      #expect(abs(manager.analysisTarget - 3) < 0.05)
      #expect(!manager.lifecycle.wantsEngine)
      #expect(manager.scheduledThrough == nil)
    }

    @Test(.enabled(if: !CHHapticEngine.capabilitiesForHardware().supportsHaptics))
    func advanceWithoutAnEngineNeitherStartsNorSchedules() {
      let manager = manager(with: [pulse(at: 0.5)])
      manager.isEnabled = true
      manager.advance(to: 0, hostTime: mach_absolute_time())

      #expect(manager.engine == nil)
      #expect(!manager.lifecycle.wantsEngine)
      #expect(manager.lifecycle.state == .stopped)
      #expect(manager.scheduledThrough == nil)
    }

    @Test(.enabled(if: CHHapticEngine.capabilitiesForHardware().supportsHaptics))
    func advanceStartsTheEngineAndSchedulesOnItOnTheDevice() async {
      let manager = manager(with: [pulse(at: 0.5, knock: true)])
      manager.isEnabled = true
      manager.advance(to: 0, hostTime: mach_absolute_time())
      #expect(manager.lifecycle.wantsEngine)
      #expect(manager.lifecycle.state == .starting)
      #expect(manager.scheduledThrough == nil)

      await waitFor { manager.lifecycle.isRunning }
      #expect(manager.lifecycle.isRunning)

      manager.advance(to: 0, hostTime: mach_absolute_time())
      #expect(manager.track?.isQueued(startingAt: 0.5) == true)
      #expect(manager.scheduledThrough != nil)

      manager.halt()
      #expect(manager.lifecycle.state == .stopped)
      #expect(manager.track?.isQueued(startingAt: 0.5) == false)
    }

    @Test(.enabled(if: CHHapticEngine.capabilitiesForHardware().supportsHaptics))
    func aPrewarmStartsTheEngineAndStopsItAgainOnTheDevice() async {
      let manager = manager(with: [])
      manager.isEnabled = true
      manager.prewarm()
      #expect(manager.lifecycle.isPrewarming)
      #expect(manager.lifecycle.state == .starting)

      await waitFor { !manager.lifecycle.isPrewarming }
      #expect(!manager.lifecycle.isPrewarming)
      #expect(manager.lifecycle.state == .stopped)
      #expect(!manager.lifecycle.wantsEngine)
      #expect(manager.lifecycle.retryTime == 0)
    }

    @Test func aTickPrunesPulsesThatHaveEnded() {
      let manager = manager(with: [pulse(at: 0.5)])
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, _, _ in }
      manager.scheduleNextChunk(songNow: 0.8, now: 100.8) { _, _, _ in }
      #expect(manager.track?.isQueued(startingAt: 0.5) == false)
    }

    @Test func aBackwardJumpCancelsAndSchedulesAgainFromTheNewPosition() {
      let manager = manager(with: [pulse(at: 0.5)])
      var chunkStarts: [TimeInterval] = []
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, chunkStart, _ in chunkStarts.append(chunkStart) }
      manager.scheduleNextChunk(songNow: 0, now: 100.5) { _, chunkStart, _ in chunkStarts.append(chunkStart) }

      let lead = HapticsManager.Constants.startLead
      #expect(chunkStarts == [lead, lead])
    }

    @Test func fallingBehindTheScheduleCancelsAndResumesTheSoundingPulse() {
      let manager = manager(with: [pulse(at: 0.5, duration: 2)])
      var chunks: [(start: TimeInterval, pulses: [TimeInterval])] = []
      manager.scheduleNextChunk(songNow: 0, now: 100) { chunk, chunkStart, _ in
        chunks.append((chunkStart, chunk.pulses.map(\.start)))
      }
      manager.scheduleNextChunk(songNow: 2, now: 102) { chunk, chunkStart, _ in
        chunks.append((chunkStart, chunk.pulses.map(\.start)))
      }

      let lead = HapticsManager.Constants.startLead
      #expect(chunks.map(\.start) == [lead, 2 + lead])
      #expect(chunks.map(\.pulses) == [[0.5], [2 + lead]])
      #expect(manager.track?.isQueued(startingAt: 0.5) == true)
    }

    @Test func nothingIsScheduledBeyondTheLookAhead() {
      let manager = manager(with: [pulse(at: 0.5), pulse(at: 1.5)])
      var calls = 0
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, _, _ in calls += 1 }
      manager.scheduleNextChunk(songNow: 0.1, now: 100.1) { _, _, _ in calls += 1 }

      #expect(calls == 1)
      #expect(manager.track?.isQueued(startingAt: 1.5) == false)
    }

    @Test func nothingIsScheduledWithoutCoverage() {
      let manager = HapticsManager()
      manager.track = BassHapticTrack()
      var calls = 0
      manager.scheduleNextChunk(songNow: 0, now: 100) { _, _, _ in calls += 1 }

      #expect(calls == 0)
      #expect(manager.scheduledThrough == nil)
    }
  }

  @MainActor
  @Suite struct HapticsManagerTests {
    @Test func haltDropsTheWishForTheEngineAndTheQueue() {
      let manager = managerWithQueuedPulse()
      manager.lifecycle.wantsEngine = true
      manager.halt()
      #expect(!manager.lifecycle.wantsEngine)
      #expect(manager.track?.isQueued(startingAt: 1) == false)
    }

    @Test func cancellingTheScheduledPlayersClearsTheQueue() {
      let manager = managerWithQueuedPulse()
      manager.cancelScheduledPlayers()
      #expect(manager.track?.isQueued(startingAt: 1) == false)
      #expect(manager.scheduledThrough == nil)
    }

    @Test func aStoppedEngineClearsTheQueue() {
      let manager = managerWithQueuedPulse()
      manager.handleEngineStopped()
      #expect(manager.track?.isQueued(startingAt: 1) == false)
      #expect(manager.scheduledThrough == nil)
    }

    @Test func aFailedEngineStartWaitsBeforeRetrying() {
      let manager = HapticsManager()
      manager.lifecycle.wantsEngine = true
      _ = manager.lifecycle.beginStart(at: 0)
      manager.handleEngineStarted(error: SchedulingFailed())

      #expect(manager.lifecycle.state == .stopped)
      #expect(manager.lifecycle.retryTime > 0)
    }

    @Test func aWantedEngineRunsOnceItsStartAnswers() {
      let manager = HapticsManager()
      manager.lifecycle.wantsEngine = true
      _ = manager.lifecycle.beginStart(at: 0)
      manager.handleEngineStarted(error: nil)

      #expect(manager.lifecycle.isRunning)
      #expect(manager.lifecycle.retryTime == 0)
    }

    @Test func anEngineStartNothingWantsAnyMoreEndsStopped() {
      let manager = HapticsManager()
      _ = manager.lifecycle.beginStart(at: 0)
      manager.handleEngineStarted(error: nil)

      #expect(manager.lifecycle.state == .stopped)
      #expect(manager.lifecycle.retryTime == 0)
    }

    @Test func aPrewarmStartEndsStoppedWithThePrewarmDone() {
      let manager = HapticsManager()
      manager.lifecycle.requestPrewarm()
      _ = manager.lifecycle.beginStart(at: 0)
      manager.handleEngineStarted(error: nil)

      #expect(!manager.lifecycle.isPrewarming)
      #expect(manager.lifecycle.state == .stopped)
    }

    @Test func aStartAnswerAfterTheEngineStoppedChangesNothing() {
      let manager = HapticsManager()
      manager.lifecycle.wantsEngine = true
      _ = manager.lifecycle.beginStart(at: 0)
      manager.handleEngineStopped()
      manager.handleEngineStarted(error: SchedulingFailed())

      #expect(manager.lifecycle.state == .stopped)
      #expect(manager.lifecycle.retryTime == 0)
    }

    @Test func strengthIsClampedAndOnlyARealChangeClearsTheQueue() {
      let manager = HapticsManager()
      manager.strength = HapticsManager.Constants.strengthRange.upperBound
      var track = BassHapticTrack()
      track.markQueued([1 ..< 2])
      manager.track = track
      manager.scheduledThrough = 2

      manager.strength = 9
      #expect(manager.strength == HapticsManager.Constants.strengthRange.upperBound)
      #expect(manager.track?.isQueued(startingAt: 1) == true)

      manager.strength = 1
      #expect(manager.strength == 1)
      #expect(manager.track?.isQueued(startingAt: 1) == false)
      #expect(manager.scheduledThrough == nil)
    }

    @Test func activeNeedsBothAnEngineAndTheSetting() {
      let manager = HapticsManager()
      manager.isEnabled = true
      #expect(manager.isSupported == (manager.engine != nil))
      #expect(manager.isActive == manager.isSupported)

      manager.isActive = false
      #expect(!manager.isEnabled)
      #expect(!manager.isActive)
    }

    @Test func resyncClearsTheQueueAndMovesTheAnalysisTarget() {
      let manager = managerWithQueuedPulse()
      manager.resync(at: 4)
      #expect(manager.analysisTarget == 4)
      #expect(manager.track?.isQueued(startingAt: 1) == false)
      #expect(manager.scheduledThrough == nil)
    }

    @Test func aRouteChangeClearsTheQueue() {
      let manager = managerWithQueuedPulse()
      manager.handleRouteChange()
      #expect(manager.track?.isQueued(startingAt: 1) == false)
      #expect(manager.scheduledThrough == nil)
    }

    @Test func loadingATrackStartsFromAnEmptyTrack() {
      let manager = managerWithQueuedPulse()
      manager.isEnabled = false
      manager.isSurveyComplete = true
      manager.analysisTarget = 7
      manager.loadTrack(at: URL(filePath: "/nonexistent.m4a"))

      #expect(manager.track?.pulses.isEmpty == true)
      #expect(manager.track?.coveredEnd(at: 0) == nil)
      #expect(manager.analysisStream != nil)
      #expect(!manager.isSurveyComplete)
      #expect(manager.analysisTarget == 0)
      #expect(manager.scheduledThrough == nil)
      #expect(!manager.lifecycle.wantsEngine)
    }

    @Test func finishingTheSurveyDiscardsFromTheAnalysisTarget() {
      let manager = manager(with: [pulse(at: 0.5), pulse(at: 2), pulse(at: 5)])
      manager.analysisTarget = 3
      manager.finishSurvey()

      #expect(manager.isSurveyComplete)
      #expect(manager.track?.pulses.map(\.start) == [0.5, 2])
      #expect(manager.track?.coveredEnd(at: 2) == 3)
      #expect(manager.track?.coveredEnd(at: 3) == nil)
    }

    @Test func finishingTheSurveyKeepsWhatIsAlreadyScheduled() {
      let manager = manager(with: [pulse(at: 0.5), pulse(at: 2), pulse(at: 5)])
      manager.analysisTarget = 1
      manager.scheduledThrough = 2.5
      manager.finishSurvey()

      #expect(manager.track?.pulses.map(\.start) == [0.5, 2])
      #expect(manager.track?.coveredEnd(at: 2) == 2.5)
    }
  }
}
