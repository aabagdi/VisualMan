//
//  AbstractExpressionismRenderer+Audio.swift
//  VisualMan
//
//  Created by on 4/23/26.
//

#if !targetEnvironment(simulator)
import QuartzCore
import simd

extension AbstractExpressionismRenderer {
  private func handleResumeState(gap: Double) {
    let gapResume = gap > 0.2
    let isResume = (lastFrameTime == 0) || gapResume
    if isResume {
      frameDt = 0
      if gapResume {
        resumeSuppressionRemaining = Self.resumeFadeDuration
        envelope = .zero
        slowEnvelope = .zero
        if gap > 2.0 { resumeFadeIn = 0 }
      }
    } else {
      frameDt = Float(max(1.0 / 240.0, min(1.0 / 30.0, gap)))
    }
  }

  func processAudio(bass: Float, mid: Float, high: Float) -> SIMD3<Float> {
    let now = frameClock()
    let gap = lastFrameTime == 0 ? 0 : (now - lastFrameTime)
    handleResumeState(gap: gap)
    lastFrameTime = now
    wallClock += frameDt
    time += frameDt
    resumeSuppressionRemaining = max(0, resumeSuppressionRemaining - frameDt)

    let targetCeiling = max(1, min(displayHeadroom, Self.maxHeadroom))
    outputCeiling += (targetCeiling - outputCeiling) * (1 - exp(-frameDt / 0.5))

    let input = SIMD3<Float>(bass, mid, high)
    let fastA = 1 - exp(-frameDt / 0.015)
    let fastD = 1 - exp(-frameDt / 0.15)
    var fastRate = SIMD3<Float>(repeating: fastD)
    fastRate.replace(with: SIMD3<Float>(repeating: fastA), where: input .> envelope)
    envelope += (input - envelope) * fastRate

    let slowA = 1 - exp(-frameDt / 0.4)
    slowEnvelope += (input - slowEnvelope) * slowA

    if resumeFadeIn < 1 {
      resumeFadeIn = min(1, resumeFadeIn + frameDt / Self.resumeFadeDuration)
    }
    let fadeProgress = resumeFadeIn
    let fade = fadeProgress * fadeProgress * (3 - 2 * fadeProgress)
    return envelope * fade
  }

  func setDisplayHeadroom(_ headroom: Float) {
    displayHeadroom = headroom
  }

  static let maxHeadroom: Float = 3.0
}

#endif
