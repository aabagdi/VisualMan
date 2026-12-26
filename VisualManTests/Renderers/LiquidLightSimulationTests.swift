//
//  LiquidLightSimulationTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightSimulationTests {
    @Test func seedLaysDownSharpInterfacesInEveryLayer() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (phase, _) = try harness.makePhaseTextures(width: 64, height: 96)
      try harness.seed(phase)
      let values = try harness.transfer.floats(of: phase)
      for layer in 0..<4 {
        let field = channel(values, layer, of: 4)
        #expect(field.allSatisfy { $0.isFinite && abs($0) <= 1.0001 })
        #expect(field.contains { $0 > 0.9 }, "layer \(layer) has no oil")
        #expect(field.contains { $0 < -0.9 }, "layer \(layer) has no water")
        let interface = field.filter { abs($0) < 0.5 }.count
        #expect(Float(interface) / Float(field.count) < 0.25, "layer \(layer) is mostly interface")
      }
    }

    @Test func reductionAveragesTheDoubleWellDerivative() async throws {
      let harness = try await LiquidLightRendererHarness()
      let width = 50
      let height = 37
      let (phase, _) = try harness.makePhaseTextures(width: width, height: height)
      var values = [Float]()
      for row in 0..<height {
        for column in 0..<width {
          let fractionX = Float(column) / Float(width)
          let fractionY = Float(row) / Float(height)
          values += [sin(6.1 * fractionX + 2.3 * fractionY), 0.8 * cos(4.7 * fractionY), fractionX - fractionY, 0.35]
        }
      }
      values = values.map { Float(Float16($0)) }
      try harness.transfer.upload(values, to: phase)
      try harness.frame { harness.renderer.reduceMassMultiplier(encoder: $0, phase: phase) }
      let lambda = try harness.transfer.floats(of: harness.renderer.lambdaBuffer, count: 4)
      for layer in 0..<4 {
        let expected = mean(channel(values, layer, of: 4).map { $0 * $0 * $0 - $0 })
        #expect(abs(lambda[layer] - expected) < 1e-4, "layer \(layer): \(lambda[layer]) vs \(expected)")
      }
    }

    @Test func relaxationConservesEachLayersOil() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: 64, height: 96, format: .rgba32Float)
      try harness.seed(phase)
      let before = try harness.layerMeans(phase)
      let after = try harness.layerMeans(harness.relax(from: phase, scratch: scratch, steps: 150))
      for layer in 0..<4 {
        #expect(abs(after[layer] - before[layer]) < 4e-3, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }

    @Test func relaxationConservesEachLayersOilInTheShippedHalfFloatFormat() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: 64, height: 96)
      #expect(phase.pixelFormat == .rgba16Float)
      try harness.seed(phase)
      let before = try harness.layerMeans(phase)
      let after = try harness.layerMeans(harness.relax(from: phase, scratch: scratch, steps: 1200))
      for layer in 0..<4 {
        #expect(abs(after[layer] - before[layer]) < 1e-3, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }

    @Test func noisyMixtureSeparatesIntoOilAndWater() async throws {
      let harness = try await LiquidLightRendererHarness()
      let width = 48
      let height = 48
      let (phase, scratch) = try harness.makePhaseTextures(width: width, height: height, format: .rgba32Float)
      var state: UInt64 = 0x9E37_79B9_7F4A_7C15
      func noise() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float(state >> 40) / Float(1 << 24) - 0.5
      }
      let values = (0..<(width * height * 4)).map { _ in 0.3 * noise() }
      try harness.transfer.upload(values, to: phase)
      let beforeMeans = try harness.layerMeans(phase)
      let result = try harness.relax(from: phase, scratch: scratch, steps: 400)
      let after = try harness.transfer.floats(of: result)
      let afterMeans = (0..<4).map { mean(channel(after, $0, of: 4)) }
      let kernelPhaseClamp: Float = 1.25
      let settledWellOvershoot: Float = 1.05
      for layer in 0..<4 {
        let field = channel(after, layer, of: 4)
        #expect(field.allSatisfy { $0.isFinite && abs($0) <= kernelPhaseClamp })
        #expect(field.allSatisfy { abs($0) <= settledWellOvershoot }, "layer \(layer) overshot the wells")
        #expect(mean(field.map(abs)) > 0.6, "layer \(layer) stayed mixed")
        #expect(abs(afterMeans[layer] - beforeMeans[layer]) < 1e-2)
      }
    }

    @Test func relaxingASettledFlatFieldChangesNothing() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: 40, height: 40)
      let values = [Float]((0..<(40 * 40)).map { _ -> [Float] in [1, -1, 1, -1] }.joined())
      try harness.transfer.upload(values, to: phase)
      let result = try harness.relax(from: phase, scratch: scratch, steps: 20)
      let after = try harness.transfer.floats(of: result)
      #expect(zip(after, values).allSatisfy { abs($0 - $1) < 1e-3 })
    }

    @Test func frameRendersAtTheRenderScaleWithFiniteLight() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      let output = try harness.renderFrames(12, audio: SIMD3(0.6, 0.4, 0.3))
      let width = Int((Float(LiquidLightRendererHarness.drawableWidth) * LiquidLightRenderer.renderScale).rounded())
      let height = Int((Float(LiquidLightRendererHarness.drawableHeight) * LiquidLightRenderer.renderScale).rounded())
      #expect(output.width == width && output.height == height)
      #expect(output.pixelFormat == .rgba16Float)
      #expect(renderer.simWidth == 48 && renderer.simHeight == 72)
      #expect(renderer.sharedEvent.signaledValue == renderer.frameNumber)

      let pixels = try harness.transfer.floats(of: output)
      #expect(pixels.allSatisfy { $0.isFinite && $0 >= -1e-3 })
      #expect(pixels.max() ?? 0 <= LiquidLightRenderer.maxHeadroom + 0.05)
      let center = ((height / 2) * width + width / 2) * 4
      #expect(pixels[center] + pixels[center + 1] + pixels[center + 2] > 0.05, "beam centre is dark")
    }

    @Test func sameAspectResizeCarriesThePhaseOver() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(3)
      let oldPhase = try #require(renderer.frameTextures?.phase[0])

      let flowCount = try #require(renderer.flowTextures).all.count
      _ = try #require(renderer.ensureFrameTextures(width: 150, height: 225))
      #expect(renderer.phaseCarryOver === oldPhase)
      #expect(renderer.simValid)
      #expect(renderer.pendingTextureReleases.count == 6 + flowCount)

      _ = try harness.renderFrames(1, width: 200, height: 300)
      _ = try #require(renderer.ensureFrameTextures(width: 225, height: 150))
      #expect(renderer.phaseCarryOver == nil)
      #expect(!renderer.simValid)

      _ = try harness.renderFrames(2)
      renderer.drainPendingReleases(&renderer.pendingTextureReleases)
      #expect(renderer.pendingTextureReleases.isEmpty)
    }

    @Test func resampleCarriesEachLayerToANewSizeWithoutChangingItsOil() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (small, scratch) = try harness.makePhaseTextures(width: 64, height: 96)
      try harness.seed(small)
      let settled = try harness.relax(from: small, scratch: scratch, steps: 30)
      let before = try harness.layerMeans(settled)

      let (large, _) = try harness.makePhaseTextures(width: 80, height: 120)
      try harness.frame { harness.renderer.resamplePhase(encoder: $0, phaseIn: settled, phaseOut: large) }
      let values = try harness.transfer.floats(of: large)
      #expect(values.allSatisfy { $0.isFinite && abs($0) <= 1.0001 })
      let after = try harness.layerMeans(large)
      for layer in 0..<4 {
        #expect(abs(after[layer] - before[layer]) < 0.02, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }

    @Test func resizedFrameResamplesTheCarriedPhaseAndKeepsRendering() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(3)
      let oldPhase = try #require(renderer.frameTextures?.phase[0])
      let before = try harness.layerMeans(oldPhase)

      let output = try harness.renderFrames(1, width: 150, height: 225)
      #expect(renderer.phaseCarryOver == nil && renderer.simValid)
      #expect(renderer.simWidth < 48 && renderer.simHeight < 72)
      #expect(try harness.transfer.floats(of: output).allSatisfy { $0.isFinite })
      let phases = try #require(renderer.frameTextures?.phase)
      for phase in phases {
        #expect(phase.width == renderer.simWidth && phase.height == renderer.simHeight)
      }
      let carried = try phases.map { try harness.layerMeans($0) }
      #expect(carried.contains { means in (0..<4).allSatisfy { abs(means[$0] - before[$0]) < 0.05 } })
    }

    @Test func largeUpscaleReseedsInsteadOfStretching() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(2)
      _ = try #require(renderer.ensureFrameTextures(width: 240, height: 360))
      #expect(renderer.phaseCarryOver == nil)
      #expect(!renderer.simValid)
    }
  }
}

extension BaseSuite.LiquidLightSimulationTests {
  @Test func dyeOutsideTheRimNeverComesIn() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    let width = 96
    let height = 192
    let (phase, scratch) = try harness.makePhaseTextures(width: width, height: height)
    renderer.frameDt = 1.0 / 60.0
    func radius(_ index: Int) -> Float {
      let offsetX = Float(index % width) + 0.5 - Float(width) / 2
      let offsetY = Float(index / width) + 0.5 - Float(height) / 2
      return (offsetX * offsetX + offsetY * offsetY).squareRoot() / Float(height)
    }
    let rim = LiquidLightRenderer.apertureRadius
    let values = (0..<(width * height)).flatMap { index in
      [Float](repeating: radius(index) > rim + 0.015 ? 1 : -1, count: 4)
    }
    try harness.transfer.upload(values, to: phase)
    renderer.setTilt(SIMD2(0.3, 0.7))
    var (src, dst) = (phase, scratch)
    for _ in 0..<240 {
      try harness.frame {
        renderer.advectPhase(encoder: $0, phaseIn: src, phaseOut: dst, audio: SIMD3(0.8, 0.8, 0.8))
      }
      swap(&src, &dst)
    }
    let after = try harness.transfer.floats(of: src)
    let entered = after.indices.count { radius($0 / 4) < rim && after[$0] > -0.9 }
    #expect(entered == 0)
  }

  @Test func dyeStopsShortOfTheGlassAndStaysWholeInside() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    let width = 362
    let height = 787
    let (phase, scratch) = try harness.makePhaseTextures(width: width, height: height)
    renderer.frameDt = 1.0 / 60.0
    try harness.transfer.upload([Float](repeating: 1, count: width * height * 4), to: phase)
    try harness.frame { renderer.advectPhase(encoder: $0, phaseIn: phase, phaseOut: scratch, audio: .zero) }
    let values = channel(try harness.transfer.floats(of: scratch), 0, of: 4)
    let floor = LiquidLightRenderer.floorRadius * Float(height)
    #expect(values.allSatisfy { $0.isFinite })
    for (index, phi) in values.enumerated() {
      let offsetX = Float(index % width) + 0.5 - Float(width) / 2
      let offsetY = Float(index / width) + 0.5 - Float(height) / 2
      let radius = (offsetX * offsetX + offsetY * offsetY).squareRoot()
      if radius > floor + 4 { #expect(phi < -0.99) }
      if radius < floor - 6 { #expect(phi > 0.98) }
    }
  }

  @Test func turningAnUprightPhonePullsTowardsTheEdgeThatIsNowLowest() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0
    renderer.setTurn(DeviceTurn(rate: 0, down: SIMD2(0, 1)))
    for _ in 0..<60 { renderer.updateSlosh() }
    #expect(renderer.slosh == .zero, "a phone held still must stay level")

    renderer.setTurn(DeviceTurn(rate: 3, down: SIMD2(1, 0)))
    for _ in 0..<30 { renderer.updateSlosh() }
    renderer.setTurn(DeviceTurn(rate: 0, down: SIMD2(1, 0)))
    for _ in 0..<120 { renderer.updateSlosh() }
    #expect(renderer.slosh.x > 0.4 && abs(renderer.slosh.y) < 0.02)
  }

  @Test func dripsOnlyLandWhereThereIsLiquid() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    var landed = 0
    for swing in 0..<8 {
      renderer.setTilt(swing.isMultiple(of: 2) ? SIMD2(0.5, -0.5) : SIMD2(-0.5, 0.5))
      for _ in 0..<90 {
        let before = renderer.drops
        _ = try harness.renderFrames(1)
        for slot in before.indices where renderer.drops[slot].z > before[slot].z && renderer.drops[slot].z >= 0 {
          let drop = renderer.drops[slot]
          let surface = try #require(renderer.waveTextures).now
          let depths = channel(try harness.transfer.floats(of: surface), 0, of: 4)
          let column = Int((drop.x / renderer.dishExtent.x + 0.5) * Float(surface.width))
          let row = Int((drop.y / renderer.dishExtent.y + 0.5) * Float(surface.height))
          let depth = depths[row * surface.width + column]
          #expect(depth > 0.3, "a drip landed on glass \(depth) deep")
          landed += 1
        }
      }
    }
    #expect(landed >= 3, "only \(landed) drips")
  }
}

#endif
