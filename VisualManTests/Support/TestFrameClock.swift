//
//  TestFrameClock.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Foundation

@MainActor
final class TestFrameClock {
  private(set) var time: CFTimeInterval = 1024
  private(set) var lastGap: CFTimeInterval = 0

  func advance(by seconds: Double) {
    let next = time + seconds
    lastGap = next - time
    time = next
  }
}
