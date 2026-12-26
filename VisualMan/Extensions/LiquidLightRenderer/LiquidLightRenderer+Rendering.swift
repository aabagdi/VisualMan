//
//  LiquidLightRenderer+Rendering.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/12/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore

extension LiquidLightRenderer {
  private func handleResumeState(gap: Double) {
    let gapResume = gap > 0.2
    let isResume = (lastFrameTime == 0) || gapResume

    if isResume {
      frameDt = 0
      if gapResume {
        resumeSuppressionRemaining = Self.resumeFadeDuration
        envelope = .zero
        slowEnvelope = .zero
        smoothedBass = 0
        lastPressBass = 0
        smoothedSpeed = 0.25
        if gap > 2.0 {
          resumeFadeIn = 0
        }
      }
    } else {
      frameDt = Float(max(1.0 / 240.0, min(1.0 / 30.0, gap)))
    }
  }

  func prepareForResume() {
    lastFrameTime = 0
    resumeSuppressionRemaining = Self.resumeFadeDuration
    resumeFadeIn = 0
    historyValid = false

    envelope = .zero
    slowEnvelope = .zero
    smoothedBass = 0
    lastPressBass = 0
    smoothedSpeed = 0.25
  }

  func processAudio(bass: Float, mid: Float, high: Float) -> SIMD3<Float> {
    let now = frameClock()
    let gap = lastFrameTime == 0 ? 0 : (now - lastFrameTime)
    handleResumeState(gap: gap)
    lastFrameTime = now
    wallClock += frameDt

    resumeSuppressionRemaining = max(0, resumeSuppressionRemaining - frameDt)
    let inResumeGrace = resumeSuppressionRemaining > 0

    let input = SIMD3<Float>(bass, mid, high)

    let fastAttackA = 1 - exp(-frameDt / 0.012)
    let fastDecayA  = 1 - exp(-frameDt / 0.12)
    var fastRate = SIMD3<Float>(repeating: fastDecayA)
    fastRate.replace(with: SIMD3<Float>(repeating: fastAttackA), where: input .> envelope)
    envelope += (input - envelope) * fastRate

    let slowA = 1 - exp(-frameDt / 0.35)
    slowEnvelope += (input - slowEnvelope) * slowA

    let audioEnergy = slowEnvelope.sum() / 3.0
    let targetSpeed = 0.09 + audioEnergy * 0.22
    let speedA = 1 - exp(-frameDt / (targetSpeed > smoothedSpeed ? 0.3 : 0.5))
    smoothedSpeed += (targetSpeed - smoothedSpeed) * speedA
    time += frameDt * smoothedSpeed

    tiltPhase += frameDt * (0.08 + audioEnergy * 0.12)
    tiltAxis += frameDt * 0.025
    updateSlosh()

    detectAndEmitDrop(bass: bass, inResumeGrace: inResumeGrace)

    let targetCeiling = max(1, min(displayHeadroom, Self.maxHeadroom))
    outputCeiling += (targetCeiling - outputCeiling) * (1 - exp(-frameDt / 0.5))

    if resumeFadeIn < 1 {
      resumeFadeIn = min(1, resumeFadeIn + frameDt / Self.resumeFadeDuration)
    }
    let fadeProgress = resumeFadeIn
    let fade = fadeProgress * fadeProgress * (3 - 2 * fadeProgress)
    return envelope * fade
  }

  func setDisplayHeadroom(_ headroom: Float) {
    displayHeadroom = headroom
  }

  static let maxHeadroom: Float = 2.0

  private var whiteLevel: Float {
    1.055 * pow(outputCeiling, 1 / 2.4) - 0.055
  }

  private var simSize: SIMD2<Float> {
    SIMD2<Float>(Float(simWidth), Float(simHeight))
  }

  private func dispatch(_ encoder: GPUComputeEncoder, width: Int, height: Int) {
    let threadgroupSize = MTLSize(width: 16, height: 16, depth: 1)
    let grid = MTLSize(width: width, height: height, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: grid, threadsPerThreadgroup: threadgroupSize)
  }

  func seedPhase(encoder: GPUComputeEncoder, phaseOut: MTLTexture) {
    encoder.setComputePipelineState(pipelines.seed)
    argumentTable.setTexture(phaseOut, index: 0)
    let params = LiquidSeedParams(simSize: simSize, eps: Self.interfaceEps)
    argumentTable.setAddress(writeUniform(params), index: 0)
    dispatch(encoder, width: phaseOut.width, height: phaseOut.height)
  }

  func resamplePhase(encoder: GPUComputeEncoder,
                     phaseIn: MTLTexture,
                     phaseOut: MTLTexture) {
    encoder.setComputePipelineState(pipelines.resample)
    argumentTable.setTexture(phaseIn, index: 0)
    argumentTable.setTexture(phaseOut, index: 1)
    dispatch(encoder, width: phaseOut.width, height: phaseOut.height)
  }

  func advectPhase(encoder: GPUComputeEncoder,
                   phaseIn: MTLTexture,
                   phaseOut: MTLTexture,
                   audio: SIMD3<Float>) {

    let energy = slowEnvelope.sum() / 3.0
    let axis = SIMD2<Float>(cos(tiltAxis), sin(tiltAxis))
    let lean = SIMD2<Float>(cos(tiltAxis * 0.31 + 1.2), sin(tiltAxis * 0.31 + 1.2))
    let rock = sin(tiltPhase)
    let ambient = 1 - min(1, sloshAmount / Self.ambientYieldTilt)
    let tilt = (axis * rock * (0.063 + energy * 0.14) + lean * 0.014) * ambient

    let pressDelta = audio.x - lastPressBass
    lastPressBass = audio.x
    let press = max(-5, min(5, pressDelta * 14))

    let params = LiquidAdvectParams(
      simSize: simSize,
      tilt: tilt,
      frames: frameDt * 60,
      time: time,
      swirl: 0.028 + audio.y * 0.084,
      press: press,
      eps: Self.interfaceEps,
      dishRadius: Self.floorRadius,
      drops: LiquidLightDrops(slot0: drops[0], slot1: drops[1], slot2: drops[2], slot3: drops[3]),
      dropState: dropStateUniforms()
    )
    argumentTable.setAddress(writeUniform(params), index: 0)
    encoder.setComputePipelineState(pipelines.ambient)
    argumentTable.setTexture(ambientFlow.across, index: 0)
    argumentTable.setTexture(ambientFlow.along, index: 1)
    dispatch(encoder, width: ambientFlow.across.width, height: ambientFlow.across.height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.advect)
    argumentTable.setTexture(phaseIn, index: 0)
    argumentTable.setTexture(phaseOut, index: 1)
    argumentTable.setTexture(ambientFlow.across, index: 2)
    argumentTable.setTexture(ambientFlow.along, index: 3)
    dispatch(encoder, width: phaseOut.width, height: phaseOut.height)
  }

  func reduceMassMultiplier(encoder: GPUComputeEncoder, phase: MTLTexture) {
    let tile = Self.reduceTileSize
    let tilesX = (phase.width + tile - 1) / tile
    let tilesY = (phase.height + tile - 1) / tile
    let tileCount = tilesX * tilesY
    guard tileCount <= Self.maxReduceTiles else {
      assertionFailure("Liquid Light sim too large for the reduction scratch buffer")
      return
    }

    encoder.setComputePipelineState(pipelines.reduceTiles)
    argumentTable.setTexture(phase, index: 0)
    argumentTable.setBuffer(reduceTilesBuffer, index: 1)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: MTLSize(width: tilesX, height: tilesY, depth: 1),
                                 threadsPerThreadgroup: MTLSize(width: tile, height: tile, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.reduceFinal)
    let params = LiquidReduceParams(tileCount: UInt32(tileCount),
                                    invCellCount: 1 / Float(phase.width * phase.height))
    argumentTable.setAddress(writeUniform(params), index: 0)
    argumentTable.setBuffer(lambdaBuffer, index: 2)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: MTLSize(width: 1, height: 1, depth: 1),
                                 threadsPerThreadgroup: MTLSize(width: Self.reduceGroupThreads, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func relaxPhase(encoder: GPUComputeEncoder,
                  phaseIn: MTLTexture,
                  phaseOut: MTLTexture,
                  step: Int) {
    encoder.setComputePipelineState(pipelines.relax)
    argumentTable.setTexture(phaseIn, index: 0)
    argumentTable.setTexture(phaseOut, index: 1)
    let params = LiquidRelaxParams(relaxDt: Self.relaxStep, mobility: Self.mobility,
                                   eps2: Self.interfaceEps * Self.interfaceEps,
                                   acMobility: Self.acMobility,
                                   roundingSeed: UInt32(truncatingIfNeeded: frameNumber) &* 0x9E37_79B9 &+ UInt32(step))
    argumentTable.setAddress(writeUniform(params), index: 0)
    argumentTable.setBuffer(lambdaBuffer, index: 1)
    dispatch(encoder, width: phaseOut.width, height: phaseOut.height)
  }

  func renderLiquidLight(encoder: GPUComputeEncoder,
                         output: MTLTexture,
                         trail: MTLTexture,
                         phase: MTLTexture,
                         bubbleMap: MTLTexture,
                         waves: WaveTextures,
                         audio: SIMD3<Float>) {
    encoder.setComputePipelineState(pipelines.render)
    argumentTable.setTexture(output, index: 0)
    argumentTable.setTexture(phase, index: 1)
    argumentTable.setTexture(waves.now, index: 2)
    argumentTable.setTexture(noiseLattice, index: 3)
    argumentTable.setTexture(trail, index: 4)
    argumentTable.setTexture(bubbleMap, index: 5)
    argumentTable.setBuffer(bubbles.population[0], index: 1)
    let retention = historyValid ? pow(max(0, 0.45 - audio.x * 0.15), frameDt * 60) : 0

    let params = LiquidLightParams(
      time: time, bass: audio.x, mid: audio.y, high: audio.z,
      simSize: simSize, eps: Self.interfaceEps,
      apertureRadius: Self.apertureRadius,
      whiteLevel: whiteLevel,
      retention: retention,
      slosh: slosh,
      plate: currentPlate()
    )
    argumentTable.setAddress(writeUniform(params), index: 0)
    dispatch(encoder, width: output.width, height: output.height)
  }

  static let halogen = SIMD4<Float>(1.0, 0.89, 0.58, 0)

  static let plates: [LiquidLightPlate] = [
    LiquidLightPlate(dyeA: SIMD4(0.93, 0.07, 0.09, 0), dyeB: SIMD4(1.0, 0.84, 0.12, 0),
                     dyeC: SIMD4(0.12, 0.34, 0.95, 0), dyeD: SIMD4(0.92, 0.10, 0.55, 0),
                     water: SIMD4(0.40, 0.72, 1.0, 0.9), lamp: halogen),
    LiquidLightPlate(dyeA: SIMD4(0.92, 0.09, 0.55, 0), dyeB: SIMD4(1.0, 0.50, 0.08, 0),
                     dyeC: SIMD4(0.52, 0.14, 0.93, 0), dyeD: SIMD4(0.10, 0.78, 0.93, 0),
                     water: SIMD4(0.12, 0.18, 0.80, 0.9), lamp: halogen),
    LiquidLightPlate(dyeA: SIMD4(1.0, 0.80, 0.10, 0), dyeB: SIMD4(0.14, 0.78, 0.18, 0),
                     dyeC: SIMD4(0.93, 0.08, 0.08, 0), dyeD: SIMD4(1.0, 0.46, 0.08, 0),
                     water: SIMD4(0.90, 0.14, 0.08, 0.92), lamp: halogen),
    LiquidLightPlate(dyeA: SIMD4(0.10, 0.78, 0.93, 0), dyeB: SIMD4(0.95, 0.10, 0.50, 0),
                     dyeC: SIMD4(1.0, 0.90, 0.12, 0), dyeD: SIMD4(0.20, 0.85, 0.25, 0),
                     water: SIMD4(0.50, 0.28, 0.92, 0.9), lamp: halogen),
    LiquidLightPlate(dyeA: SIMD4(0.93, 0.07, 0.10, 0), dyeB: SIMD4(0.55, 0.14, 0.90, 0),
                     dyeC: SIMD4(1.0, 0.46, 0.08, 0), dyeD: SIMD4(0.10, 0.70, 0.64, 0),
                     water: SIMD4(0.68, 0.48, 1.0, 0.9), lamp: halogen),
    LiquidLightPlate(dyeA: SIMD4(1.0, 0.50, 0.08, 0), dyeB: SIMD4(0.96, 0.14, 0.45, 0),
                     dyeC: SIMD4(0.10, 0.70, 0.64, 0), dyeD: SIMD4(1.0, 0.86, 0.15, 0),
                     water: SIMD4(0.32, 0.08, 0.62, 0.9), lamp: halogen),
  ]

  static let plateDuration: Float = 90
  static let plateCrossfade: Float = 14
  static let hueDriftRate: Float = 0.035

  func currentPlate() -> LiquidLightPlate {
    let plates = Self.plates
    let cycle = wallClock / Self.plateDuration
    let index = Int(cycle.rounded(.down)) % plates.count
    let next = (index + 1) % plates.count
    let frac = cycle - cycle.rounded(.down)
    let fadeStart = 1 - Self.plateCrossfade / Self.plateDuration
    let crossfadeProgress = max(0, min(1, (frac - fadeStart) / (1 - fadeStart)))
    let blend = crossfadeProgress * crossfadeProgress * (3 - 2 * crossfadeProgress)

    let fromPlate = plates[index], toPlate = plates[next]
    let hue = wallClock * Self.hueDriftRate
    func mix(_ from: SIMD4<Float>, _ target: SIMD4<Float>) -> SIMD4<Float> {
      Self.rotateHue(from + (target - from) * blend, by: hue)
    }
    return LiquidLightPlate(dyeA: mix(fromPlate.dyeA, toPlate.dyeA), dyeB: mix(fromPlate.dyeB, toPlate.dyeB),
                            dyeC: mix(fromPlate.dyeC, toPlate.dyeC), dyeD: mix(fromPlate.dyeD, toPlate.dyeD),
                            water: mix(fromPlate.water, toPlate.water),
                            lamp: fromPlate.lamp + (toPlate.lamp - fromPlate.lamp) * blend)
  }

  static func rotateHue(_ colour: SIMD4<Float>, by angle: Float) -> SIMD4<Float> {
    let luma = 0.299 * colour.x + 0.587 * colour.y + 0.114 * colour.z
    let inPhase = 0.596 * colour.x - 0.274 * colour.y - 0.322 * colour.z
    let quadrature = 0.211 * colour.x - 0.523 * colour.y + 0.312 * colour.z
    let cosine = cos(angle), sine = sin(angle)
    let rotatedInPhase = inPhase * cosine - quadrature * sine
    let rotatedQuadrature = inPhase * sine + quadrature * cosine
    let red = luma + 0.956 * rotatedInPhase + 0.621 * rotatedQuadrature
    let green = luma - 0.272 * rotatedInPhase - 0.647 * rotatedQuadrature
    let blue = luma - 1.106 * rotatedInPhase + 1.703 * rotatedQuadrature
    return SIMD4<Float>(max(0.02, min(1, red)), max(0.02, min(1, green)), max(0.02, min(1, blue)), colour.w)
  }

  func renderBlur(encoder: GPUComputeEncoder,
                  input: MTLTexture,
                  output: MTLTexture,
                  audio: SIMD3<Float>) {
    encoder.setComputePipelineState(pipelines.blur)

    argumentTable.setTexture(input, index: 0)
    argumentTable.setTexture(output, index: 1)

    let blurParams = BlurParams(
      innerRadius: 0.55 + audio.y * 0.05,
      outerRadius: 1.2,
      maxBlurRadius: 6.0 + audio.y * 2.0,
      bass: audio.x,
      mid: audio.y,
      bloomRadius: 18.0,
      bloomStrength: 0.28 + audio.x * 0.1,
      whiteLevel: whiteLevel,
      apertureRadius: Self.apertureRadius
    )
    argumentTable.setAddress(writeUniform(blurParams), index: 0)
    dispatch(encoder, width: output.width, height: output.height)
  }
}

#endif
