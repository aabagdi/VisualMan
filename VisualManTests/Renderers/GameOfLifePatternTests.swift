//
//  GameOfLifePatternTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/13/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct GameOfLifePatternTests {
    private func expectedCells(of pattern: GameOfLifePattern, at origin: SIMD2<Int>,
                               orientation: UInt32) -> Set<SIMD2<Int>> {
      let transposed = orientation & 4 != 0
      let boxWidth = transposed ? pattern.height : pattern.width
      let boxHeight = transposed ? pattern.width : pattern.height
      var cells = Set<SIMD2<Int>>()
      for localY in 0..<boxHeight {
        for localX in 0..<boxWidth {
          let flippedX = orientation & 1 != 0 ? boxWidth - 1 - localX : localX
          let flippedY = orientation & 2 != 0 ? boxHeight - 1 - localY : localY
          let column = transposed ? flippedY : flippedX
          let row = transposed ? flippedX : flippedY
          if pattern.rows[row] >> UInt32(column) & 1 == 1 {
            cells.insert(SIMD2(origin.x + localX, origin.y + localY))
          }
        }
      }
      return cells
    }

    private func step(_ harness: GameOfLifeRendererHarness, params: GameOfLifeParams) throws -> Set<SIMD2<Int>> {
      let renderer = harness.renderer
      let source = try #require(renderer.simA)
      let target = try #require(renderer.simB)
      try harness.frame { renderer.encodeStep(encoder: $0, simA: source, simB: target, params: params) }
      try harness.finish()
      return harness.liveCells(of: target)
    }

    @Test(arguments: 0..<8)
    func stampDrawsAPatternInEveryOrientation(orientation: Int) async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, _ in false }
      var params = harness.lifeParams()
      let origin = SIMD2(4, 6)
      harness.renderer.stamp(.middleweightSpaceship, at: origin, orientation: UInt32(orientation), into: &params)
      let live = try step(harness, params: params)
      #expect(live == expectedCells(of: .middleweightSpaceship, at: origin, orientation: UInt32(orientation)))
      #expect(live.count == 11)
    }

    @Test func clearingStampWipesItsSurroundingsAndAGliderDoesNot() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let block: (Int, Int) -> Bool = { column, row in (9...10).contains(column) && (5...6).contains(row) }
      let blockCells: Set<SIMD2<Int>> = [SIMD2(9, 5), SIMD2(10, 5), SIMD2(9, 6), SIMD2(10, 6)]
      let origin = SIMD2(5, 6)

      try harness.fillSim(block)
      var clearing = harness.lifeParams()
      harness.renderer.stamp(.toad, at: origin, orientation: 0, into: &clearing)
      let cleared = try step(harness, params: clearing)
      #expect(cleared == expectedCells(of: .toad, at: origin, orientation: 0).union([SIMD2(10, 5), SIMD2(10, 6)]))

      let second = try await GameOfLifeRendererHarness()
      try second.fillSim(block)
      var additive = second.lifeParams()
      second.renderer.stamp(.glider, at: SIMD2(4, 12), orientation: 0, into: &additive)
      let kept = try step(second, params: additive)
      #expect(kept == expectedCells(of: .glider, at: SIMD2(4, 12), orientation: 0).union(blockCells))
    }

    @Test func stampThatCannotFitIsSkipped() async throws {
      let harness = try await GameOfLifeRendererHarness()
      harness.renderer.simWidth = 8
      harness.renderer.simHeight = 14
      var params = harness.lifeParams()
      harness.renderer.stamp(.pulsar, at: SIMD2(0, 0), orientation: 0, into: &params)
      #expect(params.stamp.width == 0)

      harness.renderer.stamp(.pentadecathlon, at: SIMD2(0, 0), orientation: 0, into: &params)
      #expect(params.stamp.width == 10)
      #expect(params.stamp.transform & 4 == 4)
    }

    @Test func gunRecordingHoldsTheSeedAndLoopsEveryThirtySteps() {
      func liveCount(_ rows: InlineArray<40, UInt32>) -> Int {
        var total = 0
        for row in 0..<40 { total += rows[row].nonzeroBitCount }
        return total
      }
      func matches(_ first: InlineArray<40, UInt32>, _ second: InlineArray<40, UInt32>) -> Bool {
        (0..<40).allSatisfy { first[$0] == second[$0] }
      }
      #expect(GameOfLifeGun.windowWidth == 13 && GameOfLifeGun.windowHeight == 40)
      #expect(GameOfLifeGun.frames.count == 36)
      #expect(liveCount(GameOfLifeGun.frames[0]) == 36)
      #expect(matches(GameOfLifeGun.frame(step: 70), GameOfLifeGun.frames[10]))
      #expect(!matches(GameOfLifeGun.frames[6], GameOfLifeGun.frames[21]))
      for recorded in GameOfLifeGun.frames {
        #expect((0..<40).allSatisfy { recorded[$0] >> 13 == 0 })
        #expect(liveCount(recorded) >= 36)
      }
    }

    @Test func gunReplaysItsRecordingAndReleasesAGlider() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      try harness.fillSim { _, _ in false }
      let origin = SIMD2(4, 3)
      #expect(renderer.startGun(at: origin, orientation: 0))
      var source = try #require(renderer.simA)
      var target = try #require(renderer.simB)
      let steps = 41
      for batchStart in stride(from: 0, to: steps, by: 6) {
        try harness.frame { encoder in
          for _ in batchStart..<min(batchStart + 6, steps) {
            var params = harness.lifeParams()
            renderer.advanceGun(mid: 0, into: &params)
            renderer.encodeStep(encoder: encoder, simA: source, simB: target, params: params)
            swap(&source, &target)
          }
        }
      }
      try harness.finish()

      let live = harness.liveCells(of: source)
      let recorded = GameOfLifeGun.frame(step: steps - 1)
      var window = Set<SIMD2<Int>>()
      for row in 0..<GameOfLifeGun.windowHeight {
        for column in 0..<GameOfLifeGun.windowWidth where recorded[row] >> UInt32(column) & 1 == 1 {
          window.insert(SIMD2(origin.x + column, origin.y + row))
        }
      }
      let escaped = live.subtracting(window)
      #expect(window.isSubset(of: live))
      #expect(escaped.count == 5)
      #expect(escaped.allSatisfy { (18...20).contains($0.x) && (30...32).contains($0.y) })
    }

    @Test func gunRunsForItsLifetimeThenRestsAndNeedsRoom() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      #expect(renderer.startGun(at: SIMD2(0, 0), orientation: 4))
      #expect(renderer.gun.run?.stamp.transform == GameOfLifePattern.exactFlag)
      for _ in 0..<GameOfLifeGun.lifetimeSteps {
        var params = harness.lifeParams()
        renderer.advanceGun(mid: 0, into: &params)
        #expect(params.gunStamp.width == 13)
      }
      #expect(renderer.gun.run == nil)
      #expect(renderer.gun.cooldownSteps == GameOfLifeGun.cooldownSteps)
      var idle = harness.lifeParams()
      renderer.advanceGun(mid: 1, into: &idle)
      #expect(idle.gunStamp.width == 0)
      #expect(renderer.gun.cooldownSteps == GameOfLifeGun.cooldownSteps - 1)

      renderer.simWidth = 12
      #expect(!renderer.startGun(at: SIMD2(0, 0), orientation: 0))
      #expect(!GameOfLifeGun.shouldStart(mid: 0.3) { 0 })
      #expect(GameOfLifeGun.shouldStart(mid: 1) { 0.002 })
    }

    @Test func gunStartsByItselfOnALuckyRollAndNotOnAnUnluckyOne() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      var unlucky = harness.lifeParams()
      renderer.advanceGun(mid: 1, into: &unlucky) { 1 }
      #expect(renderer.gun.run == nil && unlucky.gunStamp.width == 0)

      var lucky = harness.lifeParams()
      renderer.advanceGun(mid: 1, into: &lucky) { 0 }
      let run = try #require(renderer.gun.run)
      #expect(run.step == 1)
      #expect(lucky.gunStamp.width == UInt32(GameOfLifeGun.windowWidth))
      #expect(lucky.gunStamp.transform & GameOfLifePattern.exactFlag != 0)
      #expect(lucky.gunStamp.transform & 4 == 0)
      for row in 0..<GameOfLifeGun.windowHeight {
        #expect(lucky.gunStamp.rows[row] == GameOfLifeGun.frames[0][row])
      }
    }

    @Test func loudBassStampsPatternsAndARunningGunFeedsEveryStep() async throws {
      let harness = try await GameOfLifeRendererHarness()
      let renderer = harness.renderer
      #expect(renderer.startGun(at: SIMD2(0, 0), orientation: 4))
      var steps = 0
      var stamped = 0
      var gunSteps = 0
      for _ in 0..<240 {
        harness.clock.advance(by: 1.0 / 60.0)
        let (shouldStep, params) = renderer.updateAudioAndParams(bass: 1, mid: 0, high: 0)
        guard shouldStep else {
          #expect(params.stamp.width == 0 && params.gunStamp.width == 0)
          continue
        }
        renderer.stepAccumulator = 0
        steps += 1
        if params.stamp.width > 0 { stamped += 1 }
        if params.gunStamp.width == UInt32(GameOfLifeGun.windowWidth) { gunSteps += 1 }
      }
      #expect(steps >= 30)
      #expect(stamped > 0 && stamped < steps)
      #expect(gunSteps == steps)
    }

    @Test func stepFollowsTheRulesInTheLastPartialThreadgroup() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { column, row in row == 40 && (18...20).contains(column) }
      let live = try step(harness, params: harness.lifeParams())
      #expect(live == [SIMD2(19, 39), SIMD2(19, 40), SIMD2(19, 41)])
    }

    @Test func lineLoadTracksTheLiveShare() async throws {
      let harness = try await GameOfLifeRendererHarness()
      try harness.fillCheckerboard()
      let load = try harness.runLineLoad()
      #expect(abs(load[2][2] - 0.5) < 1e-5)
    }

    @Test func crowdedBoardStopsTheBassSprinkles() async throws {
      for crowded in [false, true] {
        let harness = try await GameOfLifeRendererHarness()
        try harness.fillSim { _, _ in false }
        if crowded {
          let lineLoad = try #require(harness.renderer.lineLoadTexture)
          var share: Float = 0.5
          lineLoad.replace(region: MTLRegionMake2D(2, 2, 1, 1), mipmapLevel: 0, withBytes: &share, bytesPerRow: 4)
        }
        var params = harness.lifeParams()
        params.bass = 1
        params.spawnRate = 1
        let live = try step(harness, params: params)
        if crowded {
          #expect(live.isEmpty)
        } else {
          #expect(live.count > 1000)
        }
      }
    }

    @Test func crowdLimitRisesWithLoudness() async throws {
      #expect(abs(GameOfLifeRenderer.crowdLimit(loudness: 0) - 0.10) < 1e-6)
      #expect(abs(GameOfLifeRenderer.crowdLimit(loudness: 0.5) - 0.175) < 1e-6)
      #expect(abs(GameOfLifeRenderer.crowdLimit(loudness: 2) - 0.40) < 1e-6)

      let harness = try await GameOfLifeRendererHarness()
      try harness.fillSim { _, _ in false }
      let lineLoad = try #require(harness.renderer.lineLoadTexture)
      var share: Float = 0.3
      lineLoad.replace(region: MTLRegionMake2D(2, 2, 1, 1), mipmapLevel: 0, withBytes: &share, bytesPerRow: 4)
      var params = harness.lifeParams()
      params.bass = 1
      params.spawnRate = 1
      params.crowdLimit = 0.4
      #expect(try step(harness, params: params).count > 300)
    }

    @Test func pickFollowsTheBands() {
      func pick(bass: Float, mid: Float, high: Float, rolls: [Float]) -> GameOfLifePattern? {
        var remaining = rolls[...]
        return GameOfLifePattern.pick(bass: bass, mid: mid, high: high) { remaining.popFirst() ?? 1 }
      }
      #expect(pick(bass: 0, mid: 0, high: 0, rolls: [0, 0, 0]) == nil)
      #expect(pick(bass: 1, mid: 0, high: 0, rolls: [0, 0.5])?.width == GameOfLifePattern.glider.width)
      #expect(pick(bass: 1, mid: 0, high: 0, rolls: [0, 0.01])?.rows[1] == GameOfLifePattern.rPentomino.rows[1])
      #expect(pick(bass: 1, mid: 0, high: 0, rolls: [0, 0.9, 0.9])?.width == 7)
      #expect(pick(bass: 0, mid: 1, high: 0, rolls: [0, 0, 0])?.width == 13)
      #expect(pick(bass: 0, mid: 1, high: 0, rolls: [0, 0, 0.9])?.width == 10)
      #expect(pick(bass: 0, mid: 0, high: 1, rolls: [0, 0, 0, 0.9])?.height == 4)
    }
  }
}

#endif
