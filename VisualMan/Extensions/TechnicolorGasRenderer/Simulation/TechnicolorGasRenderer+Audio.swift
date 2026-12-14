//
//  TechnicolorGasRenderer+Audio.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd

private struct GasPalette {
  let dyes: [SIMD3<Float>]

  func dye(_ hue: Float) -> SIMD3<Float> {
    let palettePosition = (hue - floor(hue)) * Float(dyes.count)
    let lowerIndex = Int(palettePosition) % dyes.count
    let upperIndex = (lowerIndex + 1) % dyes.count
    let fraction = palettePosition - floor(palettePosition)
    let blend = fraction * fraction * (3.0 - 2.0 * fraction)
    return simd_mix(dyes[lowerIndex], dyes[upperIndex], SIMD3<Float>(repeating: blend))
  }

  func color(hue: Float, amount: Float) -> SIMD3<Float> {
    dye(hue) * amount
  }
}

private let bassPalette = GasPalette(dyes: [
  SIMD3<Float>(0.00, 1.00, 1.00),
  SIMD3<Float>(0.00, 1.00, 0.75),
  SIMD3<Float>(0.30, 1.00, 0.80),
])

private let midPalette = GasPalette(dyes: [
  SIMD3<Float>(0.00, 0.75, 1.00),
  SIMD3<Float>(0.00, 0.55, 1.00),
  SIMD3<Float>(0.00, 0.35, 1.00),
])

private let highPalette = GasPalette(dyes: [
  SIMD3<Float>(1.00, 0.80, 0.00),
  SIMD3<Float>(1.00, 0.20, 0.45),
  SIMD3<Float>(1.00, 0.00, 0.90),
])

private func rotate(_ vector: SIMD2<Float>, by angle: Float) -> SIMD2<Float> {
  let cosine = cos(angle)
  let sine = sin(angle)
  return SIMD2<Float>(cosine * vector.x - sine * vector.y, sine * vector.x + cosine * vector.y)
}

private struct Nozzle {
  var anchor: SIMD2<Float>
  var direction: SIMD2<Float>
  var slide: SIMD2<Float>
  var phase: Float
}

private let bassNozzles: [Nozzle] = [
  Nozzle(anchor: SIMD2(0.20, 0.04), direction: simd_normalize(SIMD2(0.30, 0.51)),
         slide: SIMD2(1, 0), phase: 0.0),
  Nozzle(anchor: SIMD2(0.80, 0.04), direction: simd_normalize(SIMD2(-0.30, 0.51)),
         slide: SIMD2(1, 0), phase: 2.1),
]

private let midNozzles: [Nozzle] = [
  Nozzle(anchor: SIMD2(0.03, 0.58), direction: simd_normalize(SIMD2(0.47, -0.08)),
         slide: SIMD2(0, 1), phase: 0.7),
  Nozzle(anchor: SIMD2(0.97, 0.42), direction: simd_normalize(SIMD2(-0.47, 0.08)),
         slide: SIMD2(0, 1), phase: 3.3),
]

private let highNozzles: [Nozzle] = [
  Nozzle(anchor: SIMD2(0.30, 0.96), direction: simd_normalize(SIMD2(0.20, -0.46)),
         slide: SIMD2(1, 0), phase: 1.3),
  Nozzle(anchor: SIMD2(0.50, 0.96), direction: SIMD2(0.0, -1.0),
         slide: SIMD2(1, 0), phase: 4.2),
  Nozzle(anchor: SIMD2(0.70, 0.96), direction: simd_normalize(SIMD2(-0.20, -0.46)),
         slide: SIMD2(1, 0), phase: 5.6),
]

extension TechnicolorGasRenderer {
  static var jetCount: Int { bassNozzles.count + midNozzles.count + highNozzles.count }

  var technicolorThemeDye: SIMD3<Float> {
    bassPalette.dye(fmod(time * 0.05, 1.0))
  }

  static let technicolorMisregistrationShift: SIMD4<Float> = {
    let cyan = SIMD2<Float>(0.80, -0.60)
    let yellow = SIMD2<Float>(-0.47, 0.88)
    return SIMD4<Float>(lowHalf: cyan, highHalf: yellow) * renderTechnicolorMisregistrationShift
  }()

  static let technicolorMisregistrationWarp = SIMD4<Float>(
    renderTechnicolorMisregistrationRotation, -0.6 * renderTechnicolorMisregistrationScale,
    -0.7 * renderTechnicolorMisregistrationRotation, renderTechnicolorMisregistrationScale)
}

extension TechnicolorGasRenderer {
  func injectAudioSplats(encoder: GPUComputeEncoder,
                         bass: Float,
                         mid: Float,
                         high: Float,
                         suppressed: Bool) {
    let high = min(high * Self.highBandGain, 1.0)
    updateDynamics(bass: bass, mid: mid, high: high)
    if suppressed { return }

    if bass > 0.01 {
      collectBassJets(bass: bass)
      flushSplats(encoder: encoder)
    }
    if mid > 0.01 {
      collectMidJets(mid: mid)
      flushSplats(encoder: encoder)
    }
    if high > 0.02 {
      collectHighJets(high: high)
      flushSplats(encoder: encoder)
    }
  }

  private func flushSplats(encoder: GPUComputeEncoder) {
    for cluster in splatClusters(forceSplats) {
      dispatchBatchedSplats(encoder: encoder, texture: velocityA, cluster: cluster, isVelocity: true)
      dispatchBatchedSplats(encoder: encoder, texture: flowMapStartVelocity, cluster: cluster, isVelocity: true)
    }
    for cluster in splatClusters(dyeSplats) {
      dispatchBatchedSplats(encoder: encoder, texture: dyeA, cluster: cluster, isVelocity: false)
    }
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    forceSplats.removeAll(keepingCapacity: true)
    dyeSplats.removeAll(keepingCapacity: true)
  }

  struct SplatCluster {
    var minX: Int
    var minY: Int
    var maxX: Int
    var maxY: Int
    var splats: [(index: Int, params: SplatParams)]

    func overlaps(_ other: SplatCluster) -> Bool {
      minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }
  }

  func splatClusters(_ splats: [SplatParams]) -> [SplatCluster] {
    let rMult: Float = sqrt(6.0)
    var clusters: [SplatCluster] = []
    for (index, splat) in splats.enumerated() {
      let reach = splat.radius * rMult
      var cluster = SplatCluster(minX: max(0, Int(floor(splat.position.x - reach))),
                                 minY: max(0, Int(floor(splat.position.y - reach))),
                                 maxX: min(gridWidth, Int(ceil(splat.position.x + reach))),
                                 maxY: min(gridHeight, Int(ceil(splat.position.y + reach))),
                                 splats: [(index, splat)])
      while let hit = clusters.firstIndex(where: { $0.overlaps(cluster) }) {
        let other = clusters.remove(at: hit)
        cluster.minX = min(cluster.minX, other.minX)
        cluster.minY = min(cluster.minY, other.minY)
        cluster.maxX = max(cluster.maxX, other.maxX)
        cluster.maxY = max(cluster.maxY, other.maxY)
        cluster.splats += other.splats
      }
      cluster.splats.sort { $0.index < $1.index }
      clusters.append(cluster)
    }
    return clusters
  }

  private func dispatchBatchedSplats(encoder: GPUComputeEncoder,
                                     texture: MTLTexture,
                                     cluster: SplatCluster,
                                     isVelocity: Bool) {
    let regionW = cluster.maxX - cluster.minX
    let regionH = cluster.maxY - cluster.minY
    if regionW <= 0 || regionH <= 0 { return }

    let pass = isVelocity
      ? velocityPass(pipelines.splatBatch, packed: pipelines.splatBatchPacked, velocity: texture)
      : (pipeline: pipelines.splatBatch, texture: texture)
    encoder.setComputePipelineState(pass.pipeline)
    argumentTable.setTexture(pass.texture, index: 0)
    argumentTable.setAddress(writeUniformArray(cluster.splats.map(\.params)), index: 0)
    let count = UInt32(cluster.splats.count)
    argumentTable.setAddress(writeUniform(count), index: 1)
    let origin = SIMD2<UInt32>(UInt32(cluster.minX), UInt32(cluster.minY))
    argumentTable.setAddress(writeUniform(origin), index: 2)
    let batch = SplatBatchParams(velocityMode: isVelocity ? 1 : 0,
                                 clumping: Self.emitterClumping,
                                 clumpScale: 1 / (gridScale * Self.emitterClumpSize),
                                 clumpHue: Self.emitterClumpHue)
    argumentTable.setAddress(writeUniform(batch), index: 3)
    dispatchGrid(encoder: encoder, width: regionW, height: regionH)
  }

  private func updateDynamics(bass: Float, mid: Float, high: Float) {
    if !dynamicsWarm {
      bassFast = bass; midFast = mid; highFast = high
      bassEnvelope = bass; midEnvelope = mid; highEnvelope = high
      bassBurst = 0; midBurst = 0; highBurst = 0
      dynamicsWarm = true
    }
    trackBand(level: bass, fast: &bassFast, envelope: &bassEnvelope, burst: &bassBurst)
    trackBand(level: mid, fast: &midFast, envelope: &midEnvelope, burst: &midBurst)
    trackBand(level: high, fast: &highFast, envelope: &highEnvelope, burst: &highBurst)

    let swell = max(dynamics(level: bass, envelope: bassEnvelope),
                    dynamics(level: mid, envelope: midEnvelope),
                    dynamics(level: high, envelope: highEnvelope))
    let swellTerm = simd_clamp((swell - 1.0) / (Self.dynamicsMax - 1.0), 0, 1)
    let burstTerm = min(max(bassBurst, midBurst, highBurst) / 2.5, 1.0)
    lastExcitement = simd_clamp(swellTerm * 0.7 + burstTerm * 0.6, 0, 1)
  }

  private func trackBand(level: Float, fast: inout Float, envelope: inout Float, burst: inout Float) {
    let hit = max(0, level - fast) / max(envelope, Self.dynamicsFloor)
    burst = max(burst * exp(-frameDt / Self.burstDecaySeconds), min(hit, 2.5))
    fast += (level - fast) * (1 - exp(-frameDt / Self.transientFollowerSeconds))
    envelope += (level - envelope) * (1 - exp(-frameDt / Self.dynamicsEnvelopeSeconds))
  }

  private func dynamics(level: Float, envelope: Float) -> Float {
    simd_clamp(level / max(envelope, Self.dynamicsFloor), Self.dynamicsMin, Self.dynamicsMax)
  }

  private struct DynamicsScales {
    let speed: Float
    let volume: Float
    let drive: Float
    let dye: Float
  }

  private func dynamicsScales(_ dyn: Float) -> DynamicsScales {
    DynamicsScales(speed: pow(dyn, Self.dynamicsSpeedExponent),
                   volume: pow(dyn, Self.dynamicsVolumeExponent),
                   drive: pow(dyn, 0.5),
                   dye: pow(dyn, 0.8))
  }

  private func emitJet(_ nozzle: Nozzle,
                       slot: Int,
                       speed: Float,
                       radius: Float,
                       strength: Float,
                       wobble: Float,
                       slideAmount: Float,
                       color: SIMD3<Float>,
                       clumpColor: SIMD3<Float>,
                       density: Float) {
    let flap = 1.0 + Self.excitementWobbleGain * lastExcitement
    let angle = (sin(wobblePhase * 0.9 + nozzle.phase)
                 + 0.4 * lastExcitement * sin(wobblePhase * 3.1 + nozzle.phase * 2.3)) * wobble * flap
    let dir = rotate(nozzle.direction, by: angle)
    let slide = nozzle.slide * sin(time * 0.37 + nozzle.phase * 1.7) * slideAmount
    let pos = (nozzle.anchor + slide) * SIMD2<Float>(Float(gridWidth), Float(gridHeight))

    var travel = jetTravel[slot] + dir * speed * frameDt * Self.advectionTimeScale
    travel -= 4096 * (travel / 4096).rounded(.towardZero)
    jetTravel[slot] = travel

    forceSplats.append(SplatParams(position: pos,
                                   value: SIMD3<Float>(dir.x * speed, dir.y * speed, strength),
                                   radius: radius))
    dyeSplats.append(SplatParams(position: pos + dir * radius * 0.8,
                                 value: color * Self.dyeInjectionScale,
                                 radius: radius * 1.4,
                                 weight: density * Self.dyeInjectionScale,
                                 clumpOffset: travel,
                                 clumpValue: clumpColor * Self.dyeInjectionScale))
  }

  private func collectBassJets(bass: Float) {
    let scale = gridScale
    let hit = bassBurst * Self.burstGain + highBurst * Self.percussiveSpillGain
    let dyn = dynamicsScales(dynamics(level: bass, envelope: bassEnvelope))

    let speed = (Self.bassJetSpeed + bass * Self.bassJetSpeedRange) * dyn.speed * (1.0 + hit)
    let radius = scale * Self.bassJetRadius * (0.5 + bass * 1.0) * dyn.volume * (1.0 + hit * 0.6)
    let strength = min((0.3 + bass * 0.3 + hit * 0.8) * dyn.drive, 1.0)
    let hue = fmod(time * 0.05, 1.0)
    let brightness = (0.35 + bass * 0.9) * dyn.dye * (1.0 + hit * 0.5)
    let density = Self.bassGasWeight * brightness

    for (nozzleIndex, nozzle) in bassNozzles.enumerated() {
      let nozzleHue = hue + Float(nozzleIndex) * 0.08
      let nozzleColor = bassPalette.color(hue: nozzleHue, amount: brightness)
      let clumpColor = bassPalette.color(hue: nozzleHue + Self.emitterClumpHueShift, amount: brightness)
      emitJet(nozzle, slot: nozzleIndex, speed: speed, radius: radius, strength: strength,
              wobble: 0.30, slideAmount: 0.05, color: nozzleColor, clumpColor: clumpColor,
              density: density)
    }
  }

  private func collectMidJets(mid: Float) {
    let scale = gridScale
    let hit = midBurst * Self.burstGain + highBurst * Self.percussiveSpillGain
    let dyn = dynamicsScales(dynamics(level: mid, envelope: midEnvelope))

    let speed = (Self.midJetSpeed + mid * Self.midJetSpeedRange) * dyn.speed * (1.0 + hit)
    let radius = scale * Self.midJetRadius * (0.5 + mid * 0.9) * dyn.volume * (1.0 + hit * 0.6)
    let strength = min((0.25 + mid * 0.3 + hit * 0.8) * dyn.drive, 1.0)

    for (nozzleIndex, nozzle) in midNozzles.enumerated() {
      let hue = fmod(time * 0.07 + Float(nozzleIndex) * 0.45, 1.0)
      let brightness = (0.3 + mid * 0.9) * dyn.dye * (1.0 + hit * 0.5)
      let color = midPalette.color(hue: hue, amount: brightness)
      let clumpColor = midPalette.color(hue: hue + Self.emitterClumpHueShift, amount: brightness)
      emitJet(nozzle, slot: bassNozzles.count + nozzleIndex, speed: speed, radius: radius, strength: strength,
              wobble: 0.45, slideAmount: 0.08, color: color, clumpColor: clumpColor,
              density: Self.midGasWeight * brightness)
    }
  }

  private func collectHighJets(high: Float) {
    let scale = gridScale
    let hit = highBurst * Self.burstGain
    let dyn = dynamicsScales(dynamics(level: high, envelope: highEnvelope))

    let speed = (Self.highJetSpeed + high * Self.highJetSpeedRange) * dyn.speed * (1.0 + hit)
    let radius = scale * Self.highJetRadius * (0.5 + high * 1.0) * dyn.volume * (1.0 + hit * 0.8)
    let strength = min((0.2 + high * 0.3 + hit * 0.8) * dyn.drive, 1.0)

    for (nozzleIndex, nozzle) in highNozzles.enumerated() {
      let hue = fmod(time * 0.09 + Float(nozzleIndex) * 0.3, 1.0)
      let brightness = (0.35 + high * 1.0) * dyn.dye * (1.0 + hit * 0.6)
      let color = highPalette.color(hue: hue, amount: brightness)
      let clumpColor = highPalette.color(hue: hue + Self.emitterClumpHueShift, amount: brightness)
      emitJet(nozzle, slot: bassNozzles.count + midNozzles.count + nozzleIndex,
              speed: speed, radius: radius, strength: strength,
              wobble: 0.6, slideAmount: 0.04, color: color, clumpColor: clumpColor,
              density: Self.highGasWeight * brightness)
    }
  }
}

#endif
