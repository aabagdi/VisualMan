//
//  RendererCreationTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct RendererCreationTests {
    private func expectLiveClock(_ clock: () -> CFTimeInterval) {
      let before = CACurrentMediaTime()
      let reading = clock()
      let after = CACurrentMediaTime()
      #expect(before <= reading && reading <= after)
    }

    @Test func gameOfLifeCompilesItsOwnPipelinesAndReadsTheMediaClock() async throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      let renderer = try #require(await GameOfLifeRenderer.create(device: device))
      expectLiveClock(renderer.frameClock)
      #expect(renderer.bendKernel.weights == PlateBendKernel.reference)
    }

    @Test func liquidLightCompilesItsOwnPipelinesAndReadsTheMediaClock() async throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      let renderer = try #require(await LiquidLightRenderer.create(device: device))
      expectLiveClock(renderer.frameClock)
    }

    @Test func technicolorGasCompilesItsOwnPipelinesAndReadsTheMediaClock() async throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      let renderer = try #require(await TechnicolorGasRenderer.create(device: device))
      expectLiveClock(renderer.frameClock)
    }

    @Test func abstractExpressionismCompilesItsOwnPipelinesAndReadsTheMediaClock() async throws {
      let device = try #require(MTLCreateSystemDefaultDevice())
      let renderer = try #require(await AbstractExpressionismRenderer.create(device: device))
      expectLiveClock(renderer.frameClock)
    }
  }
}

#endif
