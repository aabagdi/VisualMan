//
//  BassHapticAnalyzer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import AVFoundation
import Accelerate

nonisolated enum BassHapticAnalyzer {
  enum Constants {
    static let analysisRate: Double = 1000
    static let readFrames: AVAudioFrameCount = 32768
    static let decimationCutoff: Double = 500
    static let decimationTransition: Double = 600
    static let clickCutoff: Double = 2000
    static let bassLowCut: Double = 22
    static let bassHighCut: Double = 150
    static let subHighCut: Double = 60
    static let bandFilterDuration: TimeInterval = 0.3
    static let hilbertDuration: TimeInterval = 0.4
    static let smoothingDuration: TimeInterval = 0.02

    static let silenceAmplitude: Float = 1e-4
    static let activeFraction: Float = 0.03
    static let referencePercentile: Float = 0.95
    static let floorDecibels: Float = -24
    static let headroomDecibels: Float = 3

    static let onsetRise: Float = 3
    static let onsetNovelty: Float = 2
    static let noveltyWindow: TimeInterval = 0.05
    static let peakDrop: Float = 1
    static let peakHold: TimeInterval = 0.08
    static let minimumOnsetSpacing: TimeInterval = 0.06
    static let onsetLag: TimeInterval = 0.008

    static let clickSearch: TimeInterval = 0.015
    static let clickBackground: TimeInterval = 0.025
    static let clickGap: TimeInterval = 0.002
    static let clickRatio: Float = 4
    static let clickFloor: Float = 1e-7

    static let pulseEndDrop: Float = 18
    static let releaseDuration: TimeInterval = 0.02
    static let minimumPulseDuration: TimeInterval = 0.03
    static let maximumPulseDuration: TimeInterval = 20
    static let minimumPulseIntensity: Float = 0.1
    static let envelopeTolerance: Float = 0.04

    static let attackWindow: TimeInterval = 0.04
    static let attackLookBehind: TimeInterval = 0.02
    static let attackRise: ClosedRange<Float> = 2 ... 10
    static let minimumTransientIntensity: Float = 0.1
    static let clickSharpness: Float = 0.8
    static let softSharpness: Float = 0.5
    static let pulseSharpness: ClosedRange<Float> = 0.1 ... 0.4
    static let sharpnessWindow: TimeInterval = 0.15

    static let blockDuration: TimeInterval = 2
    static let prerollDuration: TimeInterval = 2
    static let finalityGuard: TimeInterval = 0.75
    static let histogramFloorDecibels: Float = -100
    static let histogramCeilingDecibels: Float = 20
    static let histogramStepDecibels: Float = 0.05
    static let surveySnippetBits = 6
    static let surveyMargin: TimeInterval = 0.5
  }

  struct Envelope {
    var envelope: [Float]
    var bassPower: [Float]
    var subPower: [Float]
  }

  struct Onset {
    var index: Int
    var isNovel: Bool
    var hasClick: Bool
  }

  struct OpenPulse {
    var start: Int
    var peak: Float
    var onset: Onset?
  }

  struct Signals {
    var level: [Float]
    var intensity: [Float]
    var bassPower: [Float]
    var subPower: [Float]
    var rate: Double
    var origin: Int
    var reference: Float
  }

  static func monoSamples(
    from channels: UnsafePointer<UnsafeMutablePointer<Float>>,
    channelCount: Int,
    frames: Int
  ) -> [Float] {
    var mono = [Float](UnsafeBufferPointer(start: channels[0], count: frames))
    guard channelCount > 1 else { return mono }
    for channel in 1 ..< channelCount {
      mono = vDSP.add(mono, UnsafeBufferPointer(start: channels[channel], count: frames))
    }
    return vDSP.multiply(1 / Float(channelCount), mono)
  }

  static func drain(_ pending: inout [Float], through taps: [Float], factor: Int, into output: inout [Float]) {
    guard pending.count >= taps.count else { return }
    let count = (pending.count - taps.count) / factor + 1
    let consumed = (count - 1) * factor + taps.count
    output.append(contentsOf: vDSP.downsample(pending[..<consumed], decimationFactor: factor, filter: taps))
    pending.removeFirst(count * factor)
  }

  static func envelope(of low: [Float], rate: Double) -> Envelope? {
    let bandCount = oddCount(Constants.bandFilterDuration * rate)
    guard low.count > bandCount else { return nil }

    let lowCutTaps = lowPassTaps(count: bandCount, cutoff: Constants.bassLowCut, sampleRate: rate)
    let bassTaps = vDSP.subtract(
      lowPassTaps(count: bandCount, cutoff: Constants.bassHighCut, sampleRate: rate),
      lowCutTaps
    )
    let subTaps = vDSP.subtract(
      lowPassTaps(count: bandCount, cutoff: Constants.subHighCut, sampleRate: rate),
      lowCutTaps
    )

    let bass = filtered(low, with: bassTaps)
    let quadrature = filtered(bass, with: hilbertTaps(count: oddCount(Constants.hilbertDuration * rate)))
    let bassPower = vDSP.square(bass)
    let subPower = vDSP.square(filtered(low, with: subTaps))
    let envelope = vForce.sqrt(
      filtered(
        vDSP.add(bassPower, vDSP.square(quadrature)),
        with: hannTaps(count: oddCount(Constants.smoothingDuration * rate))
      )
    )
    return Envelope(envelope: envelope, bassPower: bassPower, subPower: subPower)
  }

  static func pulses(
    in envelope: Envelope,
    click: [Float],
    rate: Double,
    origin: Int,
    reference: Float
  ) -> [BassPulse] {
    let floor = reference * pow(10, Constants.floorDecibels / 20)
    let level = vDSP.amplitudeToDecibels(
      vDSP.clip(envelope.envelope, to: floor ... .greatestFiniteMagnitude),
      zeroReference: reference
    )
    let intensity = vDSP.clip(
      vDSP.multiply(
        1 / (Constants.headroomDecibels - Constants.floorDecibels),
        vDSP.add(-Constants.floorDecibels, level)
      ),
      to: 0 ... .greatestFiniteMagnitude
    )

    let onsets = detectOnsets(level: level, envelope: envelope.envelope, click: click, rate: rate)
    let signals = Signals(
      level: level,
      intensity: intensity,
      bassPower: envelope.bassPower,
      subPower: envelope.subPower,
      rate: rate,
      origin: origin,
      reference: reference
    )
    return buildPulses(onsets: onsets, signals: signals)
  }
}
