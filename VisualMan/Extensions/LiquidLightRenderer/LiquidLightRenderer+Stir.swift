//
//  LiquidLightRenderer+Stir.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Metal

extension LiquidLightRenderer {
  struct StirringFinger {
    var id: ObjectIdentifier
    var target: SIMD2<Float>
    var tip: SIMD2<Float>
    var stirredFrom: SIMD2<Float>
    var velocity: SIMD2<Float> = .zero
  }

  static let maxStirringFingers = 4
  static let tineRadius: Float = 0.02
  static let fingerSmoothingSeconds: Float = 0.025
  static let stirSettleSeconds: Float = 5
  static let stirCohesion: Float = 0.4
  static let maxStirSpeed: Float = 0.6
  static let touchDentSize: Float = 0.022

  func setTouches(_ touches: [VisualizerTouch]) {
    fingers.removeAll { finger in !touches.contains { $0.id == finger.id } }
    for touch in touches {
      let position = dishPosition(SIMD2(Float(touch.position.x), Float(touch.position.y)))
      if let index = fingers.firstIndex(where: { $0.id == touch.id }) {
        fingers[index].target = position
      } else if fingers.count < Self.maxStirringFingers {
        fingers.append(StirringFinger(id: touch.id, target: position, tip: position, stirredFrom: position))
        let size = Self.touchDentSize * (1 + Float(touch.pressure))
        pendingImpacts.append(WaveImpact(position: position, size: size))
        if pendingImpacts.count > 4 { pendingImpacts.removeFirst() }
      }
    }
  }

  private func dishPosition(_ position: SIMD2<Float>) -> SIMD2<Float> {
    let point = (position - 0.5) * dishExtent
    let distance = (point * point).sum().squareRoot()
    let limit = Self.apertureRadius - Self.tineRadius * 0.5
    return distance > limit ? point * (limit / distance) : point
  }

  func updateStirring() {
    let blend = 1 - exp(-frameDt / Self.fingerSmoothingSeconds)
    var isMoving = false
    for index in fingers.indices {
      let step = (fingers[index].target - fingers[index].tip) * blend
      fingers[index].tip += step
      let velocity = frameDt > 0 ? step / frameDt : .zero
      let speed = (velocity * velocity).sum().squareRoot()
      fingers[index].velocity = speed > Self.maxStirSpeed ? velocity * (Self.maxStirSpeed / speed) : velocity
      if speed > 0.01 { isMoving = true }
    }
    if isMoving {
      stirred = min(1, stirred + frameDt / 0.2)
    } else {
      stirred *= exp(-frameDt / Self.stirSettleSeconds)
      if stirred < 1e-3 { stirred = 0 }
    }
  }

  var stirWakes: LiquidLightDrops {
    func wake(_ index: Int) -> SIMD4<Float> {
      guard index < fingers.count else { return .zero }
      let finger = fingers[index]
      let centre = finger.tip + dishExtent * 0.5
      return SIMD4(centre.x, centre.y, finger.velocity.x, finger.velocity.y)
    }
    return LiquidLightDrops(slot0: wake(0), slot1: wake(1), slot2: wake(2), slot3: wake(3))
  }

  private func takeStrokes() -> [SIMD4<Float>] {
    var strokes = [SIMD4<Float>]()
    for index in fingers.indices {
      let from = fingers[index].stirredFrom
      let tip = fingers[index].tip
      let moved = tip - from
      guard (moved * moved).sum().squareRoot() > 1e-5 else { continue }
      strokes.append(SIMD4(from.x, from.y, tip.x, tip.y))
      fingers[index].stirredFrom = tip
    }
    return strokes
  }

  func stirPhase(encoder: GPUComputeEncoder, phase: MTLTexture, scratch: MTLTexture, waves: WaveTextures) {
    let strokes = takeStrokes()
    guard !strokes.isEmpty else { return }
    func stroke(_ index: Int) -> SIMD4<Float> { index < strokes.count ? strokes[index] : .zero }
    let params = LiquidStirParams(extent: dishExtent, tineRadius: Self.tineRadius, dishRadius: Self.apertureRadius,
                                  strokeCount: UInt32(strokes.count),
                                  strokes: LiquidLightDrops(slot0: stroke(0), slot1: stroke(1),
                                                            slot2: stroke(2), slot3: stroke(3)))
    keepingVolume(encoder: encoder, phase: phase, scratch: scratch, before: waves.now, after: waves.now) {
      encoder.setComputePipelineState(pipelines.stir)
      argumentTable.setTexture(phase, index: 0)
      argumentTable.setTexture(scratch, index: 1)
      argumentTable.setAddress(writeUniform(params), index: 0)
      encoder.dispatchThreads(threadsPerGrid: MTLSize(width: phase.width, height: phase.height, depth: 1),
                              threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    }
  }
}

#endif
