//
//  AudioTapProcessor.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

import Accelerate
import Foundation
import Synchronization
import os

final class AudioTapProcessor: Sendable {
  nonisolated private static let ringCapacity = 16384
  nonisolated private static let ringMask = ringCapacity - 1

  private let dspProcessor = DSPProcessor()

  private let ringLock = OSAllocatedUnfairLock()
  nonisolated(unsafe) private var ringBuffer: [16384 of Float] = .init(repeating: 0.0)
  nonisolated(unsafe) private var monoScratch: [16384 of Float] = .init(repeating: 0.0)
  nonisolated(unsafe) private var drainScratch: [Float] = Array(repeating: 0, count: ringCapacity)
  nonisolated(unsafe) private var playout = AudioPlayoutClock()

  private let writeIndex = Atomic<Int>(0)
  private let readIndex = Atomic<Int>(0)
  private let lastChunkSize = Atomic<Int>(0)
  private let sampleRateBits = Atomic<UInt32>(0)

  nonisolated func processSamples(
    channels: UnsafePointer<UnsafeMutablePointer<Float>>,
    channelCount: Int,
    frameCount: Int,
    sampleRate: Float
  ) {
    guard frameCount > 0, channelCount > 0 else { return }

    if channelCount == 1 {
      let buf = UnsafeBufferPointer(start: channels[0], count: frameCount)
      ringLock.withLockUnchecked {
        writeToRing(buf, sampleRate: sampleRate)
      }
      return
    }

    let mixCount = min(frameCount, Self.ringCapacity)
    let skip = frameCount - mixCount

    ringLock.withLockUnchecked {
      monoScratch.withUnsafeElementPointer { dst in
        var scale: Float = 1.0 / Float(channelCount)
        if channelCount == 2 {
          vDSP_vasm(channels[0] + skip, 1, channels[1] + skip, 1, &scale, dst, 1, vDSP_Length(mixCount))
        } else {
          vDSP_vsmul(channels[0] + skip, 1, &scale, dst, 1, vDSP_Length(mixCount))
          for channelIndex in 1..<channelCount {
            vDSP_vsma(channels[channelIndex] + skip, 1, &scale, dst, 1, dst, 1, vDSP_Length(mixCount))
          }
        }
        let buf = UnsafeBufferPointer(start: dst, count: mixCount)
        writeToRing(buf, sampleRate: sampleRate)
      }
    }
  }

  nonisolated private func writeToRing(_ samples: UnsafeBufferPointer<Float>, sampleRate: Float) {
    let sampleCount = samples.count
    guard sampleCount > 0, let src = samples.baseAddress else { return }

    sampleRateBits.store(sampleRate.bitPattern, ordering: .releasing)

    let effective = min(sampleCount, Self.ringCapacity)
    let srcStart = src + (sampleCount - effective)

    let write = writeIndex.load(ordering: .relaxed)
    let writePos = write & Self.ringMask
    let firstChunk = min(effective, Self.ringCapacity - writePos)

    ringBuffer.withUnsafeElementPointer { ring in
      (ring + writePos).update(from: srcStart, count: firstChunk)
      let remaining = effective - firstChunk
      if remaining > 0 {
        ring.update(from: srcStart + firstChunk, count: remaining)
      }
    }

    lastChunkSize.store(effective, ordering: .relaxed)
    writeIndex.store(write &+ effective, ordering: .releasing)
  }

  private func drainAndProcess(dsp: isolated DSPProcessor) -> DSPProcessor.DSPResult? {
    let writeCursor = writeIndex.load(ordering: .acquiring)
    var readCursor = readIndex.load(ordering: .relaxed)
    var count = writeCursor &- readCursor
    guard count > 0 else { return nil }

    if count > Self.ringCapacity {
      readCursor = writeCursor &- Self.ringCapacity
      count = Self.ringCapacity
    }

    let rate = Float(bitPattern: sampleRateBits.load(ordering: .acquiring))
    guard rate > 0 else {
      readIndex.store(writeCursor, ordering: .releasing)
      return nil
    }

    let consumed = playout.samplesToConsume(available: count,
                                            chunk: lastChunkSize.load(ordering: .relaxed),
                                            sampleRate: Double(rate),
                                            now: ProcessInfo.processInfo.systemUptime)
    guard consumed > 0 else { return nil }
    let capturedR = readCursor
    let capturedCount = consumed
    ringLock.withLock {
      drainScratch.withUnsafeMutableBufferPointer { dst in
        guard let dstBase = dst.baseAddress else { return }
        let readPos = capturedR & Self.ringMask
        let firstChunk = min(capturedCount, Self.ringCapacity - readPos)
        ringBuffer.withUnsafeElementPointer { ring in
          dstBase.update(from: ring + readPos, count: firstChunk)
          let rem = capturedCount - firstChunk
          if rem > 0 {
            (dstBase + firstChunk).update(from: ring, count: rem)
          }
        }
      }
    }

    readIndex.store(readCursor &+ consumed, ordering: .releasing)
    return dsp.processSamples(drainScratch[0..<consumed], sampleRate: rate)
  }

  private func resetState(dsp: isolated DSPProcessor) {
    ringLock.withLock {
      readIndex.store(writeIndex.load(ordering: .acquiring), ordering: .releasing)
      sampleRateBits.store(0, ordering: .relaxed)
    }
    playout.reset()
    dsp.reset()
  }

  @MainActor
  func tick(handler: (DSPProcessor.DSPResult) -> Void) async {
    guard let result = await drainAndProcess(dsp: dspProcessor) else { return }
    guard !Task.isCancelled else { return }
    handler(result)
  }

  func reset() async {
    await resetState(dsp: dspProcessor)
  }
}
