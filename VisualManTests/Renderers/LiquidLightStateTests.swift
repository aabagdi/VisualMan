//
//  LiquidLightStateTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightStateTests {
    private func layoutSim(_ renderer: LiquidLightRenderer) {
      renderer.simWidth = 48
      renderer.simHeight = 72
    }

    @Test func resumeStartsSilentAndFadesTheAudioBackIn() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      let loud = SIMD3<Float>(0.8, 0.6, 0.4)
      for _ in 0..<30 { _ = harness.step(audio: loud) }
      renderer.prepareForResume()
      #expect(renderer.envelope == .zero && renderer.resumeFadeIn == 0)

      renderer.lastFrameTime = 0
      #expect(renderer.processAudio(bass: loud.x, mid: loud.y, high: loud.z) == .zero)
      #expect(renderer.frameDt == 0)

      var previous: Float = 0
      for _ in 0..<20 {
        let out = harness.step(audio: loud)
        #expect(out.x >= previous - 1e-5)
        #expect(out.x < renderer.envelope.x + 1e-5)
        previous = out.x
      }
      for _ in 0..<40 { _ = harness.step(audio: loud) }
      #expect(renderer.resumeFadeIn == 1)
      #expect(abs(harness.step(audio: loud).x - renderer.envelope.x) < 1e-5)
    }

    @Test func frameTimeIsClampedAndLongGapsResetTheEnvelope() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      _ = harness.step()
      _ = harness.step(frameDt: 0.1)
      #expect(abs(renderer.frameDt - 1.0 / 30.0) < 1e-6)
      _ = harness.step(frameDt: 0.001)
      #expect(abs(renderer.frameDt - 1.0 / 240.0) < 1e-6)
      _ = harness.step(frameDt: 1.0 / 90.0)
      #expect(renderer.frameDt == Float(harness.clock.lastGap))

      for _ in 0..<30 { _ = harness.step(audio: SIMD3(0.9, 0.9, 0.9)) }
      #expect(renderer.envelope.x > 0.5)
      _ = harness.step(audio: SIMD3(0.9, 0.9, 0.9), frameDt: 0.5)
      #expect(renderer.frameDt == 0)
      #expect(renderer.envelope == .zero)
      #expect(renderer.resumeSuppressionRemaining == LiquidLightRenderer.resumeFadeDuration)
      #expect(renderer.resumeFadeIn == 1)

      _ = harness.step(frameDt: 3)
      #expect(renderer.resumeFadeIn == 0)
    }

    @Test func envelopeAttacksFastAndDecaysSlowly() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      _ = harness.step()
      for _ in 0..<3 { _ = harness.step(audio: SIMD3(1, 0, 0)) }
      #expect(renderer.envelope.x > 0.9)
      for _ in 0..<3 { _ = harness.step() }
      #expect(renderer.envelope.x > 0.6)
      #expect(renderer.slowEnvelope.x < renderer.envelope.x)
    }

    @Test func outputCeilingEasesTowardTheCappedHeadroom() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      _ = harness.step()
      renderer.setDisplayHeadroom(6)
      var previous = renderer.outputCeiling
      for _ in 0..<300 {
        _ = harness.step()
        #expect(renderer.outputCeiling >= previous && renderer.outputCeiling <= LiquidLightRenderer.maxHeadroom)
        previous = renderer.outputCeiling
      }
      #expect(abs(renderer.outputCeiling - LiquidLightRenderer.maxHeadroom) < 0.01)
      renderer.setDisplayHeadroom(0.5)
      for _ in 0..<300 { _ = harness.step() }
      #expect(abs(renderer.outputCeiling - 1) < 0.01)
    }

    @Test func quietMusicStillDripsInsideTheBeam() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      _ = harness.step()
      var births = Set<Float>()
      for _ in 0..<(60 * 20) {
        _ = harness.step()
        for drop in renderer.drops where drop.z >= 0 { births.insert(drop.z) }
      }
      #expect(births.count >= 2)
      for drop in renderer.drops where drop.z >= 0 {
        #expect((drop.x * drop.x + drop.y * drop.y).squareRoot() <= LiquidLightRenderer.apertureRadius * 0.78 + 1e-4)
        #expect((0..<4).contains(Int(drop.w)))
      }
    }

    @Test func bassHitsDropOnlyAfterTheCooldownAndNeverDuringResume() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      layoutSim(renderer)
      _ = harness.step()
      for _ in 0..<60 { _ = harness.step() }
      renderer.nextDripWallTime = .infinity
      renderer.lastDropWallTime = -10

      _ = harness.step(audio: SIMD3(0.9, 0, 0))
      #expect(renderer.lastDropWallTime == renderer.wallClock)
      let firstHit = renderer.lastDropWallTime

      for _ in 0..<20 { _ = harness.step() }
      _ = harness.step(audio: SIMD3(0.9, 0, 0))
      #expect(renderer.lastDropWallTime == firstHit)

      renderer.lastDropWallTime = -10
      renderer.resumeSuppressionRemaining = 1
      for _ in 0..<20 { _ = harness.step() }
      _ = harness.step(audio: SIMD3(0.9, 0, 0))
      #expect(renderer.lastDropWallTime == -10)
    }

    @Test func dropsAgeOutAndReportTheirSizeInSimPixels() async throws {
      let renderer = try await LiquidLightRendererHarness().renderer
      layoutSim(renderer)
      renderer.wallClock = 10
      renderer.drops = [SIMD4(0.1, 0, 9, 2), SIMD4(0, 0, -1, 0), SIMD4(0, 0, 4, 1), SIMD4(0, 0.1, 10.5, 3)]
      renderer.dropSizes = [0.05, 0.05, 0.03, -0.02]
      renderer.dropSwellGains = [LiquidLightRenderer.sameColourSwellGain, 1, 1, 1]

      #expect(renderer.dropAge(0) == 1)
      #expect(renderer.dropAge(1) == nil)
      #expect(renderer.dropAge(2) == nil)
      #expect(renderer.dropAge(3) == nil)

      let state = renderer.dropStateUniforms()
      #expect(abs(state.state0.x - 0.05 * 72) < 1e-4 && state.state0.y == 1 && state.state0.z == 1)
      #expect(state.state0.w == LiquidLightRenderer.sameColourSwellGain)
      #expect(state.state1 == .zero && state.state2 == .zero)

      renderer.wallClock = 11
      let state3 = renderer.dropStateUniforms().state3
      #expect(abs(state3.x - 0.02 * 72) < 1e-4 && state3.y == -1)
      let ripples = renderer.rippleUniforms()
      #expect(ripples.ripple1.z == -1 && ripples.ripple2.z == -1)
      #expect(ripples.ripple3 == SIMD4(0, 0.1, 0.5, 0.02))
    }

    @Test func platesCrossfadeWithoutJumps() async throws {
      let renderer = try await LiquidLightRendererHarness().renderer
      let plates = LiquidLightRenderer.plates
      renderer.wallClock = 0
      let first = renderer.currentPlate()
      #expect(first.dyeA == LiquidLightRenderer.rotateHue(plates[0].dyeA, by: 0))

      var previous = first
      var largestStep: Float = 0
      var time: Float = 0
      while time < LiquidLightRenderer.plateDuration * 2 {
        time += 1.0 / 30.0
        renderer.wallClock = time
        let plate = renderer.currentPlate()
        let pairs = [(plate.dyeA, previous.dyeA), (plate.dyeC, previous.dyeC), (plate.water, previous.water)]
        for (current, earlier) in pairs {
          largestStep = max(largestStep, simd_length(current - earlier))
        }
        previous = plate
      }
      #expect(largestStep < 0.02)
    }

    @Test func hueRotationKeepsLumaAndRoundTrips() {
      let colour = SIMD4<Float>(0.5, 0.4, 0.3, 0.7)
      let luma = { (rgba: SIMD4<Float>) in 0.299 * rgba.x + 0.587 * rgba.y + 0.114 * rgba.z }
      #expect(simd_length(LiquidLightRenderer.rotateHue(colour, by: 0) - colour) < 3e-3)
      let turned = LiquidLightRenderer.rotateHue(colour, by: 0.3)
      #expect(abs(luma(turned) - luma(colour)) < 2e-3)
      #expect(turned.w == colour.w)
      #expect(simd_length(LiquidLightRenderer.rotateHue(turned, by: -0.3) - colour) < 5e-3)
      let clamped = LiquidLightRenderer.rotateHue(SIMD4(1, 0, 0, 0), by: 2)
      #expect(clamped.x >= 0.02 && clamped.y >= 0.02 && clamped.z >= 0.02 && clamped.x <= 1)
    }
  }
}

#endif
