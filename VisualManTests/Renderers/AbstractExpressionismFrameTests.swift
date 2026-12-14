//
//  AbstractExpressionismFrameTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd
import Testing
@testable import VisualMan

private typealias Harness = AbstractExpressionismRendererHarness

extension BaseSuite {
  @MainActor
  @Suite struct AbstractExpressionismFrameTests {
    @Test func frameRendersAtTheDrawableSizeOverAScaledSquareCanvas() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      let output = try harness.frame(bass: 0.5, mid: 0.5, high: 0.5)
      try harness.finish()

      #expect(output.width == Harness.drawableWidth && output.height == Harness.drawableHeight)
      #expect(output.pixelFormat == .rgba16Float)
      #expect(renderer.canvasSize == 306)
      #expect(renderer.colorA?.width == 306 && renderer.heightWetA?.width == 153)
      #expect(renderer.sharedEvent.signaledValue == renderer.frameNumber)

      let pixels = try harness.transfer.floats(of: output)
      #expect(pixels.allSatisfy { $0.isFinite && $0 >= 0 })
    }

    @Test func blankCanvasStaysStandardRangeAtFullHeadroom() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      renderer.isPlaying = false
      renderer.setDisplayHeadroom(3)
      renderer.outputCeiling = 3
      let output = try harness.frame()
      try harness.finish()

      let pixels = try harness.transfer.floats(of: output)
      let rgb = SIMD3(mean(channel(pixels, 0, of: 4)), mean(channel(pixels, 1, of: 4)),
                      mean(channel(pixels, 2, of: 4)))
      let canvas = AbstractExpressionismRenderer.canvasColor
      #expect(simd_reduce_max(abs(rgb - canvas)) < 0.12, "mean \(rgb), canvas \(canvas)")
      #expect(rgb.x > rgb.y && rgb.y > rgb.z)
      let brightest = (0..<3).map { Harness.largest(channel(pixels, $0, of: 4)) }.max() ?? 0
      #expect(brightest <= 1.01, "brightest \(brightest)")
    }

    @Test func mixboxSelfTestMatchesTheReferenceMixes() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      let results = try #require(renderer.makeMixboxSelfTestBuffer())
      renderer.residencySet.addAllocation(results)
      renderer.residencySet.commit()
      try harness.encode { renderer.encodeMixboxSelfTest(encoder: $0, results: results) }
      try harness.finish()

      let mixes = results.contents().bindMemory(to: SIMD4<Float>.self, capacity: 3)
      let expected: [SIMD3<Float>] = [SIMD3(59, 123, 50), SIMD3(192, 93, 37), SIMD3(255, 117, 28)]
      for (index, reference) in expected.enumerated() {
        let got = SIMD3(mixes[index].x, mixes[index].y, mixes[index].z) * 255
        #expect(simd_reduce_max(abs(got - reference)) <= 6, "case \(index): got \(got), expected \(reference)")
      }
    }

    @Test func paletteMixesFollowTheMixboxCurve() async throws {
      let renderer = try await Harness().renderer
      let pigments = AbstractExpressionismRenderer.mixboxPigments
      try #require(renderer.paletteMixes.count == AbstractExpressionismRenderer.paletteMixCount)
      #expect(renderer.paletteMixes.allSatisfy { simd_reduce_min($0) >= 0 && simd_reduce_max($0) <= 1.01 })

      for index in pigments.indices {
        let selfMix = renderer.paletteMixes[AbstractExpressionismRenderer.paletteMixIndex(index, index, 2)]
        #expect(simd_reduce_max(abs(selfMix - pigments[index].linearRgb)) < 0.02,
                "\(pigments[index].name) mixed with itself gave \(selfMix)")
      }

      let blue = pigments[6].linearRgb, yellow = pigments[0].linearRgb
      let green = renderer.paletteMixes[AbstractExpressionismRenderer.paletteMixIndex(6, 0, 2)]
      #expect(green.y > green.x * 2 && green.y > green.z * 2, "ultramarine + yellow gave \(green)")
      #expect(simd_reduce_max(abs(green - (blue + yellow) / 2)) > 0.1)

      let orange = renderer.paletteMixes[AbstractExpressionismRenderer.paletteMixIndex(3, 0, 2)]
      #expect(orange.x > orange.y && orange.y > orange.z, "red + yellow gave \(orange)")

      let lightShare = renderer.paletteMixes[AbstractExpressionismRenderer.paletteMixIndex(6, 0, 0)]
      #expect(lightShare.y < green.y, "a 20% yellow share should be bluer than 50%")
    }

    @Test func loudFramesDepositWetPaint() async throws {
      let harness = try await Harness()
      try harness.paint()
      let heightWet = try harness.latestHeightWet()
      #expect(Harness.largest(channel(heightWet, 0, of: 4)) > 0.01)
      #expect(Harness.largest(channel(heightWet, 1, of: 4)) > 0.01)
      #expect(heightWet.allSatisfy { $0.isFinite })
    }

    @Test func paintDriesOnceTheMusicStops() async throws {
      let harness = try await Harness()
      try harness.paint()
      harness.renderer.isPlaying = false
      try harness.frames(20, frameDt: 1.0 / 30.0)
      try harness.finish()

      var wetness: [Float] = []
      for _ in 0..<3 {
        wetness.append(channel(try harness.latestHeightWet(), 1, of: 4).reduce(0, +))
        try harness.frames(45, frameDt: 1.0 / 30.0)
        try harness.finish()
      }
      wetness.append(channel(try harness.latestHeightWet(), 1, of: 4).reduce(0, +))
      #expect(wetness[0] > 0)
      for (earlier, later) in zip(wetness, wetness.dropFirst()) {
        #expect(later < earlier, "wetness \(wetness)")
      }
    }

    @Test func resetClearsTheCanvasWithinTheClearFrames() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      try harness.paint()
      try #require(Harness.largest(try harness.latestHeightWet()) > 0.01)

      renderer.reset()
      #expect(renderer.pendingClearFrames == Int(AbstractExpressionismRenderer.maxFramesInFlight) + 1)
      try harness.frames(renderer.pendingClearFrames, bass: 0.8, mid: 0.8, high: 0.8)
      try harness.finish()

      #expect(renderer.pendingClearFrames == 0)
      #expect(Harness.largest(try harness.latestHeightWet()) < 1e-3)
      #expect(Harness.largest(try harness.latestColor()) < 1e-3)
      #expect(renderer.densityGrid.allSatisfy { $0 == 0 } && renderer.animatingStrokes.isEmpty)
    }

    @Test func growingTheDrawableResamplesThePaintIntoTheLargerCanvas() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      try harness.paint()
      renderer.isPlaying = false
      let before = Harness.largest(channel(try harness.latestHeightWet(), 0, of: 4))

      try harness.frame(width: 240, height: 432)
      try harness.finish()
      #expect(renderer.canvasSize == 366)
      #expect(!renderer.pendingResample && renderer.resampleColorSrc == nil)
      let after = Harness.largest(channel(try harness.latestHeightWet(), 0, of: 4))
      #expect(after > before * 0.5, "height before \(before), after \(after)")

      try harness.frame(width: 240, height: 432)
      #expect(renderer.pendingTextureReleases.isEmpty)
    }

    @Test func slightlySmallerDrawablesKeepTheCanvas() async throws {
      let harness = try await Harness()
      let renderer = harness.renderer
      try harness.frame()
      let canvas = renderer.colorA
      #expect(renderer.ensureCanvasTextures(displayWidth: 200, displayHeight: 350))
      #expect(renderer.canvasSize == 306 && renderer.colorA === canvas)
      #expect(renderer.lastDisplayHeight == 350 && renderer.displayTextures.first?.height == 350)

      #expect(renderer.ensureCanvasTextures(displayWidth: 100, displayHeight: 180))
      #expect(renderer.canvasSize == 152 && renderer.colorA !== canvas)
      try harness.finish()
    }
  }
}

#endif
