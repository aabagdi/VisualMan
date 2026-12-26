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

struct SplatBatchParams {
  var clumping: Float
  var clumpScale: Float
  var clumpHue: Float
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
    expansionSources.removeAll(keepingCapacity: true)
    freshSources.removeAll(keepingCapacity: true)
    if suppressed { return }

    let heldBass = bassBand.puff.held(bass)
    let heldMid = midBand.puff.held(mid)
    let heldHigh = highBand.puff.held(high)
    if heldBass > 0.01 { collectBassJets(bass: heldBass) }
    if heldMid > 0.01 { collectMidJets(mid: heldMid) }
    if heldHigh > 0.02 { collectHighJets(high: heldHigh) }
    flushSplats(encoder: encoder)
  }

  private func flushSplats(encoder: GPUComputeEncoder) {
    for cluster in splatClusters(forceSplats) {
      dispatchSplats(encoder: encoder, cluster: cluster, mode: .push)
    }
    for cluster in splatClusters(dyeSplats) {
      dispatchSplats(encoder: encoder, cluster: cluster, mode: .dye)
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

  func splatClusters(_ splats: [SplatParams], reach reachScale: Float = Float(6).squareRoot()) -> [SplatCluster] {
    var clusters: [SplatCluster] = []
    for (index, splat) in splats.enumerated() {
      let reach = splat.radius * reachScale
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

  func dispatchSplats(encoder: GPUComputeEncoder, cluster: SplatCluster, mode: SplatMode) {
    let regionW = cluster.maxX - cluster.minX
    let regionH = cluster.maxY - cluster.minY
    if regionW <= 0 || regionH <= 0 { return }

    argumentTable.setAddress(writeUniformArray(cluster.splats.map(\.params)), index: 0)
    let count = UInt32(cluster.splats.count)
    argumentTable.setAddress(writeUniform(count), index: 1)
    let origin = SIMD2<UInt32>(UInt32(cluster.minX), UInt32(cluster.minY))
    argumentTable.setAddress(writeUniform(origin), index: 2)

    if mode == .dye {
      let batch = SplatBatchParams(clumping: Self.emitterClumping,
                                   clumpScale: 1 / (gridScale * Self.emitterClumpSize),
                                   clumpHue: Self.emitterClumpHue)
      encoder.setComputePipelineState(pipelines.splatBatch)
      argumentTable.setTexture(dyeA, index: 0)
      argumentTable.setTexture(clumpNoise, index: 1)
      argumentTable.setAddress(writeUniform(batch), index: 3)
    } else {
      let flow = velocityPass(pipelines.velocitySplats, packed: pipelines.velocitySplatsPacked, velocity: velocityA)
      let start = velocityPass(pipelines.velocitySplats, packed: pipelines.velocitySplatsPacked,
                               velocity: flowMapStartVelocity)
      encoder.setComputePipelineState(flow.pipeline)
      argumentTable.setTexture(flow.texture, index: 0)
      argumentTable.setTexture(start.texture, index: 1)
      argumentTable.setAddress(writeUniform(UInt32(mode == .spin ? 1 : 0)), index: 3)
    }
    dispatchGrid(encoder: encoder, width: regionW, height: regionH)
  }

  private func updateDynamics(bass: Float, mid: Float, high: Float) {
    if !dynamicsWarm {
      bassBand = BandDynamics(envelope: bass, fast: bass)
      midBand = BandDynamics(envelope: mid, fast: mid)
      highBand = BandDynamics(envelope: high, fast: high)
      dynamicsWarm = true
    }
    trackBand(&bassBand, level: bass)
    trackBand(&midBand, level: mid)
    trackBand(&highBand, level: high)

    let swell = max(dynamics(level: bass, envelope: bassBand.envelope),
                    dynamics(level: mid, envelope: midBand.envelope),
                    dynamics(level: high, envelope: highBand.envelope))
    let swellTerm = simd_clamp((swell - 1.0) / (Self.dynamicsMax - 1.0), 0, 1)
    let burstTerm = min(max(bassBand.burst, midBand.burst, highBand.burst) / 2.5, 1.0)
    lastExcitement = simd_clamp(swellTerm * 0.7 + burstTerm * 0.6, 0, 1)
  }

  private func trackBand(_ band: inout BandDynamics, level: Float) {
    let rise = max(0, level - band.fast)
    let hit = rise / max(band.envelope, Self.dynamicsFloor)
    let puffHit = rise / max(band.envelope, Self.puffQuietFloor)
    band.burst = max(band.burst * exp(-frameDt / Self.burstDecaySeconds), min(hit, 2.5))
    band.fast += (level - band.fast) * (1 - exp(-frameDt / Self.transientFollowerSeconds))
    band.envelope += (level - band.envelope) * (1 - exp(-frameDt / Self.dynamicsEnvelopeSeconds))
    band.puff.advance(by: frameDt, hit: puffHit, level: level)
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
                       density: Float,
                       puff: Puff) {
    let gate = puff.gate
    let speed = speed * (0.6 + 0.4 * gate)
    let fullRadius = max(radius * Self.puffVolume, gridScale * Self.puffMinRadius * puff.strength)
    let radius = fullRadius * (0.6 + 0.4 * max(gate, puff.air))
    let richness = max(1, Self.puffMinBrightness * puff.strength / max(color.max(), 1e-3))
    let dye = Self.dyeInjectionScale * Self.puffDensity * gate * richness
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
                                   value: SIMD3<Float>(dir.x * speed, dir.y * speed, strength * (0.4 + 0.6 * gate)),
                                   radius: radius))
    dyeSplats.append(SplatParams(position: pos + dir * radius * 0.8,
                                 value: color * dye,
                                 radius: radius * 1.4,
                                 weight: density * dye,
                                 clearing: puff.clearing(over: frameDt),
                                 clumpOffset: travel,
                                 clumpValue: clumpColor * dye))

    seedSwirl(puff: puff, position: pos, heading: dir, radius: fullRadius)
    if puff.pressure > 0.02 {
      let core = pos + dir * radius * 0.8
      freshSources.append(SIMD4<Float>(core.x, core.y, radius * 1.8, min(puff.pressure * 1.5, 1)))
    }
    let swell = Self.puffSwell * puff.swell
    if swell > 1e-4 {
      let mouth = pos + dir * radius
      expansionSources.append(SIMD4<Float>(mouth.x, mouth.y, radius * Self.puffSwellRadius, swell))
    }
  }

  private func collectBassJets(bass: Float) {
    let scale = gridScale
    let hit = bassBand.burst * Self.burstGain + highBand.burst * Self.percussiveSpillGain
    let dyn = dynamicsScales(dynamics(level: bass, envelope: bassBand.envelope))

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
              density: density, puff: bassBand.puff)
    }
  }

  private func collectMidJets(mid: Float) {
    let scale = gridScale
    let hit = midBand.burst * Self.burstGain + highBand.burst * Self.percussiveSpillGain
    let dyn = dynamicsScales(dynamics(level: mid, envelope: midBand.envelope))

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
              density: Self.midGasWeight * brightness, puff: midBand.puff)
    }
  }

  private func collectHighJets(high: Float) {
    let scale = gridScale
    let hit = highBand.burst * Self.burstGain
    let dyn = dynamicsScales(dynamics(level: high, envelope: highBand.envelope))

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
              density: Self.highGasWeight * brightness, puff: highBand.puff)
    }
  }
}

#endif
