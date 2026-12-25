//
//  TechnicolorGasStateTests.swift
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
  @Suite struct TechnicolorGasStateTests {
    @Test func gridSizeSpendsTheCellBudgetAlongTheAspect() {
      let phone = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1206, drawableHeight: 2622, detail: 1)
      #expect(phone.width == 672 && phone.height == 1440)

      let square = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1000, drawableHeight: 1000, detail: 1)
      #expect(square.width == square.height)
      #expect(abs(Float(square.width * square.height) / Float(TechnicolorGasRenderer.simulationCellBudget) - 1) < 0.05)

      for detail: Float in [0.02, 0.25, 0.5, 1] {
        let size = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1179, drawableHeight: 2556, detail: detail)
        #expect(size.width.isMultiple(of: TechnicolorGasRenderer.gridAlignment))
        #expect(size.height.isMultiple(of: TechnicolorGasRenderer.gridAlignment))
      }
      let light = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1179, drawableHeight: 2556, detail: 0.5)
      let full = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1179, drawableHeight: 2556, detail: 1)
      #expect(light.width * light.height < full.width * full.height)
    }

    @Test func gridSizeClampsExtremeAspects() {
      let strip = TechnicolorGasRenderer.targetGridSize(drawableWidth: 10_000, drawableHeight: 100, detail: 1)
      #expect(strip.width == TechnicolorGasRenderer.maxGridDimension)
      #expect(strip.height == TechnicolorGasRenderer.minGridDimension)
      let tiny = TechnicolorGasRenderer.targetGridSize(drawableWidth: 1, drawableHeight: 1, detail: 0.001)
      #expect(tiny.width == TechnicolorGasRenderer.minGridDimension)
      #expect(tiny.height == TechnicolorGasRenderer.minGridDimension)
      let zero = TechnicolorGasRenderer.targetGridSize(drawableWidth: 0, drawableHeight: 0, detail: 1)
      #expect(zero.width == zero.height)
    }

    @Test func busyGPUFailsTheGridRebuildWhichRetriesAfterItsBackoff() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let size = TechnicolorGasRendererHarness.drawableSize
      let target = TechnicolorGasRenderer.targetGridSize(drawableWidth: size, drawableHeight: size * 2,
                                                         detail: TechnicolorGasRendererHarness.detail)
      try #require(target.height != TechnicolorGasRendererHarness.gridSize)
      renderer.gridWaitMS = (1, 1)

      renderer.frameNumber += 1
      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
      #expect(renderer.gridRebuildRetry.failures == 1)
      #expect(renderer.gridWidth == TechnicolorGasRendererHarness.gridSize)
      #expect(renderer.gridHeight == TechnicolorGasRendererHarness.gridSize)

      renderer.frameNumber -= 1
      for _ in 0..<RetryBackoff.firstWait {
        renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
      }
      #expect(renderer.gridRebuildRetry.failures == 1)
      #expect(renderer.gridHeight == TechnicolorGasRendererHarness.gridSize)

      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
      #expect(!renderer.gridRebuildRetry.isPending)
      #expect(renderer.gridWidth == target.width && renderer.gridHeight == target.height)
    }

    @Test func failedAllocationsRetryUntilExhaustedThenKeepTheGridUntilTheSizeChanges() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let size = TechnicolorGasRendererHarness.drawableSize
      let target = TechnicolorGasRenderer.targetGridSize(drawableWidth: size, drawableHeight: size * 2,
                                                         detail: TechnicolorGasRendererHarness.detail)
      var allocations = 0
      renderer.makeGridTextures = { _, _, _ in
        allocations += 1
        return nil
      }

      for _ in 0..<(RetryBackoff.firstWait << RetryBackoff.maxAttempts) {
        renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
      }
      #expect(allocations == RetryBackoff.maxAttempts)
      #expect(renderer.gridRebuildRetry.isExhausted)
      #expect(renderer.gridHeight == TechnicolorGasRendererHarness.gridSize)

      renderer.makeGridTextures = { TechnicolorGasRenderer.createTextures(device: $0, width: $1, height: $2) }
      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
      #expect(renderer.gridHeight == TechnicolorGasRendererHarness.gridSize)

      renderer.ensureSimulationGrid(drawableWidth: size * 2, drawableHeight: size)
      #expect(!renderer.gridRebuildRetry.isPending)
      #expect(renderer.gridWidth == target.height && renderer.gridHeight == target.width)
    }

    @Test func gridRebuildFailuresAreLoggedOnTheFirstAndTheLastAttempt() {
      let messages = (1...RetryBackoff.maxAttempts).map {
        TechnicolorGasRenderer.gridRebuildFailureMessage(failures: $0, failure: "texture allocation failed",
                                                         width: 128, height: 256)
      }
      #expect(messages.first??.contains("128x256 failed (texture allocation failed); retrying") == true)
      #expect(messages.dropFirst().dropLast().allSatisfy { $0 == nil })
      #expect(messages.last??.contains("failed \(RetryBackoff.maxAttempts) times (texture allocation failed)") == true)
    }

    @Test func overlappingSplatsShareOneClusterAndDistantOnesDoNot() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      let splats = [
        SplatParams(position: SIMD2(20, 20), value: .zero, radius: 4),
        SplatParams(position: SIMD2(100, 100), value: .zero, radius: 4),
        SplatParams(position: SIMD2(26, 22), value: .zero, radius: 4),
      ]
      let clusters = renderer.splatClusters(splats)
      #expect(clusters.count == 2)
      let near = try #require(clusters.first { $0.splats.count == 2 })
      #expect(near.splats.map(\.index) == [0, 2])
      #expect(near.minX == 10 && near.maxX <= renderer.gridWidth)
      let lone = try #require(clusters.first { $0.splats.count == 1 })
      #expect(lone.splats[0].index == 1)

      let edge = renderer.splatClusters([SplatParams(position: SIMD2(2, 126), value: .zero, radius: 4)])
      #expect(edge[0].minX == 0 && edge[0].maxY == renderer.gridHeight)
    }

    @Test func aSuddenHitExcitesTheJetsAndASteadyLevelDoesNot() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      renderer.frameDt = 1.0 / 60.0
      try harness.frame { encoder in
        for _ in 0..<240 {
          renderer.injectAudioSplats(encoder: encoder, bass: 0.2, mid: 0.2, high: 0.1, suppressed: true)
        }
      }
      #expect(renderer.lastExcitement < 0.05)
      try harness.frame {
        renderer.injectAudioSplats(encoder: $0, bass: 0.9, mid: 0.2, high: 0.1, suppressed: true)
      }
      #expect(renderer.lastExcitement > 0.9)
      #expect(renderer.bassBand.burst > 1)
    }

    @Test func flowMapReinitFollowsStretchWithinItsInterval() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      renderer.framesSinceReinit = TechnicolorGasRenderer.reinitMaxInterval
      renderer.lastStretchedFraction = 0
      #expect(renderer.shouldReinitFlowMap())

      renderer.framesSinceReinit = TechnicolorGasRenderer.reinitMinInterval - 1
      renderer.lastStretchedFraction = 1
      #expect(!renderer.shouldReinitFlowMap())

      renderer.framesSinceReinit = TechnicolorGasRenderer.reinitMinInterval
      renderer.lastStretchedFraction = TechnicolorGasRenderer.reinitStretchFraction * 2
      #expect(renderer.shouldReinitFlowMap())
      renderer.lastStretchedFraction = TechnicolorGasRenderer.reinitStretchFraction / 2
      #expect(!renderer.shouldReinitFlowMap())

      renderer.framesSinceDyeReinit = TechnicolorGasRenderer.dyeMapMinInterval
      renderer.lastDyeStrayFraction = TechnicolorGasRenderer.dyeMapStrayFraction * 2
      #expect(renderer.shouldReinitDyeMap())
      renderer.lastDyeStrayFraction = 0
      #expect(!renderer.shouldReinitDyeMap())
      renderer.framesSinceDyeReinit = TechnicolorGasRenderer.dyeMapMaxInterval
      #expect(renderer.shouldReinitDyeMap())
    }

    @Test func stretchStatsBecomeFractionsAndTheSlotIsCleared() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      let cells = renderer.gridWidth * renderer.gridHeight
      let dyeCells = renderer.dyePsiA.width * renderer.dyePsiA.height
      let slot = renderer.stretchStatsBuffer.contents()
        + renderer.currentStretchStatsSlot * TechnicolorGasRenderer.stretchStatsStride
      slot.storeBytes(of: UInt32(cells / 10), as: UInt32.self)
      slot.storeBytes(of: UInt32(cells / 4), toByteOffset: 4, as: UInt32.self)
      slot.storeBytes(of: UInt32(dyeCells / 8), toByteOffset: 16, as: UInt32.self)
      slot.storeBytes(of: UInt32(dyeCells / 2), toByteOffset: 20, as: UInt32.self)

      renderer.consumeStretchStats()
      #expect(abs(renderer.lastStretchedFraction - 0.1) < 1e-3)
      #expect(abs(renderer.lastFastFraction - 0.25) < 1e-3)
      #expect(abs(renderer.lastDyeStrayFraction - 0.5) < 1e-3)
      for offset in [0, 4, 16, 20, 24] {
        #expect(slot.load(fromByteOffset: offset, as: UInt32.self) == 0)
      }
    }

    @Test func buoyancyAccumulatesSinceReinitAndConfinementFollowsLoudness() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.stepSinceReinit = 0
      renderer.bassBand.envelope = 0
      renderer.midBand.envelope = 0
      renderer.highBand.envelope = 0
      let quiet = renderer.advanceBuoyancy()
      let step = renderer.frameDt * TechnicolorGasRenderer.advectionTimeScale
      #expect(abs(quiet.x - step * TechnicolorGasRenderer.buoyancyStrength) < 1e-5)
      #expect(quiet.y == TechnicolorGasRenderer.buoyancySettleSpeed)
      #expect(quiet.z == 0)

      renderer.bassBand.envelope = 1
      let loud = renderer.advanceBuoyancy()
      #expect(abs(loud.x - 2 * quiet.x) < 1e-5)
      #expect(abs(loud.z - 2 * step * TechnicolorGasRenderer.vortexConfinement) < 1e-4)

      renderer.bassBand.envelope = TechnicolorGasRenderer.vortexConfinementLoudness / 2
      let soft = renderer.advanceBuoyancy()
      #expect(abs(soft.z - 3 * step * TechnicolorGasRenderer.vortexConfinement / 2) < 1e-4)
    }

    @Test func technicolorCeilingEasesTowardTheCappedHeadroom() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      renderer.frameDt = 1.0 / 60.0
      renderer.setDisplayHeadroom(5)
      var previous = renderer.technicolorCeiling
      for _ in 0..<600 {
        let uniforms = renderer.makeFrameUniforms(bass: 0, mid: 0, high: 0, audioEnergy: 0)
        #expect(uniforms.technicolorCeiling >= previous)
        previous = uniforms.technicolorCeiling
      }
      #expect(abs(previous - TechnicolorGasRenderer.renderTechnicolorMaxHeadroom) < 1e-3)
      #expect(previous <= TechnicolorGasRenderer.renderTechnicolorMaxHeadroom)

      renderer.setDisplayHeadroom(0.5)
      for _ in 0..<600 { _ = renderer.makeFrameUniforms(bass: 0, mid: 0, high: 0, audioEnergy: 0) }
      #expect(abs(renderer.technicolorCeiling - 1) < 1e-3)
    }

    @Test func historyBlendLoosensWithAudioEnergyAndScalesWithFrameTime() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      renderer.frameDt = 1.0 / 60.0
      let calm = renderer.makeFrameUniforms(bass: 0, mid: 0, high: 0, audioEnergy: 0).taaBlend
      let loud = renderer.makeFrameUniforms(bass: 1, mid: 1, high: 1, audioEnergy: 1).taaBlend
      #expect(abs(calm - renderer.taaBlendFactor) < 1e-4)
      #expect(abs(loud - 0.55) < 1e-4)
      renderer.frameDt = 1.0 / 30.0
      let slow = renderer.makeFrameUniforms(bass: 0, mid: 0, high: 0, audioEnergy: 0).taaBlend
      #expect(abs(slow - renderer.taaBlendFactor * renderer.taaBlendFactor) < 1e-4)
    }

    @Test func gateJumpsAreWholePixelsWithinReach() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      let reach = TechnicolorGasRenderer.renderTechnicolorGateJump * 1000
      var previous = renderer.gateJump
      for frame in 0..<200 {
        renderer.projectorTime = Float(frame) / 60
        renderer.advanceGateJump(outWidth: 1000, outHeight: 2000)
        let jump = renderer.gateJump
        #expect(jump.x == jump.x.rounded() && jump.y == jump.y.rounded())
        #expect(abs(jump.x) <= 0.5 * reach + 0.5 && abs(jump.y) <= reach + 0.5)
        #expect(renderer.gateStep == jump - previous)
        previous = jump
      }
    }

    @Test func gpuTimingIsOffUnlessRequested() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      #expect(renderer.gpuTiming == nil)
      #expect(renderer.solver == .pressureMultigrid)
    }
  }
}

extension BaseSuite.TechnicolorGasStateTests {
  @Test func missingEncoderFailsTheGridRebuildAndKeepsTheOldTextures() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    let size = TechnicolorGasRendererHarness.drawableSize
    let oldDye = renderer.dyeA
    let frameNumber = renderer.frameNumber
    var allocations = 0
    renderer.makeGridTextures = {
      allocations += 1
      return TechnicolorGasRenderer.createTextures(device: $0, width: $1, height: $2)
    }
    renderer.beginGridFrame = { _ in nil }

    renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
    #expect(allocations == 1)
    #expect(renderer.gridRebuildRetry.failures == 1)
    #expect(renderer.frameNumber == frameNumber)
    #expect(renderer.dyeA === oldDye)
    #expect(renderer.gridWidth == TechnicolorGasRendererHarness.gridSize)
    #expect(renderer.gridHeight == TechnicolorGasRendererHarness.gridSize)
  }

  @Test func busyGPUWaitsOutTheDefaultFirstAndRetryLimits() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    let size = TechnicolorGasRendererHarness.drawableSize
    let clock = ContinuousClock()

    renderer.frameNumber += 1
    defer { renderer.frameNumber -= 1 }
    let first = clock.measure {
      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
    }
    #expect(renderer.gridRebuildRetry.failures == 1)
    for _ in 0..<RetryBackoff.firstWait {
      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
    }
    let retry = clock.measure {
      renderer.ensureSimulationGrid(drawableWidth: size, drawableHeight: size * 2)
    }
    #expect(renderer.gridRebuildRetry.failures == 2)

    #expect(first >= .milliseconds(renderer.gridWaitMS.first) * 0.95 && first < .milliseconds(1500))
    #expect(retry >= .milliseconds(renderer.gridWaitMS.retry) * 0.95 && retry < .milliseconds(750))
  }
}

#endif
