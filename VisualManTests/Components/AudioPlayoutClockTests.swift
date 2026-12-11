//
//  AudioPlayoutClockTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/9/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct AudioPlayoutClockTests {
    private let sampleRate = 48_000.0
    private let chunk = 4_800

    @Test func firstCallKeepsOneChunkBuffered() {
      var clock = AudioPlayoutClock()
      let consumed = clock.samplesToConsume(available: chunk * 2, chunk: chunk, sampleRate: sampleRate, now: 10)
      #expect(consumed == chunk)
    }

    @Test func chunkyArrivalsArePlayedOutEveryFrame() {
      var clock = AudioPlayoutClock()
      let frame = 1.0 / 120.0
      let nominal = sampleRate * frame
      var written = 0
      var read = 0
      var worstBacklog = 0
      var starvedFrames = 0
      for step in 0..<(120 * 10) {
        let now = Double(step) * frame
        while Double(written) < (now + frame) * sampleRate {
          written += chunk
        }
        let consumed = clock.samplesToConsume(available: written - read, chunk: chunk,
                                              sampleRate: sampleRate, now: now)
        read += consumed
        guard step > 120 * 2 else { continue }
        worstBacklog = max(worstBacklog, written - read)
        if Double(consumed) < nominal * 0.85 || Double(consumed) > nominal * 1.15 {
          starvedFrames += 1
        }
      }
      #expect(starvedFrames == 0)
      #expect(worstBacklog <= chunk * 2)
    }

    @Test func runawayBacklogSnapsBackToOneChunk() {
      var clock = AudioPlayoutClock()
      _ = clock.samplesToConsume(available: chunk, chunk: chunk, sampleRate: sampleRate, now: 0)
      let available = chunk * 5
      let consumed = clock.samplesToConsume(available: available, chunk: chunk, sampleRate: sampleRate, now: 0.01)
      #expect(available - consumed == chunk)
    }

    @Test func nothingIsConsumedWithoutSamples() {
      var clock = AudioPlayoutClock()
      #expect(clock.samplesToConsume(available: 0, chunk: chunk, sampleRate: sampleRate, now: 1) == 0)
    }
  }
}
