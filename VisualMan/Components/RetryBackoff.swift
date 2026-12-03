//
//  RetryBackoff.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/3/26.
//

nonisolated struct RetryBackoff {
  static let firstWait = 60
  static let maxAttempts = 6

  private(set) var failures = 0
  private var wait = 0

  var isPending: Bool { failures > 0 }
  var isExhausted: Bool { failures >= Self.maxAttempts }

  mutating func isDue() -> Bool {
    guard isPending, !isExhausted else { return false }
    guard wait <= 0 else {
      wait -= 1
      return false
    }
    return true
  }

  mutating func recordFailure() {
    failures += 1
    wait = isExhausted ? 0 : Self.firstWait << (failures - 1)
  }

  mutating func reset() {
    self = RetryBackoff()
  }
}
