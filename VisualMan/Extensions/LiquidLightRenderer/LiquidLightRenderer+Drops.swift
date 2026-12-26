//
//  LiquidLightRenderer+Drops.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/6/26.
//

#if !targetEnvironment(simulator)
import Metal

extension LiquidLightRenderer {
  static let dripScatter: Float = 0.03 * dishZoom
  static let pooledScatter: Float = 0.3
  static let pooledWaterShare: Float = 0.5
  static let dropSpreadSeconds: Float = 0.85
  static let dropRunSpeed: Float = 0.5 * dishZoom
  static let uphillLanding: Float = 0.3
  static let landingDepth: Float = 0.5
  static let strandedDepth: Float = 0.15
  static let tiltedDropThreshold: Float = 0.04
  static let dropLifetime: Float = 5.0
  static let sameColourSwellGain: Float = 2.4

  var dropsRunDownhill: Bool { sloshAmount > Self.tiltedDropThreshold }

  private var waterShare: Float {
    if dropsRunDownhill { return 0 }
    return isPooled ? Self.pooledWaterShare : 0.18
  }

  func runDropsDownhill() {
    guard dropsRunDownhill else { return }
    let step = slosh * (Self.dropRunSpeed * frameDt)
    for slot in drops.indices {
      guard let age = dropAge(slot), age < Self.dropSpreadSeconds else { continue }
      if landingProbes[nearestLanding(to: SIMD2(drops[slot].x, drops[slot].y))].depth < Self.strandedDepth {
        drops[slot].z = -1
        continue
      }
      let moved = insideBeam(SIMD2<Float>(drops[slot].x, drops[slot].y) + step, edge: 0.95, radius: 0.92)
      drops[slot].x = moved.x
      drops[slot].y = moved.y
    }
  }

  func detectAndEmitDrop(bass: Float, inResumeGrace: Bool) {
    runDropsDownhill()
    let bassBaseline: Float = 0.08
    let bassUpTau: Float = 0.06
    let bassDownTau: Float = 0.20
    let bassA = 1 - exp(-frameDt / (bass > smoothedBass ? bassUpTau : bassDownTau))
    smoothedBass += (bass - smoothedBass) * bassA

    if wallClock >= nextPipetteMoveWallTime {
      pipettePos = insideBeam(SIMD2<Float>((hashUnit(6.1) - 0.5) * 1.5,
                                           (hashUnit(8.3) - 0.5) * 1.5) * visibleHalfExtent)
      pipetteLayer = Int(hashUnit(4.3) * 4) % 4
      lastPipetteMoveWallTime = wallClock
      nextPipetteMoveWallTime = wallClock + 10 + 12 * hashUnit(2.2)
    }
    if isPooled { nextDripWallTime = min(nextDripWallTime, wallClock + (dropsRunDownhill ? 3.2 : 1.3)) }
    let settled = wallClock - lastPipetteMoveWallTime > 0.3

    let transient = bass > smoothedBass * 1.8 && bass > bassBaseline
    let cooldownOK = (wallClock - lastDropWallTime) > 2.5
    if transient && cooldownOK && settled && !inResumeGrace {
      lastDropWallTime = wallClock
      emitDrop(size: (0.045 + 0.025 * hashUnit(3.3)) * Self.dishZoom, scatter: Self.dripScatter)
    } else if wallClock >= nextDripWallTime && (settled || isPooled) && !inResumeGrace {
      let size = (0.022 + 0.024 * hashUnit(5.1)) * Self.dishZoom
      emitDrop(size: hashUnit(9.9) < waterShare ? -size : size,
               scatter: isPooled ? Self.pooledScatter : Self.dripScatter)
      let burst = hashUnit(11.3) < 0.15
      if dropsRunDownhill {
        nextDripWallTime = wallClock + 1.8 + 1.4 * hashUnit(7.7)
      } else if isPooled {
        nextDripWallTime = wallClock + 0.7 + 0.6 * hashUnit(7.7)
      } else {
        nextDripWallTime = wallClock + (burst ? 0.5 + 0.4 * hashUnit(7.7) : 4.0 + 5.0 * hashUnit(7.7))
      }
    }
  }

  private func insideBeam(_ pos: SIMD2<Float>, edge: Float = 0.85, radius: Float = 0.78) -> SIMD2<Float> {
    let halfExtent = visibleHalfExtent
    var point = pos.clamped(lowerBound: -halfExtent * edge, upperBound: halfExtent * edge)
    let maxRadius = Self.apertureRadius * radius
    let distance = (point.x * point.x + point.y * point.y).squareRoot()
    if distance > maxRadius { point *= maxRadius / distance }
    return point
  }

  private func hashUnit(_ salt: Float) -> Float {
    let hashed = sin(Float(frameNumber) * 0.6180339 * salt * 12.9898) * 43758.5453
    return hashed - hashed.rounded(.down)
  }

  private var visibleHalfExtent: SIMD2<Float> {
    let longSide = Float(max(simWidth, simHeight, 1))
    return SIMD2<Float>(Float(simWidth), Float(simHeight)) / longSide * 0.5
  }

  private func emitDrop(size: Float, scatter: Float) {
    let jitter = SIMD2<Float>(hashUnit(1.7) - 0.5, hashUnit(2.9) - 0.5) * 2 * scatter
    var pos = insideBeam(pipettePos + jitter - (dropsRunDownhill ? slosh * Self.uphillLanding : .zero))
    var under = phaseUnder(pos)
    if isPooled || dropsRunDownhill {
      guard let landing = wetLanding(nearest: pos) else { return }
      pos = Self.landingSpot(landing, reach: landingReach)
      under = landingProbes[landing].phase
    }
    let (layer, ontoSameColour) = size < 0 ? (pipetteLayer, false) : chooseBottle(over: under)
    drops[nextDropSlot] = SIMD4<Float>(pos.x, pos.y, wallClock, Float(layer))
    dropSizes[nextDropSlot] = size
    pendingImpacts.append(WaveImpact(position: pos, size: abs(size)))
    if pendingImpacts.count > 4 { pendingImpacts.removeFirst() }
    if hashUnit(16.3) < 0.4 { bubbleUp(at: pos, count: 1, scatter: 1.6 * abs(size)) }
    dropSwellGains[nextDropSlot] = ontoSameColour ? Self.sameColourSwellGain : 1
    nextDropSlot = (nextDropSlot + 1) % 4
  }

  private func chooseBottle(over under: SIMD4<Float>) -> (layer: Int, ontoSameColour: Bool) {
    let present = (0..<4).filter { under[$0] > 0.2 }
    let absent = (0..<4).filter { under[$0] <= 0.2 }
    func random(_ options: [Int]) -> Int {
      options[Int(hashUnit(14.9) * Float(options.count)) % options.count]
    }

    if !present.isEmpty, hashUnit(13.1) < 0.1 || absent.isEmpty {
      return (present.contains(pipetteLayer) ? pipetteLayer : random(present), true)
    }
    if absent.contains(pipetteLayer) { return (pipetteLayer, false) }
    return (random(absent), false)
  }

  private func phaseUnder(_ pos: SIMD2<Float>) -> SIMD4<Float> {
    let probes = latestProbes
    let offset = pos - pipettePos
    var index = 0
    if abs(offset.x) > Self.dripScatter * 0.5 || abs(offset.y) > Self.dripScatter * 0.5 {
      index = abs(offset.x) >= abs(offset.y) ? (offset.x > 0 ? 1 : 2) : (offset.y > 0 ? 3 : 4)
    }
    return probes[index]
  }

  static var probeSlotStride: Int { (probeCount + 2 * landingCount) * MemoryLayout<SIMD4<Float>>.stride }

  struct LandingProbe {
    let phase: SIMD4<Float>
    let depth: Float
  }

  private var latestProbes: UnsafeMutablePointer<SIMD4<Float>> {
    let slot = Int(sharedEvent.signaledValue % UInt64(Self.probeSlots))
    return (probeBuffer.contents() + slot * Self.probeSlotStride)
      .bindMemory(to: SIMD4<Float>.self, capacity: Self.probeCount + 2 * Self.landingCount)
  }

  var landingProbes: [LandingProbe] {
    let spots = latestProbes + Self.probeCount
    return (0..<Self.landingCount).map { LandingProbe(phase: spots[$0], depth: spots[$0 + Self.landingCount].x) }
  }

  var landingReach: SIMD2<Float> {
    let beam = SIMD2<Float>(repeating: Self.apertureRadius * 0.78)
    return (visibleHalfExtent * 0.85).clamped(lowerBound: .zero, upperBound: beam)
  }

  static func landingSpot(_ index: Int, reach: SIMD2<Float>) -> SIMD2<Float> {
    let angle = Float(index) * 2.3999632
    return SIMD2(cos(angle), sin(angle)) * ((Float(index) + 0.5) / Float(landingCount)).squareRoot() * reach
  }

  private func landingDistance(_ index: Int, to pos: SIMD2<Float>) -> Float {
    let offset = Self.landingSpot(index, reach: landingReach) - pos
    return (offset * offset).sum()
  }

  private func nearestLanding(to pos: SIMD2<Float>) -> Int {
    (0..<Self.landingCount).min { landingDistance($0, to: pos) < landingDistance($1, to: pos) } ?? 0
  }

  private func wetLanding(nearest pos: SIMD2<Float>) -> Int? {
    let probes = landingProbes
    return (0..<Self.landingCount)
      .filter { probes[$0].depth >= Self.landingDepth }
      .min { landingDistance($0, to: pos) < landingDistance($1, to: pos) }
  }

  func dropAge(_ slot: Int) -> Float? {
    let birth = drops[slot].z
    let age = wallClock - birth
    guard birth >= 0, age >= 0, age <= Self.dropLifetime else { return nil }
    return age
  }

  func dropStateUniforms() -> LiquidLightDropState {
    let longSide = Float(max(simWidth, simHeight))
    func state(_ slot: Int) -> SIMD4<Float> {
      guard let age = dropAge(slot) else { return .zero }
      let sign: Float = dropSizes[slot] < 0 ? -1 : 1
      return SIMD4<Float>(abs(dropSizes[slot]) * longSide, sign, age, dropSwellGains[slot])
    }
    return LiquidLightDropState(state0: state(0), state1: state(1), state2: state(2), state3: state(3))
  }

  func probePipette(encoder: GPUComputeEncoder, phase: MTLTexture, surface: MTLTexture) {
    encoder.setComputePipelineState(pipelines.probe)
    argumentTable.setTexture(phase, index: 0)
    argumentTable.setTexture(surface, index: 1)
    let params = LiquidProbeParams(simSize: SIMD2<Float>(Float(simWidth), Float(simHeight)),
                                   center: pipettePos,
                                   offset: SIMD2<Float>(repeating: Self.dripScatter),
                                   reach: landingReach)
    argumentTable.setAddress(writeUniform(params), index: 0)
    let slot = Int(frameNumber % UInt64(Self.probeSlots))
    argumentTable.setAddress(GPUBufferAddress(probeBuffer, offset: slot * Self.probeSlotStride), index: 1)
    let count = Self.probeCount + Self.landingCount
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: count, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: count, height: 1, depth: 1))
  }
}

#endif
