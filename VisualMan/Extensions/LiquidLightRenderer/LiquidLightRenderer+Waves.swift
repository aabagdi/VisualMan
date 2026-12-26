//
//  LiquidLightRenderer+Waves.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Metal

extension LiquidLightRenderer {
  struct WavePipelines {
    let momentum: MTLComputePipelineState
    let step: MTLComputePipelineState
    let surface: MTLComputePipelineState
  }

  struct WaveTextures {
    let simWidth: Int
    let simHeight: Int
    var state: [MTLTexture]
    var surface: [MTLTexture]
    let drift: MTLTexture
    var isStarted = false

    var now: MTLTexture { surface[0] }
    var before: MTLTexture { surface[1] }
    var all: [MTLTexture] { state + surface + [drift] }
  }

  struct WaveImpact {
    var position: SIMD2<Float>
    var size: Float
  }

  struct WaveTiming {
    var steps: Int
    var seconds: Float
    var depthCap: Float
    var speedCap: Float
  }

  static let waveSpeed: Float = 0.26 * dishZoom
  static let waveDamping: Float = 0.7
  static let waveSmoothing: Float = 9e-5
  static let waveLean: Float = 4.5
  static let waveImpactDepth: Float = 0.3
  static let waveImpactRadius: Float = 0.012
  static let waveStepLimit: Float = 0.45
  static let waveSpeedLimit: Float = 0.22
  static let calmDepthCap: Float = 1.5
  static let tiltedDepthCap: Float = 4.5
  static let maxWaveSteps = 20
  static let wakeWidth: Float = 1.1
  static let wakeGrip: Float = 14

  func releaseWaveTextures(keeping kept: MTLTexture? = nil) {
    for texture in (waveTextures?.all ?? []) + (waveCarryOver.map { [$0] } ?? []) where texture !== kept {
      pendingTextureReleases.append((frame: frameNumber + 1, texture: texture))
    }
    waveTextures = nil
    waveCarryOver = kept
  }

  func ensureWaveTextures() -> WaveTextures? {
    if let waveTextures, waveTextures.simWidth == simWidth, waveTextures.simHeight == simHeight { return waveTextures }
    let previous = waveTextures
    let size = Self.flowGridSize(simWidth: simWidth, simHeight: simHeight)
    func texture(_ format: MTLPixelFormat) -> MTLTexture? {
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size.width,
                                                                height: size.height, mipmapped: false)
      descriptor.usage = [.shaderRead, .shaderWrite]
      descriptor.storageMode = .private
      return device.makeTexture(descriptor: descriptor)
    }
    guard let firstState = texture(.rgba32Float), let secondState = texture(.rgba32Float),
          let firstSurface = texture(.rgba16Float), let secondSurface = texture(.rgba16Float),
          let drift = texture(.rgba16Float) else { return nil }
    let keepsLiquid = previous.map {
      $0.isStarted && abs(Float($0.simWidth) / Float($0.simHeight) - Float(simWidth) / Float(simHeight)) < 0.02
    } ?? false
    releaseWaveTextures(keeping: keepsLiquid ? previous?.state[0] : nil)
    let textures = WaveTextures(simWidth: simWidth, simHeight: simHeight, state: [firstState, secondState],
                                surface: [firstSurface, secondSurface], drift: drift)
    for texture in textures.all { residencySet.addAllocation(texture) }
    residencySet.commit()
    waveTextures = textures
    return textures
  }

  func waveTiming(cell: Float) -> WaveTiming {
    let isCalm = pull == .zero && pooled == 0 && twist.spin == 0 && stirred == 0
    let depthCap = isCalm ? Self.calmDepthCap : Self.tiltedDepthCap
    let travel = Self.waveSpeed * depthCap.squareRoot() * frameDt
    let steps = max(1, min(Self.maxWaveSteps, Int((travel / (Self.waveStepLimit * cell)).rounded(.up))))
    let seconds = min(frameDt / Float(steps), Self.waveStepLimit * cell / (Self.waveSpeed * depthCap.squareRoot()))
    return WaveTiming(steps: steps, seconds: seconds, depthCap: depthCap,
                      speedCap: Self.waveSpeedLimit * cell / max(seconds, 1e-5))
  }

  var dishExtent: SIMD2<Float> {
    SIMD2<Float>(Float(simWidth), Float(simHeight)) / Float(max(simWidth, simHeight, 1))
  }

  private var wavePush: SIMD2<Float> {
    let strength = (pull * pull).sum().squareRoot()
    guard strength > 0 else { return .zero }
    let direction = pull / strength
    let halfExtent = dishExtent * 0.5
    let reach = min(Self.apertureRadius, abs(direction.x) * halfExtent.x + abs(direction.y) * halfExtent.y)
    let slope = strength / max(1 - strength * strength, 0.1).squareRoot()
    return direction * (slope * Self.waveLean / reach)
  }

  private func waveParams(cell: SIMD2<Float>, timing: WaveTiming, startsFlat: Bool,
                          impacts: LiquidLightDrops) -> LiquidWaveParams {
    LiquidWaveParams(extent: dishExtent, cell: cell, push: wavePush,
                     dishRadius: Self.apertureRadius,
                     stepDt: timing.seconds, frameDt: frameDt,
                     speedSquared: Self.waveSpeed * Self.waveSpeed,
                     damping: Self.waveDamping, smoothing: Self.waveSmoothing,
                     depthCap: timing.depthCap, speedCap: timing.speedCap,
                     startsFlat: startsFlat ? 1 : 0,
                     spin: SIMD4<Float>(twist.spin, twist.spinChange,
                                        Self.tineRadius * Self.wakeWidth, Self.wakeGrip),
                     impacts: impacts, wakes: stirWakes)
  }

  private func takeImpacts() -> LiquidLightDrops {
    func impact(_ index: Int) -> SIMD4<Float> {
      guard index < pendingImpacts.count else { return .zero }
      let landing = pendingImpacts[index]
      let centre = landing.position + dishExtent * 0.5
      return SIMD4<Float>(centre.x, centre.y, Self.waveImpactRadius + 0.08 * landing.size,
                          Self.waveImpactDepth * landing.size / 0.045)
    }
    let impacts = LiquidLightDrops(slot0: impact(0), slot1: impact(1), slot2: impact(2), slot3: impact(3))
    pendingImpacts.removeAll()
    return impacts
  }

  private func wavePass(_ encoder: GPUComputeEncoder, _ pipeline: MTLComputePipelineState,
                        textures: [MTLTexture], params: GPUBufferAddress) {
    encoder.setComputePipelineState(pipeline)
    for (index, texture) in textures.enumerated() {
      argumentTable.setTexture(texture, index: index)
    }
    argumentTable.setAddress(params, index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: textures[1].width, height: textures[1].height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  private func surfaceTextures(_ textures: WaveTextures) -> [MTLTexture] {
    [textures.state[0], textures.now, textures.drift, convection.spread]
  }

  func stepWaves(encoder: GPUComputeEncoder, textures resting: WaveTextures) -> WaveTextures {
    var textures = resting
    let cell = dishExtent / SIMD2<Float>(Float(textures.now.width), Float(textures.now.height))
    let timing = waveTiming(cell: min(cell.x, cell.y))
    let isNew = !textures.isStarted
    let isFlat = isNew && waveCarryOver == nil
    let calm = LiquidLightDrops()
    let opening = writeUniform(waveParams(cell: cell, timing: timing, startsFlat: isFlat, impacts: calm))
    let first = writeUniform(waveParams(cell: cell, timing: timing, startsFlat: false, impacts: takeImpacts()))
    let rest = writeUniform(waveParams(cell: cell, timing: timing, startsFlat: false, impacts: calm))

    wavePass(encoder, pipelines.waves.momentum,
             textures: [waveCarryOver ?? textures.state[0], textures.state[1]], params: opening)
    textures.state.swapAt(0, 1)
    if let carried = waveCarryOver {
      pendingTextureReleases.append((frame: frameNumber, texture: carried))
      waveCarryOver = nil
    }
    if isNew {
      wavePass(encoder, pipelines.waves.surface, textures: surfaceTextures(textures),
               params: rest)
      textures.isStarted = true
    }
    for step in 0..<timing.steps {
      wavePass(encoder, pipelines.waves.step, textures: textures.state, params: step == 0 ? first : rest)
      textures.state.swapAt(0, 1)
    }
    textures.surface.swapAt(0, 1)
    wavePass(encoder, pipelines.waves.surface, textures: surfaceTextures(textures),
             params: rest)
    waveTextures = textures
    return textures
  }
}

#endif
