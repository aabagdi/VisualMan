//
//  LiquidLightWaveTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightWaveTests {
    private static let rim = LiquidLightRenderer.apertureRadius
    private static let simWidth = 192
    private static let simHeight = 384

    private func dish() async throws -> LiquidLightRendererHarness {
      let harness = try await LiquidLightRendererHarness()
      harness.renderer.simWidth = Self.simWidth
      harness.renderer.simHeight = Self.simHeight
      harness.renderer.frameDt = 1.0 / 60.0
      return harness
    }

    private func drop(_ renderer: LiquidLightRenderer, at position: SIMD2<Float>, size: Float = 0.03) {
      renderer.pendingImpacts.append(LiquidLightRenderer.WaveImpact(position: position, size: size))
    }

    private func run(_ harness: LiquidLightRendererHarness, frames: Int, tilting: Bool = false) throws -> [Float] {
      let renderer = harness.renderer
      for _ in 0..<frames {
        if tilting { renderer.updateSlosh() }
        let resting = try #require(renderer.ensureWaveTextures())
        try harness.frame { _ = renderer.stepWaves(encoder: $0, textures: resting) }
      }
      let state = try #require(renderer.waveTextures).state[0]
      return channel(try harness.transfer.floats(of: state), 0, of: 4).map { $0 - 1 }
    }

    private var grid: (width: Int, height: Int) {
      LiquidLightRenderer.flowGridSize(simWidth: Self.simWidth, simHeight: Self.simHeight)
    }

    private func energyCentre(_ heights: [Float]) -> SIMD2<Float> {
      var total: Float = 0
      var weighted = SIMD2<Float>.zero
      for (index, height) in heights.enumerated() {
        let energy = height * height
        total += energy
        weighted += SIMD2(Float(index % grid.width) + 0.5, Float(index / grid.width) + 0.5) * energy
      }
      return weighted / total - SIMD2(Float(grid.width), Float(grid.height)) / 2
    }

    @Test func stillLiquidStaysFlat() async throws {
      let harness = try await dish()
      #expect(try run(harness, frames: 20).allSatisfy { abs($0) < 1e-5 })
    }

    @Test func ringsStayCentredWhereTheDropLandedWhileDropsSlide() async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      renderer.drops[0] = SIMD4(0, 0, renderer.wallClock, 0)
      drop(renderer, at: .zero)
      let early = energyCentre(try run(harness, frames: 6))
      renderer.slosh = SIMD2(0.5, 0)
      for _ in 0..<24 { renderer.runDropsDownhill() }
      renderer.slosh = .zero
      let late = energyCentre(try run(harness, frames: 24))
      #expect(renderer.drops[0].x > 0.05)
      #expect(abs(early.x) < 0.5 && abs(early.y) < 0.5)
      #expect(abs(late.x) < 0.5 && abs(late.y) < 0.5)
    }

    @Test func ringsPassThroughEachOther() async throws {
      let left = try await dish()
      let right = try await dish()
      let both = try await dish()
      let size: Float = 0.002
      drop(left.renderer, at: SIMD2(-0.08, 0), size: size)
      drop(right.renderer, at: SIMD2(0.08, 0.05), size: size)
      drop(both.renderer, at: SIMD2(-0.08, 0), size: size)
      drop(both.renderer, at: SIMD2(0.08, 0.05), size: size)
      let sum = zip(try run(left, frames: 45), try run(right, frames: 45)).map { $0 + $1 }
      let together = try run(both, frames: 45)
      let peak = together.map(abs).max() ?? 0
      let worst = zip(sum, together).map { abs($0 - $1) }.max() ?? 1
      #expect(peak > 1e-4)
      #expect(worst < peak * 0.05, "peak \(peak), worst difference \(worst)")
    }

    @Test func ringsBounceOffTheSideWall() async throws {
      let harness = try await dish()
      drop(harness.renderer, at: SIMD2(0.15, 0))
      let outgoing = energyCentre(try run(harness, frames: 12))
      let afterBounce = energyCentre(try run(harness, frames: 60))
      #expect(outgoing.x > 20)
      #expect(afterBounce.x < outgoing.x - 10, "\(outgoing.x) -> \(afterBounce.x)")
    }

    @Test func tiltedLiquidOvershootsAtTheLowWallThenSettlesThere() async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      renderer.setTilt(SIMD2(0, 0.5))
      var highest: Float = 0
      var lowestAfterwards: Float = .greatestFiniteMagnitude
      for _ in 0..<60 {
        let heights = try run(harness, frames: 6, tilting: true)
        let row = Int(Float(grid.height) * (0.5 - Self.rim * 0.9))
        let level = heights[row * grid.width + grid.width / 2]
        if level > highest {
          highest = level
          lowestAfterwards = level
        }
        lowestAfterwards = min(lowestAfterwards, level)
      }
      #expect(highest > 0.1, "only climbed \(highest)")
      #expect(lowestAfterwards > 0.2, "left the low wall while still tilted")
      #expect(lowestAfterwards < highest * 0.85, "never swung back: \(highest) -> \(lowestAfterwards)")
    }

    private func bulkCentre(_ heights: [Float]) -> SIMD2<Float> {
      var volume: Float = 0
      var weighted = SIMD2<Float>.zero
      for (index, height) in heights.enumerated() {
        let position = SIMD2(Float(index % grid.width) + 0.5, Float(index / grid.width) + 0.5)
          - SIMD2(Float(grid.width), Float(grid.height)) / 2
        guard (position * position).sum().squareRoot() < 0.95 * Self.rim * Float(grid.height) else { continue }
        volume += height + 1
        weighted += position * (height + 1)
      }
      return weighted / volume
    }

    @Test(arguments: [Float(6), -6])
    func spinningTheDishFlingsLiquidOutwardsThenItLevels(rate: Float) async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      func depth(_ heights: [Float], from inner: Float, to outer: Float) -> Float {
        let picked = heights.enumerated().filter { index, _ in
          let position = SIMD2(Float(index % grid.width) + 0.5, Float(index / grid.width) + 0.5)
            - SIMD2(Float(grid.width), Float(grid.height)) / 2
          let radius = (position * position).sum().squareRoot() / Float(grid.height)
          return radius >= inner * Self.rim && radius < outer * Self.rim
        }
        return mean(picked.map(\.element))
      }

      renderer.setTurn(DeviceTurn(rate: rate))
      _ = try run(harness, frames: 6, tilting: true)
      let drift = try harness.transfer.floats(of: try #require(renderer.waveTextures).drift)
      let above = ((grid.height / 2 - 30) * grid.width + grid.width / 2) * 4
      #expect(drift[above] * rate > 0, "the surface should lag behind the turn")

      let spinning = try run(harness, frames: 90, tilting: true)
      #expect(depth(spinning, from: 0.75, to: 0.95) > depth(spinning, from: 0, to: 0.25) + 0.2)
      renderer.setTurn(DeviceTurn())
      let settled = try run(harness, frames: 1200, tilting: true)
      #expect(abs(depth(settled, from: 0.75, to: 0.95) - depth(settled, from: 0, to: 0.25)) < 0.05)
    }

    @Test func aSharpTiltDrainsTheHighSideAndLevellingRefillsIt() async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      func dryShare(_ heights: [Float]) -> Float {
        let inside = heights.enumerated().filter { index, _ in
          let position = SIMD2(Float(index % grid.width) + 0.5, Float(index / grid.width) + 0.5)
            - SIMD2(Float(grid.width), Float(grid.height)) / 2
          return (position * position).sum().squareRoot() < 0.975 * Self.rim * Float(grid.height)
        }
        return Float(inside.count { $0.element < -0.85 }) / Float(inside.count)
      }
      renderer.setTilt(SIMD2(0, 0.7))
      let held = try run(harness, frames: 300, tilting: true)
      #expect(dryShare(held) > 0.3, "only \(dryShare(held)) of the dish drained")
      #expect(abs(mean(held)) < 0.02)
      renderer.setTilt(.zero)
      let levelled = try run(harness, frames: 900, tilting: true)
      #expect(dryShare(levelled) == 0)
      #expect(abs(mean(levelled)) < 0.02)
    }

    @Test func liquidKeepsMovingAfterTheTiltIsReversed() async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      renderer.setTilt(SIMD2(0, 0.5))
      let moving = bulkCentre(try run(harness, frames: 50, tilting: true)).y
      renderer.setTilt(SIMD2(0, -0.5))
      let coasting = bulkCentre(try run(harness, frames: 15, tilting: true)).y
      let turned = bulkCentre(try run(harness, frames: 120, tilting: true)).y
      #expect(moving < -1, "never got going: \(moving)")
      #expect(coasting < moving - 0.5, "stopped dead: \(moving) -> \(coasting)")
      #expect(turned > coasting + 5, "never came back: \(coasting) -> \(turned)")
    }

    @Test(arguments: [30, 60, 120])
    func violentShakingNeverExplodes(framesPerSecond: Int) async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      renderer.frameDt = 1 / Float(framesPerSecond)
      for shake in 0..<20 {
        let side: Float = shake % 2 == 0 ? 0.7 : -0.7
        renderer.setTilt(shake % 4 < 2 ? SIMD2(side, 0) : SIMD2(0, side))
        drop(renderer, at: SIMD2(0.1, -0.1), size: 0.07)
        let heights = try run(harness, frames: framesPerSecond * 2 / 5, tilting: true)
        #expect(heights.allSatisfy { $0.isFinite && $0 >= -1 && $0 < 8 })
        #expect(abs(mean(heights)) < 0.02)
      }
      renderer.setTilt(.zero)
      let settled = try run(harness, frames: framesPerSecond * 15, tilting: true)
      #expect((settled.map(abs).max() ?? 1) < 0.1)
    }

    @Test func resizingKeepsTheLiquidWhereItIs() async throws {
      let harness = try await dish()
      let renderer = harness.renderer
      renderer.setTilt(SIMD2(0, 0.5))
      let before = bulkCentre(try run(harness, frames: 90, tilting: true)).y / Float(grid.height)
      renderer.simWidth = 128
      renderer.simHeight = 256
      let resting = try #require(renderer.ensureWaveTextures())
      renderer.frameDt = 0
      try harness.frame { _ = renderer.stepWaves(encoder: $0, textures: resting) }
      let state = try #require(renderer.waveTextures).state[0]
      let depths = channel(try harness.transfer.floats(of: state), 0, of: 4)
      var volume: Float = 0
      var weighted: Float = 0
      for (index, depth) in depths.enumerated() {
        let position = SIMD2(Float(index % state.width) + 0.5 - Float(state.width) / 2,
                             Float(index / state.width) + 0.5 - Float(state.height) / 2)
        guard (position * position).sum().squareRoot() < 0.95 * Self.rim * Float(state.height) else { continue }
        volume += depth
        weighted += position.y * depth
      }
      let after = weighted / volume / Float(state.height)
      #expect(before < -0.02)
      #expect(abs(after - before) < 0.01, "\(before) -> \(after)")
    }
  }
}

#endif
