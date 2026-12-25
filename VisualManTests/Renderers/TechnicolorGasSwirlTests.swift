//
//  TechnicolorGasSwirlTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal
import simd
import Testing
@testable import VisualMan

extension BaseSuite.TechnicolorGasSimulationTests {
  private static let field = SIMD2<Float>(1000, 1000)

  @Test func swirlsKeepTheirDistanceAndNeverExceedTheLimit() {
    var field = SwirlField()
    let centre = SwirlSeed(position: SIMD2(500, 500), direction: 1)
    let plantedCentre = field.plant(centre, radius: 40, gridSize: Self.field)
    #expect(plantedCentre)
    let near = SwirlSeed(position: SIMD2(560, 500), direction: 1)
    let plantedNear = field.plant(near, radius: 40, gridSize: Self.field)
    #expect(!plantedNear)
    let wall = SwirlSeed(position: SIMD2(20, 500), direction: 1)
    let plantedWall = field.plant(wall, radius: 40, gridSize: Self.field)
    #expect(!plantedWall)

    for step in 0..<20 {
      let spot = SIMD2<Float>(60 + Float(step % 5) * 200, 60 + Float(step / 5) * 200)
      field.plant(SwirlSeed(position: spot, direction: 1), radius: 20, gridSize: Self.field)
    }
    #expect(field.swirls.count == TechnicolorGasRenderer.swirlCount)
  }

  @Test func plantedSwirlsStayWithinTheSizeRange() {
    for _ in 0..<50 {
      var field = SwirlField()
      field.seeds = [SwirlSeed(position: SIMD2(500, 500), direction: -1)]
      field.plantSeeds(gridSize: Self.field, gridScale: 1000)
      let radius = field.swirls.first?.birthRadius ?? 0
      #expect(radius >= 999 * TechnicolorGasRenderer.swirlMinRadius)
      #expect(radius <= 1001 * TechnicolorGasRenderer.swirlMaxRadius)
      #expect(field.seeds.isEmpty)
    }
  }

  @Test func aSwirlWidensUnwindsAndDisappears() {
    var field = SwirlField()
    field.plant(SwirlSeed(position: SIMD2(500, 500), direction: -1), radius: 40, gridSize: Self.field)
    let frameDt: Float = 1.0 / 60.0
    var turns: Float = 0
    var lastRadius: Float = 0
    var frames = 0
    while let swirl = field.swirls.first, frames < 1000 {
      #expect(swirl.coreRate <= 0)
      #expect(swirl.radius >= lastRadius)
      lastRadius = swirl.radius
      turns += abs(swirl.coreRate) * frameDt / (2 * .pi)
      field.advance(by: frameDt, gridSize: Self.field)
      frames += 1
    }
    #expect(field.swirls.isEmpty)
    #expect(abs(Float(frames) * frameDt - TechnicolorGasRenderer.swirlLife) < 0.1)
    #expect(turns > 0.5 && turns < 2)
  }

  @Test(arguments: [Float(1), -1]) func onlySwirlsTurningTheSameWayMerge(otherDirection: Float) {
    var field = SwirlField()
    field.plant(SwirlSeed(position: SIMD2(400, 500), direction: 1), radius: 30, gridSize: Self.field)
    field.plant(SwirlSeed(position: SIMD2(520, 500), direction: otherDirection), radius: 40, gridSize: Self.field)
    let readings = [SIMD4<Float>(120, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0)]
    field.markProbed(slot: 0)
    field.takeReadings(slot: 0, from: readings, timeScale: 1)
    for _ in 0..<40 { field.advance(by: 1.0 / 60.0, gridSize: Self.field) }

    if otherDirection > 0 {
      #expect(field.swirls.count == 1)
      #expect(abs((field.swirls.first?.birthRadius ?? 0) - 50) < 0.01)
    } else {
      #expect(field.swirls.count == 2)
      #expect(field.swirls.allSatisfy { $0.age > 40.5 / 60 })
    }
  }

  @Test func aSwirlSpinsStillGasWithoutSqueezingIt() async throws {
    let harness = try await TechnicolorGasRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0
    let centre = Float(harness.width) / 2
    let gridSize = SIMD2<Float>(Float(harness.width), Float(harness.height))
    try harness.uploadVelocity { _, _ in .zero }
    renderer.swirls.plant(SwirlSeed(position: SIMD2(centre, centre), direction: 1), radius: 12, gridSize: gridSize)
    for _ in 0..<60 {
      try harness.frame { encoder in
        renderer.consumeSwirlReadings()
        renderer.driveSwirls(encoder: encoder)
      }
    }

    let swirl = try #require(renderer.swirls.swirls.first)
    #expect(swirl.measuredRate > 0.6 * swirl.coreRate)
    #expect(swirl.measuredRate < 1.2 * swirl.coreRate)
    #expect(simd_length(swirl.drift) < 1)
    let velocity = try harness.velocity()
    #expect(harness.rms(harness.divergence(velocity)) < 0.02 * harness.rms(velocity))
    let corner = velocity[(4 * harness.width + 4) * 2]
    #expect(corner == 0)
  }
}

#endif
