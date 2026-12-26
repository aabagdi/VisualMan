//
//  LiquidLightFlowTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

private struct TiltedDish {
  let harness: LiquidLightRendererHarness
  let phase: MTLTexture
  let scratch: MTLTexture
}

extension BaseSuite {
  @MainActor
  @Suite struct LiquidLightFlowTests {
    private static let width = 96
    private static let height = 192

    private func tiltedDish(_ tilt: SIMD2<Float>) async throws -> TiltedDish {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: Self.width, height: Self.height)
      harness.renderer.frameDt = 1.0 / 60.0
      harness.renderer.setTilt(tilt)
      for _ in 0..<120 {
        harness.renderer.updateSlosh()
        let resting = try #require(harness.renderer.ensureWaveTextures())
        try harness.frame { _ = harness.renderer.stepWaves(encoder: $0, textures: resting) }
      }
      return TiltedDish(harness: harness, phase: phase, scratch: scratch)
    }

    private func uploadDisc(_ harness: LiquidLightRendererHarness, to phase: MTLTexture,
                            inverted: Bool = false) throws {
      var values = [Float]()
      for row in 0..<Self.height {
        for column in 0..<Self.width {
          let offsetX = Float(column) + 0.5 - Float(Self.width) / 2
          let offsetY = Float(row) + 0.5 - Float(Self.height) / 2
          let distance = (offsetX * offsetX + offsetY * offsetY).squareRoot()
          let phi = tanh((16 - distance) / (Float(2).squareRoot() * LiquidLightRenderer.interfaceEps))
          values += [Float](repeating: inverted ? -phi : phi, count: 4)
        }
      }
      try harness.transfer.upload(values, to: phase)
    }

    private func centreRows(_ harness: LiquidLightRendererHarness, _ phase: MTLTexture,
                            inverted: Bool = false) throws -> [Float] {
      let values = try harness.transfer.floats(of: phase)
      return (0..<4).map { layer in
        var weighted: Float = 0
        var total: Float = 0
        for (index, phi) in channel(values, layer, of: 4).enumerated() {
          let oil = (inverted ? 1 - phi : 1 + phi) / 2
          weighted += oil * (Float(index / Self.width) + 0.5 - Float(Self.height) / 2)
          total += oil
        }
        return weighted / total
      }
    }

    private func flow(_ harness: LiquidLightRendererHarness, phase: MTLTexture, scratch: MTLTexture,
                      frames: Int, tilting: Bool = false) throws {
      for _ in 0..<frames {
        let renderer = harness.renderer
        if tilting { renderer.updateSlosh() }
        let resting = try #require(renderer.ensureWaveTextures())
        try harness.frame { encoder in
          let waves = tilting || !resting.isStarted
            ? renderer.stepWaves(encoder: encoder, textures: resting) : resting
          renderer.flowPhase(encoder: encoder, phase: phase, scratch: scratch, waves: waves)
        }
      }
    }

    private func depths(_ harness: LiquidLightRendererHarness) throws -> [Float] {
      channel(try harness.transfer.floats(of: try #require(harness.renderer.waveTextures).now), 0, of: 4)
    }

    private func liquidVolumes(_ harness: LiquidLightRendererHarness, _ phase: MTLTexture) throws -> [Float] {
      let values = try harness.transfer.floats(of: phase)
      let depth = try depths(harness)
      let grid = LiquidLightRenderer.flowGridSize(simWidth: Self.width, simHeight: Self.height)
      let centre = SIMD2<Float>(Float(Self.width), Float(Self.height)) / 2
      return (0..<4).map { layer in
        var volume: Float = 0
        for (index, phi) in channel(values, layer, of: 4).enumerated() {
          let column = index % Self.width
          let row = index / Self.width
          let position = (SIMD2<Float>(Float(column) + 0.5, Float(row) + 0.5) - centre) / Float(Self.height)
          guard (position * position).sum().squareRoot() < LiquidLightRenderer.floorRadius else { continue }
          let cell = (row * grid.height / Self.height) * grid.width + column * grid.width / Self.width
          volume += depth[cell] * (1 + phi) / 2
        }
        return volume
      }
    }

    @Test(arguments: [false, true])
    func blobsAndGapsBothRideDownhill(gap: Bool) async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      let (phase, scratch) = try harness.makePhaseTextures(width: Self.width, height: Self.height)
      renderer.frameDt = 1.0 / 60.0
      renderer.setTilt(SIMD2(0, 0.15))
      try uploadDisc(harness, to: phase, inverted: gap)
      var last = try centreRows(harness, phase, inverted: gap)
      for _ in 0..<4 {
        try flow(harness, phase: phase, scratch: scratch, frames: 45, tilting: true)
        let rows = try centreRows(harness, phase, inverted: gap)
        for layer in 0..<4 {
          #expect(rows[layer] < last[layer] + 0.5, "layer \(layer) slipped uphill: \(last[layer]) -> \(rows[layer])")
        }
        last = rows
      }
      for layer in 0..<4 {
        #expect(last[layer] < -8, "layer \(layer) only moved \(last[layer]) rows")
      }
    }

    private func elongation(of phi: [Float], width: Int, height: Int) -> Float {
      var spreadX: Float = 0
      var spreadY: Float = 0
      for (index, value) in phi.enumerated() where value > 0 {
        let offsetX = Float(index % width) + 0.5 - Float(width) / 2
        let offsetY = Float(index / width) + 0.5 - Float(height) / 2
        spreadX += offsetX * offsetX
        spreadY += offsetY * offsetY
      }
      return (spreadY / spreadX).squareRoot()
    }

    @Test func aStretchedBlobPullsItselfBackTowardsRound() async throws {
      let harness = try await LiquidLightRendererHarness()
      let width = 362
      let height = 787
      let (phase, scratch) = try harness.makePhaseTextures(width: width, height: height)
      harness.renderer.frameDt = 1.0 / 60.0
      harness.renderer.pooled = 1
      let stretch: Float = 1.4
      let radius: Float = 24
      let values = (0..<(width * height)).map { index -> Float in
        let offsetX = (Float(index % width) + 0.5 - Float(width) / 2) * stretch
        let offsetY = (Float(index / width) + 0.5 - Float(height) / 2) / stretch
        return tanh(radius - (offsetX * offsetX + offsetY * offsetY).squareRoot())
      }
      try harness.transfer.upload(values.flatMap { [$0, $0, $0, $0] }, to: phase)
      let before = elongation(of: values, width: width, height: height)
      try flow(harness, phase: phase, scratch: scratch, frames: 180)
      let after = elongation(of: channel(try harness.transfer.floats(of: phase), 0, of: 4),
                             width: width, height: height)
      #expect(before > 1.9)
      #expect(after > 0.95 && after < 1.3, "elongation \(before) -> \(after)")
    }

    @Test func flowingConservesEachLayersVolume() async throws {
      let harness = try await LiquidLightRendererHarness()
      let (phase, scratch) = try harness.makePhaseTextures(width: Self.width, height: Self.height)
      harness.renderer.frameDt = 1.0 / 60.0
      harness.renderer.setTilt(SIMD2(0.3, -0.4))
      try harness.seed(phase)
      try flow(harness, phase: phase, scratch: scratch, frames: 1, tilting: true)
      let before = try liquidVolumes(harness, phase)
      try flow(harness, phase: phase, scratch: scratch, frames: 180, tilting: true)
      let after = try liquidVolumes(harness, phase)
      for layer in 0..<4 {
        #expect(abs(after[layer] / before[layer] - 1) < 0.05, "layer \(layer): \(before[layer]) -> \(after[layer])")
      }
    }

    @Test func eachDyeReturnsToItsOwnShare() async throws {
      let harness = try await LiquidLightRendererHarness()
      let renderer = harness.renderer
      let (phase, scratch) = try harness.makePhaseTextures(width: Self.width, height: Self.height)
      renderer.frameDt = 1.0 / 60.0
      try harness.seed(phase)
      let resting = try #require(renderer.ensureWaveTextures())
      try harness.frame {
        let waves = renderer.stepWaves(encoder: $0, textures: resting)
        renderer.rememberVolume(encoder: $0, phase: phase, waves: waves)
      }
      let waves = try #require(renderer.waveTextures)
      let wanted = try liquidVolumes(harness, phase)
      let thinned = try harness.transfer.floats(of: phase).map { value in
        tanh(atanh(min(max(value, -0.99), 0.99)) - 1)
      }
      try harness.transfer.upload(thinned, to: phase)
      let lost = try liquidVolumes(harness, phase)
      var (src, dst) = (phase, scratch)
      for _ in 0..<400 {
        try harness.frame { renderer.restoreVolume(encoder: $0, phaseIn: src, phaseOut: dst, waves: waves) }
        swap(&src, &dst)
      }
      let restored = try liquidVolumes(harness, src)
      for layer in 0..<4 {
        #expect(lost[layer] < wanted[layer] * 0.97)
        #expect(abs(restored[layer] / wanted[layer] - 1) < 0.02,
                "layer \(layer): \(wanted[layer]) -> \(lost[layer]) -> \(restored[layer])")
      }
    }

    @Test func noLiquidCrossesTheWalls() async throws {
      let dish = try await tiltedDish(SIMD2(0.4, 0.4))
      let (harness, phase) = (dish.harness, dish.phase)
      try harness.seed(phase)
      try flow(harness, phase: phase, scratch: dish.scratch, frames: 3)
      let textures = try #require(harness.renderer.flowTextures)
      let across = try harness.transfer.floats(of: textures.velocityX)
      let along = try harness.transfer.floats(of: textures.velocityY)
      let gridWidth = textures.velocityX.width
      let gridHeight = textures.velocityX.height
      #expect(across.contains { abs($0) > 0.01 })
      for row in 0..<gridHeight {
        let index = (row * gridWidth + gridWidth - 1) * 4
        #expect(across[index..<(index + 4)].allSatisfy { $0 == 0 })
      }
      let lastRow = (gridHeight - 1) * gridWidth * 4
      #expect(along[lastRow...].allSatisfy { $0 == 0 })
      #expect(across[..<(gridWidth * 4)].allSatisfy { $0 == 0 }, "liquid moved outside the dish rim")
    }

    @Test func pressureSolveLeavesLittleDivergence() async throws {
      let dish = try await tiltedDish(SIMD2(0.1, -0.5))
      let (harness, phase) = (dish.harness, dish.phase)
      try harness.seed(phase)
      try flow(harness, phase: phase, scratch: dish.scratch, frames: 10)
      let textures = try #require(harness.renderer.flowTextures)
      let across = try harness.transfer.floats(of: textures.velocityX)
      let along = try harness.transfer.floats(of: textures.velocityY)
      let source = try harness.transfer.floats(of: textures.levels[0].source)
      let gridWidth = textures.velocityX.width
      let cellWidth = Float(Self.width) / Float(gridWidth)
      let cellHeight = Float(Self.height) / Float(textures.velocityX.height)
      let depth = try depths(harness)
      let gridHeight = textures.velocityX.height
      func height(_ index: Int, _ step: Int) -> Float {
        let cell = index / 4
        let next = min(max(cell + step, 0), gridWidth * gridHeight - 1)
        return max((depth[cell] + depth[next]) / 2, 0.12)
      }
      var divergenceSum: Float = 0
      var sourceSum: Float = 0
      for index in across.indices {
        let column = (index / 4) % gridWidth
        let left = column > 0 ? across[index - 4] * height(index, -1) : 0
        let above = index >= gridWidth * 4 ? along[index - gridWidth * 4] * height(index, -gridWidth) : 0
        let right = across[index] * height(index, 1)
        let below = along[index] * height(index, gridWidth)
        let divergence = (right - left) / cellWidth + (below - above) / cellHeight
        divergenceSum += divergence * divergence
        sourceSum += source[index] * source[index]
      }
      #expect((divergenceSum / sourceSum).squareRoot() < 0.12)
    }
  }
}

extension BaseSuite.LiquidLightFlowTests {
  @Test func newDropsRunDownhillFromTheMomentTheyLand() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    renderer.setTilt(SIMD2(-0.3, -0.4))
    _ = try harness.renderFrames(120)
    var checked = 0
    for _ in 0..<600 {
      let before = renderer.drops
      _ = harness.step()
      for slot in before.indices where renderer.drops[slot].z == before[slot].z {
        guard let age = renderer.dropAge(slot), age < 0.5 else { continue }
        let moved = renderer.drops[slot] - before[slot]
        #expect(moved.x >= 0 && moved.y >= 0)
        #expect(renderer.dropSizes[slot] > 0, "water would rise as a bubble")
        if moved.x > 0, moved.y > 0 { checked += 1 }
      }
    }
    #expect(checked > 60, "only \(checked) running drop frames")
  }

  @Test func ripplesPassUnderTheDyeWithoutPushingIt() async throws {
    let dish = try await tiltedDish(.zero)
    let (harness, phase) = (dish.harness, dish.phase)
    let renderer = harness.renderer
    try harness.seed(phase)
    renderer.pooled = 1
    renderer.pendingImpacts.append(LiquidLightRenderer.WaveImpact(position: .zero, size: 0.03))
    let surface = try #require(renderer.waveTextures)
    try harness.frame { _ = renderer.stepWaves(encoder: $0, textures: surface) }
    for _ in 0..<6 {
      let resting = try #require(renderer.waveTextures)
      try harness.frame { _ = renderer.stepWaves(encoder: $0, textures: resting) }
    }
    try flow(harness, phase: phase, scratch: dish.scratch, frames: 1)
    func fastest(_ texture: MTLTexture) throws -> Float {
      let values = try harness.transfer.floats(of: texture)
      return (channel(values, 0, of: 4) + channel(values, 1, of: 4)).map(abs).max() ?? 0
    }
    let ripple = try fastest(try #require(renderer.waveTextures).drift)
    let ridden = try fastest(try #require(renderer.flowTextures).carry[1])
    #expect(ripple > 0.005)
    #expect(ridden < ripple * 0.3, "\(ripple) -> \(ridden)")
  }

  @Test func dropsStayPutOnALevelDish() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    _ = try harness.renderFrames(1)
    var landings: [Float: SIMD4<Float>] = [:]
    for _ in 0..<900 {
      _ = harness.step()
      for drop in renderer.drops where drop.z >= 0 {
        #expect(landings[drop.z, default: drop] == drop)
        landings[drop.z] = drop
      }
    }
    #expect(!landings.isEmpty)
  }

  @Test func spinningAFlatDishLeavesTheDyeBehindThenCatchesUp() async throws {
    let dish = try await tiltedDish(.zero)
    let (harness, phase) = (dish.harness, dish.phase)
    let renderer = harness.renderer
    try harness.seed(phase)
    renderer.setTurn(DeviceTurn(rate: 2))
    renderer.updateSlosh()
    #expect(renderer.twist.swirl > 0.5)
    try flow(harness, phase: phase, scratch: dish.scratch, frames: 1)
    let textures = try #require(renderer.flowTextures)
    let across = try harness.transfer.floats(of: textures.velocityX)
    let gridWidth = textures.velocityX.width
    let middle = gridWidth / 2
    let above = (textures.velocityX.height / 2 - 12) * gridWidth + middle
    let below = (textures.velocityX.height / 2 + 12) * gridWidth + middle
    #expect(across[above * 4] > 0 && across[below * 4] < 0, "dye should lag clockwise behind an anticlockwise turn")

    for _ in 0..<60 { renderer.updateSlosh() }
    renderer.setTurn(DeviceTurn())
    renderer.updateSlosh()
    #expect(renderer.twist.swirl < 0, "the dish stopped, so the dye should run on")
    for _ in 0..<1200 { renderer.updateSlosh() }
    #expect(renderer.twist.swirl == 0)
  }

  @Test func levelDishNeverRunsTheFlow() async throws {
    let harness = try await LiquidLightRendererHarness()
    harness.renderer.setTilt(SIMD2(0.01, 0.01))
    _ = try harness.renderFrames(5)
    #expect(harness.renderer.slosh == .zero)
    #expect(harness.renderer.flowTextures == nil)
    #expect(!harness.renderer.isPooled)
  }

  @Test func sloshOvershootsThenSettlesDownhillAndLevelsOut() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    renderer.frameDt = 1.0 / 60.0
    renderer.setTilt(SIMD2(0.4, 0))
    let target = -(0.4 - LiquidLightRenderer.tiltDeadZone)
    var furthest: Float = 0
    for _ in 0..<240 {
      renderer.updateSlosh()
      furthest = min(furthest, renderer.slosh.x)
    }
    #expect(furthest < target * 1.05 && furthest > target * 1.6)
    #expect(abs(renderer.slosh.x - target) < 0.01)
    #expect(renderer.isPooled)

    renderer.setTilt(.zero)
    for _ in 0..<(60 * 120) { renderer.updateSlosh() }
    #expect(renderer.slosh == .zero)
    #expect(renderer.pooled == 0)
    #expect(renderer.pull == .zero)
  }

  @Test func resizingReleasesTheFlowTextures() async throws {
    let harness = try await LiquidLightRendererHarness()
    let renderer = harness.renderer
    renderer.setTilt(SIMD2(0.4, 0))
    _ = try harness.renderFrames(4)
    let flowCount = try #require(renderer.flowTextures).all.count
    _ = try #require(renderer.ensureFrameTextures(width: 150, height: 225))
    #expect(renderer.flowTextures == nil)
    #expect(renderer.pendingTextureReleases.count == 7 + flowCount)
    let output = try harness.renderFrames(3)
    #expect(try harness.transfer.floats(of: output).allSatisfy { $0.isFinite })
  }
}

#endif
