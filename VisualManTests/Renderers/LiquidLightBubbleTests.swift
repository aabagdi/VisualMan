//
//  LiquidLightBubbleTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/26/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightBubbleTests {
    private func population(_ renderer: LiquidLightRenderer, onlyAlive: Bool = true) throws -> [LiquidBubble] {
      let source = renderer.bubbles.population[0]
      let copy = try #require(renderer.device.makeBuffer(length: source.length, options: .storageModeShared))
      renderer.residencySet.addAllocation(copy)
      renderer.residencySet.commit()
      let encoder = try GPUTextureTransfer.beginFrame(of: renderer)
      encoder.barrier(afterQueueStages: .dispatch, beforeStages: .blit)
      encoder.copy(sourceBuffer: source, sourceOffset: 0, destinationBuffer: copy, destinationOffset: 0,
                   size: source.length)
      encoder.endEncoding()
      renderer.commitCompute()
      try GPUTextureTransfer.waitForFrames(of: renderer)
      let all = copy.contents().bindMemory(to: LiquidBubble.self, capacity: LiquidLightRenderer.bubbleCount)
      return (0..<LiquidLightRenderer.bubbleCount).map { all[$0] }
        .filter { !onlyAlive || ($0.life > 0 && $0.age < $0.life) }
    }

    private func shownRadius(_ bubble: LiquidBubble) -> Float {
      let growth = min(1, max(0, bubble.age / 0.9))
      return bubble.radius * growth * growth * (3 - 2 * growth)
    }

    private func distance(_ first: SIMD2<Float>, _ second: SIMD2<Float>) -> Float {
      let offset = first - second
      return (offset * offset).sum().squareRoot()
    }

    @Test func bubblesStayApartAndInsideTheDish() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(240, audio: SIMD3(0.3, 0.3, 0.5))
      let bubbles = try population(renderer)
      #expect(bubbles.count > 60, "only \(bubbles.count) bubbles")
      let half = renderer.dishExtent / 2
      var crowded = 0
      for (index, bubble) in bubbles.enumerated() where bubble.host == 0 {
        let radius = shownRadius(bubble)
        #expect(bubble.position.x.isFinite && bubble.position.y.isFinite)
        #expect(distance(bubble.position, .zero) <= LiquidLightRenderer.floorRadius - radius + 1e-3)
        #expect(abs(bubble.position.x) <= half.x + 1e-3 && abs(bubble.position.y) <= half.y + 1e-3)
        for other in bubbles[(index + 1)...]
        where other.host == 0
          && distance(bubble.position, other.position) < 0.7 * (radius + shownRadius(other)) { crowded += 1 }
      }
      #expect(crowded < bubbles.count / 12, "\(crowded) overlapping pairs among \(bubbles.count)")
    }

    @Test func bubblesFloatUphillButStayInTheLiquid() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      renderer.setTilt(SIMD2(0, -0.6))
      _ = try harness.renderFrames(420)
      let bubbles = try population(renderer)
      let surface = try #require(renderer.waveTextures).now
      let depths = channel(try harness.transfer.floats(of: surface), 0, of: 4)
      let stranded = bubbles.count { bubble in
        let place = (bubble.position / renderer.dishExtent + 0.5) * SIMD2(Float(surface.width), Float(surface.height))
        let column = min(surface.width - 1, max(0, Int(place.x)))
        let row = min(surface.height - 1, max(0, Int(place.y)))
        return depths[row * surface.width + column] < 0.05
      }
      #expect(bubbles.count > 20, "only \(bubbles.count) bubbles")
      #expect(stranded * 8 < bubbles.count, "\(stranded) of \(bubbles.count) sit on dry glass")
    }

    @Test func aBubbleAppearsWhereItIsBlownAndLaterPops() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(2)
      let slot = renderer.bubbles.nextSlot
      renderer.bubbles.fizz = 0
      renderer.bubbles.pending = [SIMD4(0.05, 0.1, 0.016, 1.5)]
      _ = try harness.renderFrames(1)
      #expect(renderer.bubbles.nextSlot == (slot + 1) % LiquidLightRenderer.bubbleCount)
      let born = try population(renderer).filter { abs($0.life - 1.5) < 1e-6 }
      #expect(born.count == 1)
      #expect(distance(try #require(born.first).position, SIMD2(0.05, 0.1)) < 0.02)
      _ = try harness.renderFrames(120)
      #expect(try population(renderer).allSatisfy { abs($0.life - 1.5) > 1e-6 })
    }

    @Test func bubblesComeInManySizesShapesAndTints() async throws {
      let harness = try await LiquidLightRendererHarness()
      _ = try harness.renderFrames(2)
      let bubbles = try population(harness.renderer)
      let radii = bubbles.map(\.radius)
      let total = Float(bubbles.count)
      let long = Float(bubbles.count { $0.halfLength > 0.55 * $0.radius }) / total
      let round = Float(bubbles.count { $0.halfLength == 0 }) / total
      #expect(try #require(radii.max()) > 4 * (try #require(radii.min())))
      #expect(long > 0.03 && long < 0.3, "\(long) of the bubbles are long")
      #expect(round > 0.4 && round < 0.85, "\(round) of the bubbles are round")
      #expect(Set(bubbles.map { Int($0.tint * 8) }).count >= 6)
      #expect(bubbles.contains { $0.wobble > 0 } && bubbles.contains { $0.wobble == 0 })
    }

    @Test func bigDropletsSwallowSmallOnesAndKeepThem() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      var swallowed = 0
      for _ in 0..<6 {
        _ = try harness.renderFrames(100, audio: SIMD3(0.3, 0.6, 0.6))
        let bubbles = try population(renderer, onlyAlive: false)
        for guest in bubbles where guest.host > 0 && guest.life > 0 && guest.age < guest.life {
          let host = bubbles[Int(guest.host) - 1]
          guard host.life > 0, host.age < host.life else { continue }
          let reach = host.radius + host.halfLength + guest.radius + guest.halfLength
          #expect(distance(guest.position, host.position) < reach * 1.2 + 0.01)
          #expect(guest.radius < host.radius)
          swallowed += 1
        }
      }
      #expect(swallowed > 0)
    }
  }
}

#endif
