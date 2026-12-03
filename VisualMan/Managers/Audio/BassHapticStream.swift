//
//  BassHapticStream.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/3/26.
//

import AVFoundation
import Accelerate

actor BassHapticStream {
  struct Request: Sendable {
    var start: TimeInterval
    var limit: TimeInterval
  }

  struct Segment: Sendable {
    var range: Range<TimeInterval>
    var pulses: [BassPulse]
    var reference: Float?
  }

  private typealias Constants = BassHapticAnalyzer.Constants

  private let url: URL
  private var isAccessing = false
  private var decoder: BassHapticDecoder?
  private var surveyDecoder: BassHapticDecoder?
  private var surveyed = 0
  private var survey = BassLevelHistogram()
  private var origin = 0
  private var low: [Float] = []
  private var click: [Float] = []
  private var committed = 0
  private var isPositioned = false
  private var histogram = BassLevelHistogram()

  init(url: URL) {
    self.url = url
  }

  deinit {
    if isAccessing {
      url.stopAccessingSecurityScopedResource()
    }
  }

  func analyze(_ request: Request) throws -> Segment {
    let state = pointsOfInterest.beginInterval("Bass Haptic Analysis")
    defer { pointsOfInterest.endInterval("Bass Haptic Analysis", state) }

    let decoder = try openDecoder()
    let rate = decoder.rate
    let start = Int((request.start * rate).rounded())
    do {
      if !isPositioned || start != committed {
        reposition(decoder, to: start)
        try decoder.decode(duration: Double(start - origin) / rate, low: &low, click: &click)
      }
      try decoder.decode(duration: Constants.blockDuration, low: &low, click: &click)
    } catch {
      isPositioned = false
      throw error
    }
    let windowEnd = origin + low.count
    let finalEnd = decoder.reachedEnd
      ? windowEnd
      : windowEnd - BassHapticAnalyzer.sampleCount(Constants.finalityGuard, rate: rate)
    let limit = request.limit.isFinite ? Int((request.limit * rate).rounded()) : Int.max
    let cap = min(finalEnd, limit)
    let startTime = request.start

    guard cap > committed else {
      let end = decoder.reachedEnd ? TimeInterval.infinity : startTime
      return Segment(range: startTime ..< end, pulses: [], reference: reference())
    }

    guard let envelope = BassHapticAnalyzer.envelope(of: low, rate: rate) else {
      guard decoder.reachedEnd else {
        return Segment(range: startTime ..< startTime, pulses: [], reference: reference())
      }
      return commit(through: cap, pulses: [], from: startTime, windowEnd: windowEnd, decoder: decoder)
    }

    var kept: [BassPulse] = []
    var boundary = cap
    if let reference = reference(including: envelope.envelope[(committed - origin)...]) {
      let pulses = BassHapticAnalyzer.pulses(
        in: envelope,
        click: click,
        rate: rate,
        origin: origin,
        reference: reference
      )
      (kept, boundary) = finalPulses(pulses, before: cap, knownThrough: finalEnd, limit: limit, rate: rate)
    }
    histogram.add(envelope.envelope[(committed - origin) ..< (boundary - origin)])
    return commit(through: boundary, pulses: kept, from: startTime, windowEnd: windowEnd, decoder: decoder)
  }

  func surveyStep() throws -> Bool {
    let count = 1 << Constants.surveySnippetBits
    guard surveyed < count else { return false }
    do {
      let decoder = try openSurveyDecoder()
      let block = BassHapticAnalyzer.sampleCount(Constants.blockDuration, rate: decoder.rate)
      let margin = BassHapticAnalyzer.sampleCount(Constants.surveyMargin, rate: decoder.rate)
      let slot = Self.bitReversed(surveyed, bits: Constants.surveySnippetBits)
      let fraction = (Double(slot) + Self.jitter(slot)) / Double(count)
      let center = Int(fraction * Double(decoder.length))
      decoder.seek(to: max(0, min(decoder.length - block, center - block / 2)))

      var low: [Float] = []
      var click: [Float] = []
      try decoder.decode(duration: Constants.blockDuration, low: &low, click: &click)
      surveyed += 1
      if let envelope = BassHapticAnalyzer.envelope(of: low, rate: decoder.rate)?.envelope,
         envelope.count > 2 * margin {
        survey.add(envelope[margin ..< envelope.count - margin])
      }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      surveyed = count
    }
    return true
  }

  func reference() -> Float? {
    reference(including: [])
  }

  private func reference(including recent: ArraySlice<Float>) -> Float? {
    var combined = histogram
    combined.add(recent)
    if let length = decoder?.length, survey.sampleCount > 0 {
      let unread = max(0, Double(length) - combined.sampleCount)
      combined.add(survey, weight: unread / survey.sampleCount)
    }
    return combined.reference()
  }

  private static func jitter(_ slot: Int) -> Double {
    var hash = UInt64(slot) &+ 0x9E37_79B9_7F4A_7C15
    hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
    hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
    hash ^= hash >> 31
    return Double(hash >> 11) / Double(1 << 53)
  }

  private static func bitReversed(_ value: Int, bits: Int) -> Int {
    (0 ..< bits).reduce(0) { result, bit in result << 1 | (value >> bit) & 1 }
  }

  private func finalPulses(
    _ pulses: [BassPulse],
    before cap: Int,
    knownThrough finalEnd: Int,
    limit: Int,
    rate: Double
  ) -> (pulses: [BassPulse], boundary: Int) {
    var kept: [BassPulse] = []
    for pulse in pulses {
      let first = Int((pulse.start * rate).rounded())
      guard first >= committed else { continue }
      guard first < cap else { break }
      let last = Int((pulse.end * rate).rounded())
      if last > cap, cap < limit || last > finalEnd {
        return (kept, first)
      }
      kept.append(pulse)
    }
    return (kept, cap)
  }

  private func commit(
    through boundary: Int,
    pulses: [BassPulse],
    from startTime: TimeInterval,
    windowEnd: Int,
    decoder: BassHapticDecoder
  ) -> Segment {
    let rate = decoder.rate
    committed = boundary
    let keepFrom = max(origin, committed - BassHapticAnalyzer.sampleCount(Constants.prerollDuration, rate: rate))
    low.removeFirst(min(low.count, keepFrom - origin))
    click.removeFirst(min(click.count, keepFrom - origin))
    origin = keepFrom

    let reachesEnd = decoder.reachedEnd && committed >= windowEnd
    let end = reachesEnd ? TimeInterval.infinity : max(startTime, Double(committed) / rate)
    return Segment(range: startTime ..< end, pulses: pulses, reference: reference())
  }

  private func openDecoder() throws -> BassHapticDecoder {
    if let decoder { return decoder }
    startAccessing()
    let decoder = try BassHapticDecoder(url: url)
    self.decoder = decoder
    return decoder
  }

  private func openSurveyDecoder() throws -> BassHapticDecoder {
    if let surveyDecoder { return surveyDecoder }
    startAccessing()
    let decoder = try BassHapticDecoder(url: url)
    surveyDecoder = decoder
    return decoder
  }

  private func startAccessing() {
    if !isAccessing {
      isAccessing = url.startAccessingSecurityScopedResource()
    }
  }

  private func reposition(_ decoder: BassHapticDecoder, to start: Int) {
    let first = max(0, start - BassHapticAnalyzer.sampleCount(Constants.prerollDuration, rate: decoder.rate))
    decoder.seek(to: first)
    origin = first
    low.removeAll(keepingCapacity: true)
    click.removeAll(keepingCapacity: true)
    committed = start
    isPositioned = true
  }
}

nonisolated final class BassHapticDecoder {
  private typealias Constants = BassHapticAnalyzer.Constants

  let rate: Double
  let length: Int
  private(set) var reachedEnd = false

  private let file: AVAudioFile
  private let buffer: AVAudioPCMBuffer
  private let sampleRate: Double
  private let channelCount: Int
  private let factor: Int
  private let lowTaps: [Float]
  private let boxTaps: [Float]
  private var highPass: vDSP.Biquad<Float>
  private var lowPending: [Float] = []
  private var clickPending: [Float] = []

  init(url: URL) throws {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    let sampleRate = format.sampleRate
    let factor = max(1, Int((sampleRate / Constants.analysisRate).rounded()))

    guard format.channelCount > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Constants.readFrames),
          let highPass = Self.clickFilter(sampleRate: sampleRate) else {
      throw VMError.failedToCreateFile
    }

    self.file = file
    self.buffer = buffer
    self.sampleRate = sampleRate
    self.channelCount = Int(format.channelCount)
    self.factor = factor
    self.rate = sampleRate / Double(factor)
    self.length = Int(file.length) / factor
    self.highPass = highPass
    self.lowTaps = BassHapticAnalyzer.lowPassTaps(
      count: BassHapticAnalyzer.oddCount(3.3 * sampleRate / Constants.decimationTransition),
      cutoff: Constants.decimationCutoff,
      sampleRate: sampleRate
    )
    self.boxTaps = [Float](repeating: 1 / Float(factor), count: factor)
    seek(to: 0)
  }

  func seek(to index: Int) {
    file.framePosition = min(file.length, AVAudioFramePosition(index * factor))
    reachedEnd = false
    lowPending = [Float](repeating: 0, count: lowTaps.count / 2)
    clickPending = [Float](repeating: 0, count: factor / 2)
    if let filter = Self.clickFilter(sampleRate: sampleRate) {
      highPass = filter
    }
  }

  private static func clickFilter(sampleRate: Double) -> vDSP.Biquad<Float>? {
    vDSP.Biquad(
      coefficients: BassHapticAnalyzer.highPassCoefficients(cutoff: Constants.clickCutoff, sampleRate: sampleRate),
      channelCount: 1,
      sectionCount: 1,
      ofType: Float.self
    )
  }

  func decode(duration: TimeInterval, low: inout [Float], click: inout [Float]) throws {
    guard !reachedEnd else { return }
    let target = min(file.length, file.framePosition + AVAudioFramePosition(duration * sampleRate))

    while file.framePosition < target {
      try Task.checkCancellation()
      try file.read(into: buffer, frameCount: min(Constants.readFrames, AVAudioFrameCount(target - file.framePosition)))
      let frames = Int(buffer.frameLength)
      guard frames > 0, let channels = buffer.floatChannelData else { break }

      let mono = BassHapticAnalyzer.monoSamples(from: channels, channelCount: channelCount, frames: frames)
      clickPending.append(contentsOf: vDSP.square(highPass.apply(input: mono)))
      lowPending.append(contentsOf: mono)
      BassHapticAnalyzer.drain(&lowPending, through: lowTaps, factor: factor, into: &low)
      BassHapticAnalyzer.drain(&clickPending, through: boxTaps, factor: factor, into: &click)
    }

    guard file.framePosition >= file.length || file.framePosition < target else { return }
    lowPending.append(contentsOf: repeatElement(0, count: lowTaps.count / 2))
    clickPending.append(contentsOf: repeatElement(0, count: factor - 1))
    BassHapticAnalyzer.drain(&lowPending, through: lowTaps, factor: factor, into: &low)
    BassHapticAnalyzer.drain(&clickPending, through: boxTaps, factor: factor, into: &click)
    let count = min(low.count, click.count)
    low.removeLast(low.count - count)
    click.removeLast(click.count - count)
    reachedEnd = true
  }
}

nonisolated struct BassLevelHistogram {
  private typealias Constants = BassHapticAnalyzer.Constants

  private static let binCount = Int(
    ((Constants.histogramCeilingDecibels - Constants.histogramFloorDecibels) / Constants.histogramStepDecibels)
      .rounded(.up)
  )

  private var counts = [Double](repeating: 0, count: binCount)
  private var peak: Float = 0
  private(set) var sampleCount: Double = 0

  mutating func add(_ values: ArraySlice<Float>) {
    guard !values.isEmpty else { return }
    peak = max(peak, vDSP.maximum(values))
    sampleCount += Double(values.count)
    let floor = pow(10, Constants.histogramFloorDecibels / 20)
    let decibels = vDSP.amplitudeToDecibels(vDSP.clip(values, to: floor ... .greatestFiniteMagnitude), zeroReference: 1)
    for value in decibels {
      counts[Self.bin(for: value)] += 1
    }
  }

  mutating func add(_ other: BassLevelHistogram, weight: Double) {
    guard weight > 0 else { return }
    peak = max(peak, other.peak)
    sampleCount += other.sampleCount * weight
    counts = vDSP.add(multiplication: (other.counts, weight), counts)
  }

  func reference() -> Float? {
    guard peak > Constants.silenceAmplitude else { return nil }
    let threshold = Self.bin(for: 20 * log10(peak * Constants.activeFraction))
    let total = counts[threshold...].reduce(0, +)
    guard total > 0 else { return nil }

    let rank = max(0, total - 1) * Double(Constants.referencePercentile)
    var seen: Double = 0
    for bin in threshold ..< counts.count {
      seen += counts[bin]
      if seen > rank {
        let decibels = Constants.histogramFloorDecibels + (Float(bin) + 0.5) * Constants.histogramStepDecibels
        return min(peak, pow(10, decibels / 20))
      }
    }
    return peak
  }

  private static func bin(for decibels: Float) -> Int {
    let index = Int((decibels - Constants.histogramFloorDecibels) / Constants.histogramStepDecibels)
    return min(max(index, 0), binCount - 1)
  }
}
