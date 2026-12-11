//
//  HapticsManagerAnalysisTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/4/26.
//

import AVFoundation
import Foundation
import Testing
@testable import VisualMan

private func bassFile(seconds: Double, beat: TimeInterval = 0.5, humFor opening: TimeInterval = 0) throws -> URL {
  let rate = 44_100.0
  let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
  let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
  let file = try AVAudioFile(forWriting: url, settings: format.settings)
  let frames = AVAudioFrameCount(seconds * rate)
  let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
  buffer.frameLength = frames
  let samples = try #require(buffer.floatChannelData?[0])
  for index in 0 ..< Int(frames) {
    let time = Double(index) / rate
    guard time >= opening else {
      samples[index] = Float(0.003 * min(1, time / 3) * sin(2 * .pi * 60 * time))
      continue
    }
    let gain = (time - opening).truncatingRemainder(dividingBy: beat) < 0.15 ? 0.8 : 0
    samples[index] = Float(gain * sin(2 * .pi * 50 * time))
  }
  try file.write(from: buffer)
  return url
}

@MainActor
private func analyze(_ stream: BassHapticStream, for manager: HapticsManager?) async {
  let (wake, continuation) = AsyncStream.makeStream(of: Void.self)
  continuation.yield()
  continuation.finish()
  await HapticsManager.analyze(wakes: wake, with: stream) { manager }
}

@MainActor
private func analysisManager(enabled: Bool = true) -> HapticsManager {
  let manager = HapticsManager()
  manager.isEnabled = enabled
  manager.track = BassHapticTrack()
  return manager
}

extension BaseSuite {
  @MainActor
  @Suite struct HapticsManagerAnalysisTests {
    @Test func aShortSongIsAnalyzedToItsEndAndSurveyed() async throws {
      let url = try bassFile(seconds: 4)
      defer { try? FileManager.default.removeItem(at: url) }
      let manager = analysisManager()
      await analyze(BassHapticStream(url: url), for: manager)

      let track = try #require(manager.track)
      #expect(manager.isSurveyComplete)
      #expect(track.coveredEnd(at: 0) == .infinity)
      #expect(track.reference != nil)
      #expect(track.pulses.count == 8)
      #expect(track.pulses.enumerated().allSatisfy { abs($1.start - 0.5 * Double($0)) < 0.02 })
      #expect(manager.analysisRetryTime == 0)
    }

    @Test func aFaintOpeningIsRatedAgainstTheWholeSong() async throws {
      let url = try bassFile(seconds: 40, humFor: 26)
      defer { try? FileManager.default.removeItem(at: url) }
      let manager = analysisManager()
      let stream = BassHapticStream(url: url)
      let (wake, continuation) = AsyncStream.makeStream(of: Void.self)
      continuation.yield()
      continuation.finish()
      var openingWasPlayable = false
      await HapticsManager.analyze(wakes: wake, with: stream) {
        if let track = manager.track,
           track.pulses.contains(where: { $0.start < 26 && $0.rated(against: track.reference) != nil }) {
          openingWasPlayable = true
        }
        return manager
      }

      #expect(!openingWasPlayable)
      #expect(manager.track?.pulses.contains { $0.start < 26 } == false)
    }

    @Test func aDisabledManagerOnlySurveys() async throws {
      let url = try bassFile(seconds: 4)
      defer { try? FileManager.default.removeItem(at: url) }
      let manager = analysisManager(enabled: false)
      await analyze(BassHapticStream(url: url), for: manager)

      let track = try #require(manager.track)
      #expect(manager.isSurveyComplete)
      #expect(track.coveredEnd(at: 0) == nil)
      #expect(track.pulses.isEmpty)
    }

    @Test func analysisStopsAtTheLookAheadAndPicksUpFromANewTarget() async throws {
      let url = try bassFile(seconds: 30)
      defer { try? FileManager.default.removeItem(at: url) }
      let manager = analysisManager()
      let stream = BassHapticStream(url: url)
      await analyze(stream, for: manager)

      let lookAhead = HapticsManager.Constants.analysisLookAhead
      let coveredEnd = try #require(manager.track?.coveredEnd(at: 0))
      #expect(coveredEnd >= lookAhead)
      #expect(coveredEnd < 30)
      #expect(manager.track?.coveredEnd(at: 20) == nil)

      manager.analysisTarget = 20
      await analyze(stream, for: manager)
      let resumedEnd = try #require(manager.track?.coveredEnd(at: 20))
      #expect(resumedEnd >= 20 + lookAhead)
      #expect(manager.track?.pulses.contains { $0.start >= 19 } == true)
    }

    @Test func aFailedAnalysisStopsAndWaitsBeforeRetrying() async {
      let manager = analysisManager()
      let (_, continuation) = AsyncStream.makeStream(of: Void.self)
      manager.analysisWake = continuation
      let before = AVAudioTime.seconds(forHostTime: mach_absolute_time())
      await analyze(BassHapticStream(url: URL(filePath: "/nonexistent.m4a")), for: manager)

      #expect(manager.analysisWake == nil)
      #expect(manager.analysisRetryTime >= before + HapticsManager.Constants.analysisRetryDelay)
      #expect(manager.track?.coveredEnd(at: 0) == nil)
      #expect(manager.isSurveyComplete)
    }

    @Test func aCancelledAnalysisLeavesTheTrackAlone() async throws {
      let url = try bassFile(seconds: 4)
      defer { try? FileManager.default.removeItem(at: url) }
      let manager = analysisManager()
      let stream = BassHapticStream(url: url)
      let task = Task { await analyze(stream, for: manager) }
      task.cancel()
      await task.value

      #expect(manager.track?.coveredEnd(at: 0) == nil)
      #expect(manager.track?.reference == nil)
      #expect(!manager.isSurveyComplete)
      #expect(manager.analysisRetryTime == 0)
    }

    @Test func analysisEndsOnceTheManagerIsGone() async throws {
      let url = try bassFile(seconds: 4)
      defer { try? FileManager.default.removeItem(at: url) }
      let stream = BassHapticStream(url: url)
      await analyze(stream, for: nil)
      #expect(await stream.reference() == nil)
    }
  }
}
