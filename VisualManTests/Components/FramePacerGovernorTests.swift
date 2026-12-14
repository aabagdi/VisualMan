//
//  FramePacerGovernorTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/12/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct FramePacerGovernorTests {
    private static let steadyCost = 0.011
    private static let period = 1.0 / 80

    private func runWindow(_ governor: inout FramePacer.Governor, offGrid: (Int) -> Bool) -> Int {
      for index in 0..<FramePacer.window {
        let rate = governor.tick(isOffGrid: offGrid(index))
        if rate != 80 { return rate }
      }
      return governor.update(cost: Self.steadyCost, displayPeriod: Self.period)
    }

    @Test func aStrayOffGridTickAtTheWindowEndKeepsTheRate() {
      var governor = FramePacer.Governor(rate: 80)
      #expect(runWindow(&governor) { _ in false } == 80)
      #expect(runWindow(&governor) { $0 == FramePacer.window - 1 } == 80)
      #expect(governor.rate == 80)
    }

    @Test func aWindowMostlyOffGridRegridsEvenWithoutALongRun() {
      var governor = FramePacer.Governor(rate: 80)
      #expect(runWindow(&governor) { $0.isMultiple(of: 2) } == 60)
      #expect(governor.rate == 60)
    }

    @Test func aLongRunOfOffGridTicksRegridsAtOnce() {
      var governor = FramePacer.Governor(rate: 80)
      for _ in 1..<FramePacer.offGridTicks {
        #expect(governor.tick(isOffGrid: true) == 80)
      }
      #expect(governor.tick(isOffGrid: true) == 60)
    }

    @Test func anOnGridTickRestartsTheRun() {
      var governor = FramePacer.Governor(rate: 80)
      for _ in 1..<FramePacer.offGridTicks {
        _ = governor.tick(isOffGrid: true)
      }
      #expect(governor.tick(isOffGrid: false) == 80)
      #expect(governor.tick(isOffGrid: true) == 80)
    }
  }
}
