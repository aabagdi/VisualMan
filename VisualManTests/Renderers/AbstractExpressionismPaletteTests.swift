//
//  AbstractExpressionismPaletteTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

private typealias Harness = AbstractExpressionismRendererHarness
private typealias Renderer = AbstractExpressionismRenderer

extension BaseSuite {
  @MainActor
  @Suite struct AbstractExpressionismPaletteTests {
    @Test func everySongPaletteHoldsFiveToSevenPigmentsAndNoWhite() {
      let white = Renderer.mixboxPigments.count - 1
      for seed in stride(from: Float(0), to: 1000, by: 4.37) {
        let weights = Renderer.makePigmentWeights(seed: seed)
        #expect(weights == Renderer.makePigmentWeights(seed: seed))
        #expect(weights[white] == 0)
        let onPalette = weights.filter { $0 >= 0.25 }.count
        let offPalette = weights.filter { $0 > 0 && $0 <= Renderer.offPaletteWeight }.count
        #expect((5...7).contains(onPalette), "seed \(seed): \(onPalette) pigments")
        #expect(onPalette + offPalette == Renderer.mixboxPigments.count - 1)
      }
    }

    @Test func songKeysSeedTheirOwnRepeatablePalette() async throws {
      let renderer = try await Harness().renderer
      renderer.beginSong(key: "Song A")
      let first = renderer.songSeed
      let weights = renderer.currentPigmentWeights()
      renderer.beginSong(key: "Song B")
      #expect(renderer.songSeed != first)
      #expect(renderer.currentPigmentWeights() != weights)
      renderer.beginSong(key: "Song A")
      #expect(renderer.songSeed == first && renderer.currentPigmentWeights() == weights)
    }

    @Test func brushesMostlyDrawFromTheSongPalette() async throws {
      let renderer = try await Harness().renderer
      let weights = renderer.currentPigmentWeights()
      var onPalette = 0
      let draws = 2000
      for draw in 0..<draws {
        let index = renderer.weightedPigmentIndex(nearHue: Float(draw % 100) / 100)
        #expect(Renderer.mixboxPigments[index].hue >= 0)
        if weights[index] >= 0.25 { onPalette += 1 }
      }
      #expect(Float(onPalette) / Float(draws) > 0.65, "\(onPalette) of \(draws) on palette")
    }

    @Test func whiteOnlyGoesOverExistingPaint() async throws {
      let renderer = try await Harness().renderer
      let spot = SIMD2<Float>(0.2, -0.1)
      #expect(!renderer.whiteAllowed(at: spot))
      for _ in 0..<500 {
        let colour = renderer.pickColorBiased(at: spot)
        #expect(SIMD3(colour.x, colour.y, colour.z) != Renderer.titaniumWhite.linearRgb)
      }
      renderer.depositDensity(at: spot)
      #expect(renderer.whiteAllowed(at: spot))
      #expect(!renderer.whiteAllowed(at: SIMD2(-0.4, 0.4)))
    }

    @Test func gridDecayAndStrokeOddsScaleWithFrameTime() async throws {
      let renderer = try await Harness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.densityGrid[0] = 1
      renderer.flowField[0] = SIMD2(1, 0)
      renderer.decayDensity()
      renderer.decayFlow()
      renderer.decayDensity()
      renderer.decayFlow()
      let twoShort = (renderer.densityGrid[0], renderer.flowField[0].x)
      let shortChance = renderer.perFrameChance(0.2)

      renderer.frameDt = 1.0 / 30.0
      renderer.densityGrid[0] = 1
      renderer.flowField[0] = SIMD2(1, 0)
      renderer.decayDensity()
      renderer.decayFlow()
      #expect(abs(renderer.densityGrid[0] - twoShort.0) < 1e-5)
      #expect(abs(renderer.flowField[0].x - twoShort.1) < 1e-5)
      #expect(abs((1 - renderer.perFrameChance(0.2)) - (1 - shortChance) * (1 - shortChance)) < 1e-5)
    }

    @Test func dryingRateFollowsThePaintTimestep() async throws {
      let renderer = try await Harness().renderer
      renderer.isPlaying = true
      renderer.paintDt = 1.0 / 60.0
      let short = renderer.buildFrameParams(smoothed: .zero, strokeCount: 0).canvas.w
      renderer.paintDt = 1.0 / 30.0
      let long = renderer.buildFrameParams(smoothed: .zero, strokeCount: 0).canvas.w
      #expect(short > 0 && abs(long - 2 * short) < 1e-7)
      renderer.isPlaying = false
      #expect(renderer.buildFrameParams(smoothed: .zero, strokeCount: 0).canvas.w > long)
    }

    @Test func smearStrokesAnimateContinuouslyThenExtend() async throws {
      let renderer = try await Harness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.animatingStrokes = []
      #expect(renderer.enqueueAnimatingStrokes([Harness.stroke(.gestural)]).isEmpty)

      var segments: [SIMD2<Float>] = []
      for _ in 0..<30 {
        let emitted = renderer.emitAnimatedStrokes(into: [])
        if let stroke = emitted.first { segments.append(SIMD2(stroke.animation.x, stroke.animation.y)) }
        renderer.advanceAnimatingStrokes()
      }
      #expect(renderer.animatingStrokes.isEmpty)
      try #require(segments.count >= 10)
      #expect(segments[0].x == 0)
      for (previous, next) in zip(segments, segments.dropFirst()) {
        #expect(next.y >= previous.y)
        if next.x < 1 { #expect(abs(next.x - previous.y) < 1e-5) }
      }
      #expect(abs((segments.last?.y ?? 0) - 1.35) < 1e-4)
    }

    @Test func washesEaseInAndStopAtFullLength() async throws {
      let renderer = try await Harness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.animatingStrokes = []
      _ = renderer.enqueueAnimatingStrokes([Harness.stroke(.wash)])
      var ends: [Float] = []
      for _ in 0..<60 {
        if let stroke = renderer.emitAnimatedStrokes(into: []).first { ends.append(stroke.animation.y) }
        renderer.advanceAnimatingStrokes()
      }
      try #require(ends.count >= 3)
      #expect(ends[1] - ends[0] > ends[2] - ends[1])
      #expect(abs((ends.last ?? 0) - 1) < 1e-5)
    }

    @Test func animationQueueAndFrameStrokeCountAreCapped() async throws {
      let renderer = try await Harness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.animatingStrokes = []
      let overflow = renderer.enqueueAnimatingStrokes(Array(repeating: Harness.stroke(.knife), count: 7))
      #expect(overflow.count == 2)
      #expect(renderer.animatingStrokes.count == Renderer.maxAnimatingStrokes)

      let base = Array(repeating: Harness.stroke(.splatter), count: 10)
      let emitted = renderer.emitAnimatedStrokes(into: base)
      #expect(emitted.count == Renderer.maxStrokesPerFrame)
      #expect(emitted.prefix(Renderer.maxAnimatingStrokes).allSatisfy { $0.type == .knife })
    }

    @Test func longGapsZeroTheFrameTimeAndRestartTheAudioFade() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      harness.elapse(0.1)
      _ = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(abs(renderer.frameDt - 1.0 / 30.0) < 1e-6)
      #expect(renderer.envelope.x > 0)

      harness.elapse(1.0 / 90.0)
      _ = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(renderer.frameDt == Float(harness.clock.lastGap))

      harness.elapse(0.0005)
      _ = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(abs(renderer.frameDt - 1.0 / 240.0) < 1e-6)

      harness.elapse(0.5)
      let afterGap = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(renderer.frameDt == 0 && afterGap == .zero)
      #expect(renderer.resumeSuppressionRemaining == Renderer.resumeFadeDuration)
      #expect(renderer.resumeFadeIn == 1)

      harness.elapse(3)
      _ = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(renderer.resumeFadeIn == 0)
    }

    @Test func outputCeilingEasesTowardTheClampedHeadroom() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      renderer.setDisplayHeadroom(10)
      var peak: Float = 0
      for _ in 0..<240 {
        harness.elapse(1.0 / 30.0)
        _ = renderer.processAudio(bass: 0, mid: 0, high: 0)
        peak = max(peak, renderer.outputCeiling)
      }
      #expect(peak <= Renderer.maxHeadroom && abs(renderer.outputCeiling - Renderer.maxHeadroom) < 0.01)

      renderer.setDisplayHeadroom(0.5)
      for _ in 0..<240 {
        harness.elapse(1.0 / 30.0)
        _ = renderer.processAudio(bass: 0, mid: 0, high: 0)
      }
      #expect(abs(renderer.outputCeiling - 1) < 0.01)
    }

    @Test func resumeFadesAudioInAndHoldsNewStrokes() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      renderer.prepareForResume()
      #expect(renderer.processAudio(bass: 1, mid: 1, high: 1) == .zero)
      harness.elapse(1.0 / 60.0)
      let smoothed = renderer.processAudio(bass: 1, mid: 1, high: 1)
      #expect(renderer.resumeSuppressionRemaining > 0)
      #expect(renderer.generateStrokes(audio: SIMD3(repeating: 1)).isEmpty)
      #expect(smoothed.x < renderer.envelope.x * 0.05)
    }
  }
}

#endif
