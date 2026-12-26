//
//  LiquidLightStirTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import CoreGraphics
import Metal
import Testing
@testable import VisualMan

private final class FakeFinger {}

private struct StirredDish {
  let harness: LiquidLightRendererHarness
  let phase: MTLTexture
  let scratch: MTLTexture
}

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightStirTests {
    private static let width = 192
    private static let height = 384

    private func makeDish() async throws -> StirredDish {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: Self.width, height: Self.height)
      harness.renderer.frameDt = 1.0 / 60.0
      return StirredDish(harness: harness, phase: phase, scratch: scratch)
    }

    private func touch(_ finger: FakeFinger, _ positionX: Double, _ positionY: Double) -> VisualizerTouch {
      VisualizerTouch(id: ObjectIdentifier(finger), position: CGPoint(x: positionX, y: positionY),
                      radius: 0.05, pressure: 0.2)
    }

    private func run(_ dish: StirredDish) throws {
      let renderer = dish.harness.renderer
      renderer.updateStirring()
      let resting = try #require(renderer.ensureWaveTextures())
      try dish.harness.frame { encoder in
        let waves = renderer.stepWaves(encoder: encoder, textures: resting)
        renderer.stirPhase(encoder: encoder, phase: dish.phase, scratch: dish.scratch, waves: waves)
      }
    }

    private func drag(_ dish: StirredDish, finger: FakeFinger, from start: SIMD2<Double>, to end: SIMD2<Double>,
                      frames: Int) throws {
      for frame in 0...frames {
        let position = start + (end - start) * Double(frame) / Double(frames)
        dish.harness.renderer.setTouches([touch(finger, position.x, position.y)])
        try run(dish)
      }
    }

    private func uploadDisc(_ dish: StirredDish, radius: Float) throws {
      let values = (0..<(Self.width * Self.height)).flatMap { index -> [Float] in
        let offsetX = Float(index % Self.width) + 0.5 - Float(Self.width) / 2
        let offsetY = Float(index / Self.width) + 0.5 - Float(Self.height) / 2
        return [Float](repeating: tanh(radius - (offsetX * offsetX + offsetY * offsetY).squareRoot()), count: 4)
      }
      try dish.harness.transfer.upload(values, to: dish.phase)
    }

    private func centre(_ dish: StirredDish) throws -> SIMD2<Float> {
      var total: Float = 0
      var weighted = SIMD2<Float>.zero
      for (index, phi) in channel(try dish.harness.transfer.floats(of: dish.phase), 0, of: 4).enumerated() {
        let dye = (phi + 1) / 2
        total += dye
        weighted += SIMD2(Float(index % Self.width) + 0.5, Float(index / Self.width) + 0.5) * dye
      }
      return weighted / total - SIMD2(Float(Self.width), Float(Self.height)) / 2
    }

    @Test func draggingThroughABlobCarriesDyeAlongWithTheFinger() async throws {
      let dish = try await makeDish()
      let finger = FakeFinger()
      try uploadDisc(dish, radius: 14)
      try drag(dish, finger: finger, from: SIMD2(0.35, 0.5), to: SIMD2(0.8, 0.5), frames: 30)
      let moved = try centre(dish)
      #expect(moved.x > 2, "dye only moved \(moved.x) cells")
      #expect(abs(moved.y) < 0.5)
    }

    @Test func stirringKeepsTheAmountOfEachDye() async throws {
      let dish = try await makeDish()
      let finger = FakeFinger()
      try dish.harness.seed(dish.phase)
      let before = try dish.harness.layerMeans(dish.phase)
      for lap in 0..<120 {
        let angle = Double(lap) * 0.15
        dish.harness.renderer.setTouches([touch(finger, 0.5 + 0.3 * cos(angle), 0.5 + 0.15 * sin(angle))])
        try run(dish)
      }
      let after = try dish.harness.layerMeans(dish.phase)
      for layer in 0..<4 {
        #expect(abs(after[layer] - before[layer]) < 0.02, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }

    @Test func aRestingFingerLeavesTheDyeAlone() async throws {
      let dish = try await makeDish()
      let finger = FakeFinger()
      try dish.harness.seed(dish.phase)
      let before = try dish.harness.transfer.floats(of: dish.phase)
      for _ in 0..<10 {
        dish.harness.renderer.setTouches([touch(finger, 0.4, 0.6)])
        try run(dish)
      }
      #expect(try dish.harness.transfer.floats(of: dish.phase) == before)
      #expect(dish.harness.renderer.stirred == 0)
    }

    @Test func theLiquidKeepsMovingAfterTheFingerLifts() async throws {
      let dish = try await makeDish()
      let renderer = dish.harness.renderer
      try drag(dish, finger: FakeFinger(), from: SIMD2(0.2, 0.5), to: SIMD2(0.6, 0.5), frames: 25)
      renderer.setTouches([])
      for _ in 0..<6 { try run(dish) }
      #expect(renderer.fingers.isEmpty)
      let waves = try #require(renderer.waveTextures)
      let drift = try dish.harness.transfer.floats(of: waves.drift)
      let cell = (waves.drift.height / 2) * waves.drift.width + Int(Float(waves.drift.width) * 0.6)
      #expect(drift[cell * 2] > 0.01, "wake died at once: \(drift[cell * 2])")
    }

    @Test func fingersStayInsideTheDishAndExtraOnesAreIgnored() async throws {
      let renderer = try await makeDish().harness.renderer
      let fakes = (0..<6).map { _ in FakeFinger() }
      renderer.setTouches(fakes.enumerated().map { touch($0.element, 0.5, Double($0.offset) * 0.2) })
      #expect(renderer.fingers.count == LiquidLightRenderer.maxStirringFingers)
      #expect(renderer.pendingImpacts.count == LiquidLightRenderer.maxStirringFingers)
      for finger in renderer.fingers {
        #expect((finger.tip * finger.tip).sum().squareRoot() < LiquidLightRenderer.apertureRadius)
      }
      renderer.setTouches([])
      #expect(renderer.fingers.isEmpty)
    }

    @Test func wildSwipingStaysFinite() async throws {
      let dish = try await makeDish()
      let finger = FakeFinger()
      try dish.harness.seed(dish.phase)
      for swipe in 0..<40 {
        let side = swipe.isMultiple(of: 2) ? 0.02 : 0.98
        dish.harness.renderer.setTouches([touch(finger, side, 0.2 + Double(swipe % 7) * 0.1)])
        for _ in 0..<3 { try run(dish) }
      }
      let phase = try dish.harness.transfer.floats(of: dish.phase)
      #expect(phase.allSatisfy { $0.isFinite && abs($0) <= 1.0001 })
      let state = try #require(dish.harness.renderer.waveTextures).state[0]
      #expect(try dish.harness.transfer.floats(of: state).allSatisfy { $0.isFinite && $0 < 8 })
    }
  }
}

#endif
