//
//  BaseSuite.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Dependencies
import DependenciesTestSupport
import Testing

@Suite(
  .serialized,
  .dependencies {
    $0.continuousClock = ImmediateClock()
    $0.uuid = .incrementing
  }
)
struct BaseSuite {}

@MainActor
func waitUntil(_ condition: () -> Bool) async -> Bool {
  for _ in 0..<100 where !condition() {
    await Task.megaYield()
  }
  return condition()
}
