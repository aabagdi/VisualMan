//
//  LiquidLightRenderer+Flow.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Metal

extension LiquidLightRenderer {
  struct FlowPipelines {
    let soften: MTLComputePipelineState
    let gatherAcross: MTLComputePipelineState
    let gatherAlong: MTLComputePipelineState
    let force: MTLComputePipelineState
    let source: MTLComputePipelineState
    let smooth: MTLComputePipelineState
    let restrict: MTLComputePipelineState
    let prolong: MTLComputePipelineState
    let velocity: MTLComputePipelineState
    let advect: MTLComputePipelineState
    let tallyTiles: MTLComputePipelineState
    let tallyTotal: MTLComputePipelineState
    let rebalance: MTLComputePipelineState
    let restore: MTLComputePipelineState
    let carryAcross: MTLComputePipelineState
    let carryAlong: MTLComputePipelineState
  }

  struct FlowLevel {
    let pressure: [MTLTexture]
    let source: MTLTexture

    var width: Int { source.width }
    var height: Int { source.height }
  }

  struct FlowTextures {
    let levels: [FlowLevel]
    let concentration: MTLTexture
    let gathered: [MTLTexture]
    let carry: [MTLTexture]
    let forceX: MTLTexture
    let forceY: MTLTexture
    let velocityX: MTLTexture
    let velocityY: MTLTexture

    var all: [MTLTexture] {
      levels.flatMap { $0.pressure + [$0.source] } + gathered + carry
      + [concentration, forceX, forceY, velocityX, velocityY] }
  }

  struct DishTwist {
    var turn = DeviceTurn()
    var lastRate: Float = 0
    var wake: Float = 0
    var swirl: Float = 0
    var spin: Float = 0
    var spinChange: Float = 0
  }

  static let flowLevelCount = 5
  static let flowCoarsestSweeps = 8
  static let warmStart: Float = 0.98

  static let layerWeight = SIMD4<Float>(0.8, 0.65, 1.0, 0.5)
  static let flowSpeed: Float = 0.1
  static let pullSeconds: Float = 0.12
  static let cohesionSpeed: Float = 0.15
  static let cohesionReach: Float = 0.014
  static let flowSoftening: Float = 3.5
  static let carryReach: Float = 0.035
  static let glassReach: Float = 0.05
  static let flowTallyTile = 32
  static let volumeRestoreRate: Float = 0.02
  static let flowTallyStride = 3 * MemoryLayout<SIMD4<Float>>.stride
  static let tiltDeadZone: Float = 0.03
  static let ambientYieldTilt: Float = 0.12
  static let maxPull: Float = 0.7
  static let turnDeadZone: Float = 0.12
  static let turnToWake: Float = 0.6
  static let wakeSeconds: Float = 25
  static let swirlGain: Float = 0.6
  static let swirlSeconds: Float = 1.5
  static let maxSwirl: Float = 2.5
  static let spinScale: Float = 0.18
  static let maxSpin: Float = 1.2
  static let spinSeconds: Float = 0.18
  static let sloshFrequency: Float = 0.5
  static let sloshDamping: Float = 0.55
  static let poolingSeconds: Float = 1.5
  static let unpoolingSeconds: Float = 12
  static let pooledThreshold: Float = 0.25

  var usesTilt: Bool { true }
  var tiltMemorySeconds: Float { 30 }

  func setTilt(_ tilt: SIMD2<Float>) {
    deviceTilt = tilt
  }

  func setTurn(_ turn: DeviceTurn) {
    twist.turn = turn
  }

  func updateTwist() {
    let measured = twist.turn.rate
    let rate = abs(measured) > Self.turnDeadZone ? measured - (measured < 0 ? -1 : 1) * Self.turnDeadZone : 0
    twist.wake = min(1, twist.wake * exp(-frameDt / Self.wakeSeconds) + abs(rate) * frameDt / Self.turnToWake)
    let kicked = twist.swirl + (rate - twist.lastRate) * Self.swirlGain
    twist.swirl = max(-Self.maxSwirl, min(Self.maxSwirl, kicked)) * exp(-frameDt / Self.swirlSeconds)
    twist.lastRate = rate
    let target = max(-Self.maxSpin, min(Self.maxSpin, -rate * Self.spinScale))
    var spin = twist.spin + (target - twist.spin) * (1 - exp(-frameDt / Self.spinSeconds))
    if target == 0, abs(spin) < 1e-4 { spin = 0 }
    twist.spinChange = spin - twist.spin
    twist.spin = spin
    if rate == 0 {
      if twist.wake < 0.01 { twist.wake = 0 }
      if abs(twist.swirl) < 0.005 { twist.swirl = 0 }
    }
  }

  private var pullTarget: SIMD2<Float> {
    let length = (deviceTilt * deviceTilt).sum().squareRoot()
    let tilted = length > Self.tiltDeadZone ? -deviceTilt * ((length - Self.tiltDeadZone) / length) : .zero
    let pull = tilted + twist.turn.down * (twist.wake * Self.maxPull)
    let strength = (pull * pull).sum().squareRoot()
    return strength > Self.maxPull ? pull * (Self.maxPull / strength) : pull
  }

  func updateSlosh() {
    updateTwist()
    let target = pullTarget
    let angular = 2 * Float.pi * Self.sloshFrequency
    sloshVelocity += (target - slosh) * angular * angular * frameDt
    sloshVelocity /= 1 + 2 * Self.sloshDamping * angular * frameDt
    slosh += sloshVelocity * frameDt
    if target == .zero, (slosh * slosh).sum() < 1e-6, (sloshVelocity * sloshVelocity).sum() < 1e-5 {
      slosh = .zero
      sloshVelocity = .zero
    }
    let pooling = min(1, max(sloshAmount / Self.ambientYieldTilt, abs(twist.swirl) / 0.5))
    let seconds = pooling > pooled ? Self.poolingSeconds : Self.unpoolingSeconds
    pooled += (pooling - pooled) * (1 - exp(-frameDt / seconds))
    if slosh == .zero, pooled < 1e-3 { pooled = 0 }
    updatePull()
    updateStirring()
  }

  func updatePull() {
    pull += (pullTarget - pull) * (1 - exp(-frameDt / Self.pullSeconds))
    if pullTarget == .zero, (pull * pull).sum() < 1e-6 { pull = .zero }
  }

  var isPooled: Bool { pooled > Self.pooledThreshold }

  var sloshAmount: Float { (slosh * slosh).sum().squareRoot() }

  func releaseFlowTextures() {
    for texture in flowTextures?.all ?? [] {
      pendingTextureReleases.append((frame: frameNumber + 1, texture: texture))
    }
    flowTextures = nil
    flowWarm = false
  }

  func ensureFlowTextures() -> FlowTextures? {
    if let flowTextures { return flowTextures }
    guard let textures = makeFlowTextures(simWidth: simWidth, simHeight: simHeight) else { return nil }
    for texture in textures.all { residencySet.addAllocation(texture) }
    residencySet.commit()
    flowTextures = textures
    flowWarm = false
    return textures
  }

  static func flowGridSize(simWidth: Int, simHeight: Int) -> (width: Int, height: Int) {
    let multiple = 1 << (flowLevelCount - 1)
    func fitted(_ simLength: Int) -> Int {
      max(1, Int((Float(simLength) / Float(2 * multiple)).rounded())) * multiple
    }
    return (fitted(simWidth), fitted(simHeight))
  }

  func makeFlowTextures(simWidth: Int, simHeight: Int) -> FlowTextures? {
    func texture(_ format: MTLPixelFormat, width: Int, height: Int) -> MTLTexture? {
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height,
                                                                mipmapped: false)
      descriptor.usage = [.shaderRead, .shaderWrite]
      descriptor.storageMode = .private
      return device.makeTexture(descriptor: descriptor)
    }

    let (width, height) = Self.flowGridSize(simWidth: simWidth, simHeight: simHeight)
    var levels = [FlowLevel]()
    for level in 0..<Self.flowLevelCount {
      guard let first = texture(.rgba32Float, width: width >> level, height: height >> level),
            let second = texture(.rgba32Float, width: width >> level, height: height >> level),
            let source = texture(.rgba32Float, width: width >> level, height: height >> level) else { return nil }
      levels.append(FlowLevel(pressure: [first, second], source: source))
    }
    guard let concentration = texture(.rgba16Float, width: width, height: height),
          let gatheredAcross = texture(.rgba16Float, width: width, height: height),
          let gatheredAlong = texture(.rgba16Float, width: width, height: height),
          let carryAcross = texture(.rgba16Float, width: width, height: height),
          let carryAlong = texture(.rgba16Float, width: width, height: height),
          let forceX = texture(.rgba16Float, width: width, height: height),
          let forceY = texture(.rgba16Float, width: width, height: height),
          let velocityX = texture(.rgba16Float, width: width, height: height),
          let velocityY = texture(.rgba16Float, width: width, height: height) else { return nil }
    return FlowTextures(levels: levels, concentration: concentration,
                        gathered: [gatheredAcross, gatheredAlong],
                        carry: [carryAcross, carryAlong], forceX: forceX, forceY: forceY,
                        velocityX: velocityX, velocityY: velocityY)
  }

  private func flowParams(width: Int, height: Int, startScale: Float) -> LiquidFlowParams {
    let longSide = Float(max(simWidth, simHeight))
    let pull = slosh * (Self.flowSpeed * longSide / 60)
    let size = SIMD2<Float>(Float(simWidth), Float(simHeight))
    let cohesionRadius = Self.cohesionReach * longSide
    let cohesion = Self.cohesionSpeed * longSide / 60 * cohesionRadius * 2.5
      * max(min(1, pooled / Self.pooledThreshold), stirred * Self.stirCohesion)
    return LiquidFlowParams(simSize: size,
                            cell: size / SIMD2<Float>(Float(width), Float(height)),
                            pullX: Self.layerWeight * pull.x,
                            pullY: Self.layerWeight * pull.y,
                            dishRadius: Self.floorRadius * longSide,
                            startScale: startScale,
                            frames: frameDt * 60,
                            softening: Self.flowSoftening,
                            cohesion: cohesion,
                            cohesionRadius: cohesionRadius,
                            swirl: twist.swirl / 60,
                            restore: Self.volumeRestoreRate,
                            carryRadius: Self.carryReach * longSide,
                            glassReach: Self.glassReach * longSide)
  }

  private func flowPass(_ encoder: GPUComputeEncoder, _ pipeline: MTLComputePipelineState,
                        textures: [MTLTexture], params: GPUBufferAddress, grid: MTLTexture) {
    encoder.setComputePipelineState(pipeline)
    for (index, texture) in textures.enumerated() {
      argumentTable.setTexture(texture, index: index)
    }
    argumentTable.setAddress(params, index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: grid.width, height: grid.height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func solveFlow(encoder: GPUComputeEncoder, phase: MTLTexture, textures: FlowTextures, waves: WaveTextures) {
    let levels = textures.levels
    let params = levels.map { writeUniform(flowParams(width: $0.width, height: $0.height, startScale: 1)) }
    let warmth = flowWarm ? Self.warmStart : 0
    let restart = levels.enumerated().map { index, level in
      writeUniform(flowParams(width: level.width, height: level.height, startScale: index == 0 ? warmth : 0))
    }
    let coarsest = levels.count - 1
    func smooth(_ index: Int, from input: Int, params: GPUBufferAddress) {
      let level = levels[index]
      flowPass(encoder, flowPipelines.smooth,
               textures: [level.pressure[input], level.source, level.pressure[1 - input]],
               params: params, grid: level.source)
    }

    flowPass(encoder, flowPipelines.soften, textures: [phase, textures.concentration],
             params: params[0], grid: textures.concentration)
    flowPass(encoder, flowPipelines.gatherAcross, textures: [textures.concentration, textures.gathered[0]],
             params: params[0], grid: textures.concentration)
    flowPass(encoder, flowPipelines.gatherAlong, textures: [textures.gathered[0], textures.gathered[1]],
             params: params[0], grid: textures.concentration)
    flowPass(encoder, flowPipelines.force,
             textures: [textures.concentration, textures.gathered[1], textures.forceX, textures.forceY,
                        waves.now],
             params: params[0], grid: textures.forceX)
    flowPass(encoder, flowPipelines.source, textures: [textures.forceX, textures.forceY, levels[0].source],
             params: params[0], grid: levels[0].source)

    for index in 0..<coarsest {
      smooth(index, from: 0, params: restart[index])
      smooth(index, from: 1, params: params[index])
      flowPass(encoder, flowPipelines.restrict,
               textures: [levels[index].pressure[0], levels[index].source, levels[index + 1].source],
               params: params[index], grid: levels[index + 1].source)
    }
    for sweep in 0..<Self.flowCoarsestSweeps {
      smooth(coarsest, from: sweep & 1, params: sweep == 0 ? restart[coarsest] : params[coarsest])
    }
    for index in (0..<coarsest).reversed() {
      let level = levels[index]
      flowPass(encoder, flowPipelines.prolong,
               textures: [levels[index + 1].pressure[0], level.pressure[0], level.pressure[1]],
               params: params[index], grid: level.source)
      smooth(index, from: 1, params: params[index])
      smooth(index, from: 0, params: params[index])
      smooth(index, from: 1, params: params[index])
    }
    flowWarm = true
    writeFlowVelocity(encoder: encoder, textures: textures, waves: waves, params: params[0])
  }

  private func writeFlowVelocity(encoder: GPUComputeEncoder, textures: FlowTextures, waves: WaveTextures,
                                 params: GPUBufferAddress) {
    let faces = [(textures.forceX, textures.velocityX), (textures.forceY, textures.velocityY)]
    for (axis, face) in faces.enumerated() {
      argumentTable.setAddress(writeUniform(UInt32(axis)), index: 1)
      flowPass(encoder, flowPipelines.velocity, textures: [face.0, textures.levels[0].pressure[0], face.1, waves.now],
               params: params, grid: face.1)
    }
  }

  private func tallyVolume(encoder: GPUComputeEncoder, phase: MTLTexture, surface: MTLTexture,
                           slot: Int, params: GPUBufferAddress) {
    let tile = Self.flowTallyTile
    let tilesX = (phase.width + tile - 1) / tile
    let tilesY = (phase.height + tile - 1) / tile
    encoder.setComputePipelineState(flowPipelines.tallyTiles)
    argumentTable.setTexture(phase, index: 0)
    argumentTable.setTexture(surface, index: 1)
    argumentTable.setAddress(params, index: 0)
    argumentTable.setBuffer(reduceTilesBuffer, index: 1)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: tilesX, height: tilesY, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(flowPipelines.tallyTotal)
    argumentTable.setAddress(writeUniform(UInt32(tilesX * tilesY)), index: 0)
    argumentTable.setAddress(GPUBufferAddress(flowTallyBuffer, offset: slot * Self.flowTallyStride), index: 2)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: 1, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func keepingVolume(encoder: GPUComputeEncoder, phase: MTLTexture, scratch: MTLTexture,
                     before: MTLTexture, after: MTLTexture, move: () -> Void) {
    let params = writeUniform(flowParams(width: after.width, height: after.height, startScale: 1))
    tallyVolume(encoder: encoder, phase: phase, surface: before, slot: 0, params: params)
    move()
    tallyVolume(encoder: encoder, phase: scratch, surface: after, slot: 1, params: params)
    argumentTable.setBuffer(flowTallyBuffer, index: 1)
    flowPass(encoder, flowPipelines.rebalance, textures: [scratch, phase], params: params, grid: phase)
  }

  func rememberVolume(encoder: GPUComputeEncoder, phase: MTLTexture, waves: WaveTextures) {
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    let params = writeUniform(flowParams(width: waves.now.width, height: waves.now.height, startScale: 1))
    tallyVolume(encoder: encoder, phase: phase, surface: waves.now, slot: 2, params: params)
  }

  func restoreVolume(encoder: GPUComputeEncoder, phaseIn: MTLTexture, phaseOut: MTLTexture, waves: WaveTextures) {
    let params = writeUniform(flowParams(width: waves.now.width, height: waves.now.height, startScale: 1))
    tallyVolume(encoder: encoder, phase: phaseIn, surface: waves.now, slot: 1, params: params)
    argumentTable.setBuffer(flowTallyBuffer, index: 1)
    flowPass(encoder, flowPipelines.restore, textures: [phaseIn, phaseOut], params: params, grid: phaseOut)
  }

  func flowPhase(encoder: GPUComputeEncoder, phase: MTLTexture, scratch: MTLTexture, waves: WaveTextures) {
    let isStill = slosh == .zero && pooled == 0 && twist.swirl == 0
      && twist.spin == 0 && pull == .zero && stirred == 0
    guard !isStill, frameDt > 0, let textures = ensureFlowTextures() else {
      flowWarm = false
      return
    }
    keepingVolume(encoder: encoder, phase: phase, scratch: scratch, before: waves.before, after: waves.now) {
      solveFlow(encoder: encoder, phase: phase, textures: textures, waves: waves)
      let grid = textures.velocityX
      let params = writeUniform(flowParams(width: grid.width, height: grid.height, startScale: 1))
      flowPass(encoder, flowPipelines.carryAcross, textures: [waves.drift, textures.carry[0]],
               params: params, grid: grid)
      flowPass(encoder, flowPipelines.carryAlong, textures: [textures.carry[0], textures.carry[1], waves.drift],
               params: params, grid: grid)
      flowPass(encoder, flowPipelines.advect,
               textures: [phase, textures.velocityX, textures.velocityY, scratch, textures.carry[1]],
               params: params, grid: scratch)
    }
  }
}

#endif
