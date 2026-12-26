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

    @Test func aViewThatStartsAtFullRateDropsToAnEvenRateAndProbesBack() {
      var governor = FramePacer.Governor(rate: 120, startRate: 120)
      func judge(_ cost: Double) -> Int { governor.update(cost: cost, displayPeriod: 1 / Double(governor.rate)) }
      #expect(judge(0.0098) == 120, "the first window settles")
      #expect(judge(0.0098) == 120)
      #expect(judge(0.0098) == 80)
      for _ in 0..<FramePacer.Governor.firstProbeWait { #expect(judge(0.0085) == 80) }
      #expect(judge(0.0085) == 120, "a cooler clock at 80 must not hold the rate down")
      #expect(judge(0.0065) == 120)
      #expect(judge(0.0065) == 120)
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
