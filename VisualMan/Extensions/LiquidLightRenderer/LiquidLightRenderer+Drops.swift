//
//  LiquidLightRenderer+Drops.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/6/26.
//

#if !targetEnvironment(simulator)
import Metal

extension LiquidLightRenderer {
  static let dripScatter: Float = 0.03
  static let dropLifetime: Float = 5.0
  static let sameColourSwellGain: Float = 2.4

  func detectAndEmitDrop(bass: Float, inResumeGrace: Bool) {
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
    let settled = wallClock - lastPipetteMoveWallTime > 0.3

    let transient = bass > smoothedBass * 1.8 && bass > bassBaseline
    let cooldownOK = (wallClock - lastDropWallTime) > 2.5
    if transient && cooldownOK && settled && !inResumeGrace {
      lastDropWallTime = wallClock
      emitDrop(size: 0.045 + 0.025 * hashUnit(3.3), scatter: Self.dripScatter)
    } else if wallClock >= nextDripWallTime && settled && !inResumeGrace {
      let size = 0.022 + 0.024 * hashUnit(5.1)
      emitDrop(size: hashUnit(9.9) < 0.18 ? -size : size, scatter: Self.dripScatter)
      let burst = hashUnit(11.3) < 0.15
      nextDripWallTime = wallClock + (burst ? 0.5 + 0.4 * hashUnit(7.7) : 4.0 + 5.0 * hashUnit(7.7))
    }
  }

  private func insideBeam(_ pos: SIMD2<Float>) -> SIMD2<Float> {
    let halfExtent = visibleHalfExtent
    var point = pos.clamped(lowerBound: -halfExtent * 0.85, upperBound: halfExtent * 0.85)
    let maxRadius = Self.apertureRadius * 0.78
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
    let pos = insideBeam(pipettePos + jitter)
    let (layer, ontoSameColour) = size < 0 ? (pipetteLayer, false) : chooseBottle(at: pos)
    drops[nextDropSlot] = SIMD4<Float>(pos.x, pos.y, wallClock, Float(layer))
    dropSizes[nextDropSlot] = size
    dropSwellGains[nextDropSlot] = ontoSameColour ? Self.sameColourSwellGain : 1
    nextDropSlot = (nextDropSlot + 1) % 4
  }

  private func chooseBottle(at pos: SIMD2<Float>) -> (layer: Int, ontoSameColour: Bool) {
    let under = phaseUnder(pos)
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
    let slot = Int(sharedEvent.signaledValue % UInt64(Self.probeSlots))
    let probes = (probeBuffer.contents() + slot * Self.probeSlotStride)
      .bindMemory(to: SIMD4<Float>.self, capacity: Self.probeCount)
    let offset = pos - pipettePos
    var index = 0
    if abs(offset.x) > Self.dripScatter * 0.5 || abs(offset.y) > Self.dripScatter * 0.5 {
      index = abs(offset.x) >= abs(offset.y) ? (offset.x > 0 ? 1 : 2) : (offset.y > 0 ? 3 : 4)
    }
    return probes[index]
  }

  static var probeSlotStride: Int { probeCount * MemoryLayout<SIMD4<Float>>.stride }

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

  func rippleUniforms() -> LiquidLightDrops {
    func ripple(_ slot: Int) -> SIMD4<Float> {
      guard let age = dropAge(slot) else { return SIMD4<Float>(0, 0, -1, 0) }
      return SIMD4<Float>(drops[slot].x, drops[slot].y, age, abs(dropSizes[slot]))
    }
    return LiquidLightDrops(ripple0: ripple(0), ripple1: ripple(1), ripple2: ripple(2), ripple3: ripple(3))
  }

  func probePipette(encoder: GPUComputeEncoder, phase: MTLTexture) {
    encoder.setComputePipelineState(probePipeline)
    argumentTable.setTexture(phase, index: 0)
    let params = LiquidProbeParams(simSize: SIMD2<Float>(Float(simWidth), Float(simHeight)),
                                   center: pipettePos,
                                   offset: SIMD2<Float>(repeating: Self.dripScatter))
    argumentTable.setAddress(writeUniform(params), index: 0)
    let slot = Int(frameNumber % UInt64(Self.probeSlots))
    argumentTable.setAddress(GPUBufferAddress(probeBuffer, offset: slot * Self.probeSlotStride), index: 1)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: Self.probeCount, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: Self.probeCount, height: 1, depth: 1))
  }
}

#endif
