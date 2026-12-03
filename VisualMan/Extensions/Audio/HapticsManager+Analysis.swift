//
//  HapticsManager+Analysis.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/3/26.
//

import AVFoundation
import os

extension HapticsManager {
  func startAnalysis(at now: TimeInterval = AVAudioTime.seconds(forHostTime: mach_absolute_time())) {
    guard engine != nil, isEnabled, track != nil, now >= analysisRetryTime, let stream = analysisStream else { return }
    if let analysisWake {
      analysisWake.yield()
      return
    }

    let (wake, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    analysisWake = continuation
    continuation.yield()
    analysisTask = Task(priority: .utility) { [weak self] in
      do {
        for await _ in wake {
          while self != nil {
            if let request = self?.nextAnalysisRequest() {
              let segment = try await stream.analyze(request)
              guard !Task.isCancelled, let self else { return }
              self.track?.insert(segment.pulses, covering: segment.range)
              self.track?.reference = segment.reference
            } else if self?.isSurveyComplete == false {
              let surveyed = try await stream.surveyStep()
              let reference = await stream.reference()
              guard !Task.isCancelled, let self else { return }
              self.track?.reference = reference
              if !surveyed {
                self.finishSurvey()
              }
            } else {
              break
            }
          }
        }
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled, let self else { return }
        self.logger.error("Failed to analyze bass for haptics: \(error.localizedDescription)")
        self.stopAnalysis()
        self.analysisRetryTime = AVAudioTime.seconds(forHostTime: mach_absolute_time())
          + Constants.analysisRetryDelay
      }
    }
  }

  func stopAnalysis() {
    analysisTask?.cancel()
    analysisTask = nil
    analysisWake?.finish()
    analysisWake = nil
  }

  func finishSurvey() {
    isSurveyComplete = true
    track?.discard(from: max(scheduledThrough ?? analysisTarget, analysisTarget))
  }

  func nextAnalysisRequest() -> BassHapticStream.Request? {
    guard isEnabled, let track else { return nil }
    let target = analysisTarget
    let lookAhead = isSurveyComplete ? Constants.analysisLookAhead : Constants.surveyLookAhead
    var start = max(0, target - Constants.seekLeadIn)
    if let end = track.coveredEnd(at: target) {
      guard end < target + lookAhead else { return nil }
      start = end
    } else if let end = track.coveredEnd(at: start) {
      start = end
    }
    return BassHapticStream.Request(start: start, limit: track.coverageStart(after: start))
  }
}
