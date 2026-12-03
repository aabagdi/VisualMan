//
//  RetryBackoffTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/3/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct RetryBackoffTests {
    private func framesUntilDue(_ backoff: inout RetryBackoff, limit: Int = 100_000) -> Int? {
      for frame in 0..<limit where backoff.isDue() {
        return frame
      }
      return nil
    }

    @Test func idleBackoffIsNeverDue() {
      var backoff = RetryBackoff()
      #expect(!backoff.isPending)
      #expect(framesUntilDue(&backoff, limit: 1_000) == nil)
    }

    @Test func waitsDoubleAfterEachFailure() {
      var backoff = RetryBackoff()
      var waits = [Int]()
      for _ in 1..<RetryBackoff.maxAttempts {
        backoff.recordFailure()
        waits.append(framesUntilDue(&backoff) ?? -1)
      }
      let expected = (0..<(RetryBackoff.maxAttempts - 1)).map { RetryBackoff.firstWait << $0 }
      #expect(waits == expected)
    }

    @Test func stopsAfterTheLastAttempt() {
      var backoff = RetryBackoff()
      for _ in 0..<RetryBackoff.maxAttempts { backoff.recordFailure() }
      #expect(backoff.isExhausted)
      #expect(framesUntilDue(&backoff) == nil)
    }

    @Test func resetClearsFailures() {
      var backoff = RetryBackoff()
      for _ in 0..<RetryBackoff.maxAttempts { backoff.recordFailure() }
      backoff.reset()
      #expect(!backoff.isPending)
      #expect(!backoff.isExhausted)
      #expect(backoff.failures == 0)
    }
  }
}
