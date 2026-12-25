//
//  TechnicolorGasRenderer+Swirls.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal
import simd

enum SplatMode: UInt32 {
  case dye, push, spin
}

struct Swirl {
  let id: UInt32
  var position: SIMD2<Float>
  var birthRadius: Float
  var direction: Float
  var age: Float = 0
  var drift = SIMD2<Float>(0, 0)
  var measuredRate: Float = 0

  private var lifeShare: Float { age / TechnicolorGasRenderer.swirlLife }

  var isSpent: Bool { lifeShare >= 1 }

  var radius: Float {
    birthRadius * (1 + TechnicolorGasRenderer.swirlSpread * min(lifeShare, 1)).squareRoot()
  }

  var coreRate: Float {
    let envelope = simd_smoothstep(0, 0.15, lifeShare) * (1 - simd_smoothstep(0.45, 1, lifeShare))
    let thinning = birthRadius * birthRadius / (radius * radius)
    return direction * envelope * thinning * 2 * .pi / TechnicolorGasRenderer.swirlTurnTime
  }

  func push(over frameDt: Float) -> Float {
    let missing = direction * (coreRate - measuredRate)
    return direction * simd_clamp(missing, 0, abs(coreRate)) * (1 - exp(-frameDt / TechnicolorGasRenderer.swirlGrip))
  }
}

struct SwirlSeed {
  var position: SIMD2<Float>
  var direction: Float
}

struct SwirlField {
  static let ringShare: Float = pow(1 - 1 / (support * support), 3)
  static let support: Float = 2.5

  private(set) var swirls: [Swirl] = []
  var seeds: [SwirlSeed] = []
  private var nextID: UInt32 = 0
  private var probed: [Int: [UInt32]] = [:]

  mutating func reset() {
    swirls.removeAll(keepingCapacity: true)
    seeds.removeAll(keepingCapacity: true)
    probed.removeAll(keepingCapacity: true)
  }

  mutating func advance(by frameDt: Float, gridSize: SIMD2<Float>) {
    for index in swirls.indices {
      swirls[index].age += frameDt
      swirls[index].position += swirls[index].drift * frameDt
    }
    settleNeighbours(frameDt: frameDt)
    swirls.removeAll { swirl in
      swirl.isSpent || any(swirl.position .< 0) || any(swirl.position .> gridSize)
    }
  }

  mutating func plantSeeds(gridSize: SIMD2<Float>, gridScale: Float) {
    defer { seeds.removeAll(keepingCapacity: true) }
    for seed in seeds.shuffled() {
      let sizeRange = log(TechnicolorGasRenderer.swirlMinRadius)...log(TechnicolorGasRenderer.swirlMaxRadius)
      let radius = gridScale * exp(Float.random(in: sizeRange))
      plant(seed, radius: radius, gridSize: gridSize)
    }
  }

  @discardableResult
  mutating func plant(_ seed: SwirlSeed, radius: Float, gridSize: SIMD2<Float>) -> Bool {
    let margin = SIMD2<Float>(repeating: radius)
    guard swirls.count < TechnicolorGasRenderer.swirlCount,
          all(seed.position .>= margin), all(seed.position .<= gridSize - margin) else { return false }
    let crowded = swirls.contains { other in
      simd_distance(other.position, seed.position) < TechnicolorGasRenderer.swirlSpacing * (other.radius + radius)
    }
    guard !crowded else { return false }
    swirls.append(Swirl(id: nextID, position: seed.position, birthRadius: radius, direction: seed.direction))
    nextID &+= 1
    return true
  }

  private mutating func settleNeighbours(frameDt: Float) {
    var first = 0
    while first < swirls.count {
      var second = first + 1
      while second < swirls.count {
        let gap = simd_distance(swirls[first].position, swirls[second].position)
        guard gap < 0.8 * (swirls[first].radius + swirls[second].radius) else {
          second += 1
          continue
        }
        if swirls[first].direction == swirls[second].direction {
          swirls[first] = merged(swirls[first], swirls[second])
          swirls.remove(at: second)
        } else {
          swirls[first].age += frameDt
          swirls[second].age += frameDt
          second += 1
        }
      }
      first += 1
    }
  }

  private func merged(_ one: Swirl, _ other: Swirl) -> Swirl {
    let areas = SIMD2<Float>(one.birthRadius * one.birthRadius, other.birthRadius * other.birthRadius)
    let share = areas.y / areas.sum()
    var result = areas.x >= areas.y ? one : other
    result.position = simd_mix(one.position, other.position, SIMD2(repeating: share))
    result.drift = simd_mix(one.drift, other.drift, SIMD2(repeating: share))
    result.age = simd_mix(one.age, other.age, share)
    result.birthRadius = areas.sum().squareRoot()
    return result
  }

  mutating func markProbed(slot: Int) {
    probed[slot] = swirls.map(\.id)
  }

  mutating func takeReadings(slot: Int, from readings: UnsafePointer<SIMD4<Float>>, timeScale: Float) {
    guard let ids = probed.removeValue(forKey: slot) else { return }
    for (offset, id) in ids.enumerated() {
      guard let index = swirls.firstIndex(where: { $0.id == id }) else { continue }
      let reading = readings[offset] * timeScale
      guard reading.x.isFinite, reading.y.isFinite, reading.z.isFinite else { continue }
      swirls[index].drift = SIMD2(reading.x, reading.y)
      swirls[index].measuredRate = reading.z / Self.ringShare
    }
  }
}

extension TechnicolorGasRenderer {
  static let swirlReadingsOffset: Int = 32

  func seedSwirl(puff: Puff, position: SIMD2<Float>, heading: SIMD2<Float>, radius: Float) {
    let isDue = puff.age >= Self.swirlSeedDelay && puff.age - frameDt < Self.swirlSeedDelay
    guard isDue, puff.strength > 0.5, Float.random(in: 0...1) < Self.swirlChance else { return }
    let side: Float = Float.random(in: 0...1) < 0.5 ? -1 : 1
    let across = SIMD2<Float>(-heading.y, heading.x) * side
    let edge = position + (heading * 2.2 + across * 1.3) * radius
    swirls.seeds.append(SwirlSeed(position: edge, direction: side))
  }

  func consumeSwirlReadings() {
    let slot = currentStretchStatsSlot
    let readings = stretchStatsBuffer.contents() + slot * Self.stretchStatsStride + Self.swirlReadingsOffset
    swirls.takeReadings(slot: slot, from: readings.assumingMemoryBound(to: SIMD4<Float>.self),
                        timeScale: Self.advectionTimeScale)
  }

  func driveSwirls(encoder: GPUComputeEncoder) {
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    let gridSize = SIMD2<Float>(Float(gridWidth), Float(gridHeight))
    swirls.advance(by: frameDt, gridSize: gridSize)
    swirls.plantSeeds(gridSize: gridSize, gridScale: gridScale)
    guard !swirls.swirls.isEmpty else { return }

    probeSwirls(encoder: encoder)
    let spins = swirls.swirls.compactMap { swirl -> SplatParams? in
      let rate = swirl.push(over: frameDt) / Self.advectionTimeScale
      guard abs(rate) > 1e-6 else { return nil }
      return SplatParams(position: swirl.position, value: SIMD3(rate, 0, 0), radius: swirl.radius * SwirlField.support)
    }
    guard !spins.isEmpty else { return }
    for cluster in splatClusters(spins, reach: 1) {
      dispatchBatchedSplats(encoder: encoder, texture: velocityA, cluster: cluster, mode: .spin)
      dispatchBatchedSplats(encoder: encoder, texture: flowMapStartVelocity, cluster: cluster, mode: .spin)
    }
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  private func probeSwirls(encoder: GPUComputeEncoder) {
    let probes = swirls.swirls.map { SIMD4<Float>($0.position.x, $0.position.y, $0.radius, 0) }
    encoder.setComputePipelineState(pipelines.swirlProbe)
    argumentTable.setTexture(velocityA, index: 0)
    argumentTable.setAddress(writeUniformArray(probes), index: 0)
    argumentTable.setAddress(currentStretchStatsAddress + Self.swirlReadingsOffset, index: 1)
    dispatchGrid(encoder: encoder, width: probes.count, height: 1)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    swirls.markProbed(slot: currentStretchStatsSlot)
  }
}

#endif
