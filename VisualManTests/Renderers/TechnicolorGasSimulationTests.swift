//
//  TechnicolorGasSimulationTests.swift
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
  @Suite struct TechnicolorGasSimulationTests {
    private func projectedDivergenceRatio(solver: TechnicolorGasSolver) async throws -> (ratio: Float, edge: Float) {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      renderer.solver = solver
      try harness.uploadVelocity { column, row in
        SIMD2(TechnicolorGasRendererHarness.noise(column, row, salt: 1),
              TechnicolorGasRendererHarness.noise(column, row, salt: 2))
      }
      let initial = try harness.velocity()
      let before = harness.rms(harness.divergence(initial))
      try harness.frame { renderer.projectPressure(encoder: $0, multigridCycles: 2) }
      let after = try harness.velocity()
      let edge = (0..<harness.height).map { abs(after[$0 * harness.width * 2]) }.max() ?? 0
      return (harness.rms(harness.divergence(after)) / before, edge)
    }

    @Test func multigridProjectionRemovesMostDivergence() async throws {
      let result = try await projectedDivergenceRatio(solver: .pressureMultigrid)
      #expect(result.ratio < 0.1, "divergence kept \(result.ratio)")
      #expect(result.edge == 0)
    }

    @Test func jacobiProjectionReducesDivergenceLessThanMultigrid() async throws {
      let jacobi = try await projectedDivergenceRatio(solver: .jacobi)
      let multigrid = try await projectedDivergenceRatio(solver: .pressureMultigrid)
      #expect(jacobi.ratio < 0.9, "divergence kept \(jacobi.ratio)")
      #expect(multigrid.ratio < jacobi.ratio)
    }

    @Test func projectionLeavesASolenoidalFieldAlone() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let gridWidth = Float(harness.width), gridHeight = Float(harness.height)
      func psi(_ column: Int, _ row: Int) -> Float {
        0.5 * gridWidth / .pi * sin(.pi * Float(column) / gridWidth) * sin(.pi * Float(row) / gridHeight)
      }
      try harness.uploadVelocity { column, row in
        SIMD2(psi(column, row + 1) - psi(column, row), -(psi(column + 1, row) - psi(column, row)))
      }
      let before = try harness.velocity()
      #expect(harness.rms(harness.divergence(before)) < 2e-3)
      try harness.frame { renderer.projectPressure(encoder: $0, multigridCycles: 2) }
      let after = try harness.velocity()
      let change = zip(before, after).map { abs($0 - $1) }.max() ?? 0
      let speed = before.map(abs).max() ?? 0
      #expect(speed > 0.2)
      #expect(change < 0.02 * speed, "max change \(change) of \(speed)")
    }

    @Test func bassSplatsPushLightCyanGasUpFromTheBottom() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      try harness.frame {
        renderer.injectAudioSplats(encoder: $0, bass: 0.8, mid: 0, high: 0, suppressed: false)
      }
      let dye = try harness.dye()
      let velocity = try harness.velocity()
      let gridWidth = harness.width, gridHeight = harness.height
      var peak = SIMD4<Float>(repeating: 0)
      var upward: Float = 0
      var lowest: Float = 0
      var highest: Float = 0
      var upperHalf: Float = 0
      for row in 0..<gridHeight {
        for column in 0..<gridWidth {
          let cellIndex = row * gridWidth + column
          let cell = SIMD4(dye[cellIndex * 4], dye[cellIndex * 4 + 1], dye[cellIndex * 4 + 2], dye[cellIndex * 4 + 3])
          lowest = min(lowest, cell.min())
          highest = max(highest, max(cell.x, cell.y, cell.z))
          if row >= gridHeight / 2 {
            upperHalf = max(upperHalf, abs(cell.x), abs(cell.y), abs(cell.z), abs(cell.w))
          }
          if cell.y > peak.y { peak = cell }
          if row < gridHeight / 4 { upward += velocity[cellIndex * 2 + 1] }
        }
      }
      #expect(lowest >= 0)
      #expect(highest <= 1.5)
      #expect(upperHalf == 0)
      #expect(peak.y > 0.1)
      #expect(peak.y >= peak.x)
      #expect(peak.w > 0)
      #expect(upward > 0)
    }

    @Test func highSplatsDropHeavyGasFromTheTop() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      try harness.frame {
        renderer.injectAudioSplats(encoder: $0, bass: 0, mid: 0, high: 0.8, suppressed: false)
      }
      let dye = try harness.dye()
      let gridWidth = harness.width, gridHeight = harness.height
      var heaviest: Float = 0
      var lowerHalf: Float = 0
      for row in 0..<gridHeight {
        for column in 0..<gridWidth {
          let alpha = dye[(row * gridWidth + column) * 4 + 3]
          if row < gridHeight / 2 { lowerHalf = max(lowerHalf, abs(alpha)) }
          heaviest = min(heaviest, alpha)
        }
      }
      #expect(lowerHalf == 0)
      #expect(heaviest < -0.05)
    }

    @Test func suppressedSplatsTrackDynamicsButInjectNothing() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      #expect(!renderer.dynamicsWarm)
      try harness.frame {
        renderer.injectAudioSplats(encoder: $0, bass: 1, mid: 1, high: 1, suppressed: true)
      }
      #expect(renderer.dynamicsWarm)
      #expect(try harness.dye().allSatisfy { $0 == 0 })
      #expect(try harness.velocity().allSatisfy { $0 == 0 })
    }

    @Test func resumeSuppressionKeepsLoudFramesFromFloodingTheGrid() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      renderer.prepareForResume()
      _ = try harness.renderFrames(3, bass: 1, mid: 1, high: 1)
      #expect(renderer.resumeSuppressionRemaining > 0)
      #expect(try harness.dye().allSatisfy { abs($0) < 1e-3 })

      renderer.resumeSuppressionRemaining = 0
      _ = try harness.renderFrames(3, bass: 1, mid: 1, high: 1)
      #expect(try harness.dye().contains { $0 > 0.05 })
    }

    @Test func loudFramesStayFiniteAndInRange() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let output = try harness.renderFrames(20, bass: 0.7, mid: 0.5, high: 0.4)
      let expected = Int((Float(TechnicolorGasRendererHarness.drawableSize) * TechnicolorGasRenderer.renderScale)
        .rounded())
      #expect(output.width == expected && output.height == expected)
      #expect(output.pixelFormat == .rgba16Float)
      #expect(renderer.sharedEvent.signaledValue >= renderer.frameNumber)

      let pixels = try harness.transfer.floats(of: output)
      #expect(pixels.allSatisfy { $0.isFinite })
      #expect((pixels.min() ?? 0) >= -1e-3)
      #expect((pixels.max() ?? 0) <= TechnicolorGasRenderer.renderTechnicolorMaxHeadroom + 0.05)

      let dye = try harness.dye()
      #expect(dye.allSatisfy { $0.isFinite })
      let colour = (0..<3).flatMap { channel(dye, $0, of: 4) }
      #expect((colour.min() ?? 0) >= -1e-3)
      #expect((colour.max() ?? 0) <= 1.5)
      #expect(channel(dye, 3, of: 4).allSatisfy { abs($0) <= 1.5 })
      #expect(dye.contains { $0 > 0.05 })
      #expect(try harness.velocity().allSatisfy { $0.isFinite && abs($0) <= TechnicolorGasRenderer.maxSpeed })
    }

    @Test func gridRebuildCarriesDyeAndRescalesVelocity() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let dyeValue = SIMD4<Float>(0.5, 0.25, 0.1, 0.3)
      try harness.uploadDye(dyeValue)
      try harness.uploadVelocity { _, _ in SIMD2(0.1, 0.05) }
      let oldWidth = renderer.gridWidth

      renderer.setSimulationDetail(0.08)
      renderer.ensureSimulationGrid(drawableWidth: TechnicolorGasRendererHarness.drawableSize,
                                    drawableHeight: TechnicolorGasRendererHarness.drawableSize)
      try harness.finish()
      let target = TechnicolorGasRenderer.targetGridSize(drawableWidth: TechnicolorGasRendererHarness.drawableSize,
                                                         drawableHeight: TechnicolorGasRendererHarness.drawableSize,
                                                         detail: 0.08)
      #expect(renderer.gridWidth == target.width && renderer.gridHeight == target.height)
      #expect(renderer.velocityA.width == target.width && renderer.dyeA.height == target.height)
      #expect(renderer.dyePsiA.width == target.width / TechnicolorGasRenderer.dyeMapDivisor)

      let scale = Float(renderer.gridWidth) / Float(oldWidth)
      let dye = try harness.dye()
      let velocity = try harness.velocity()
      #expect(dye.count == renderer.gridWidth * renderer.gridHeight * 4)
      #expect(channel(dye, 0, of: 4).allSatisfy { abs($0 - dyeValue.x) < 2e-3 })
      #expect(channel(dye, 3, of: 4).allSatisfy { abs($0 - dyeValue.w) < 2e-3 })
      #expect(channel(velocity, 0, of: 2).allSatisfy { abs($0 - 0.1 * scale) < 2e-3 })
      #expect(channel(velocity, 1, of: 2).allSatisfy { abs($0 - 0.05 * scale) < 2e-3 })
      #expect(renderer.framesSinceReinit == 0)
      #expect(renderer.framesSinceDyeReinit == TechnicolorGasRenderer.dyeMapMaxInterval)
    }

    @Test func gridKeepsItsTexturesWhileAspectAndDetailHold() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      let velocity = renderer.velocityA
      renderer.ensureSimulationGrid(drawableWidth: 161, drawableHeight: 160)
      #expect(renderer.velocityA === velocity)

      renderer.ensureSimulationGrid(drawableWidth: 160, drawableHeight: 320)
      try harness.finish()
      #expect(renderer.velocityA !== velocity)
      #expect(renderer.gridHeight > renderer.gridWidth)
    }

    @Test func multigridLevelsHalveDownToTheCoarseLimit() async throws {
      let renderer = try await TechnicolorGasRendererHarness().renderer
      let levels = renderer.mgPressure
      #expect(levels.first?.width == renderer.gridWidth && levels.first?.height == renderer.gridHeight)
      #expect(levels.count == renderer.mgRHS.count && levels.count == renderer.mgCorrected.count)
      for (finer, coarser) in zip(levels, levels.dropFirst()) {
        #expect(coarser.width == (finer.width + 1) / 2 && coarser.height == (finer.height + 1) / 2)
        #expect(finer.width * finer.height > TechnicolorGasRenderer.multigridCoarseCells)
      }
      let coarsest = try #require(levels.last)
      #expect(coarsest.width * coarsest.height <= TechnicolorGasRenderer.multigridCoarseCells)
    }

    @Test func resizingTheOutputRetiresTheOldHistoryOnceTheGPUIsDone() async throws {
      let harness = try await TechnicolorGasRendererHarness()
      let renderer = harness.renderer
      _ = try harness.renderFrames(2, bass: 0, mid: 0, high: 0)
      let oldHistory = try #require(renderer.taaHistoryA)
      _ = try harness.renderFrames(1, bass: 0, mid: 0, high: 0, drawableWidth: 200, drawableHeight: 200)
      #expect(renderer.taaHistoryA !== oldHistory)
      #expect(renderer.taaHistoryWidth == 150 && renderer.taaHistoryHeight == 150)
      #expect(renderer.gridWidth == TechnicolorGasRendererHarness.gridSize)
      _ = try harness.renderFrames(1, bass: 0, mid: 0, high: 0, drawableWidth: 200, drawableHeight: 200)
      #expect(renderer.pendingTAAHistoryReleases.isEmpty)
    }
  }
}

#endif
