//
//  LiquidLightRenderer+Bubbles.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#if !targetEnvironment(simulator)
import Metal

struct LiquidBubble {
  var position: SIMD2<Float>
  var angle: Float
  var radius: Float
  var halfLength: Float
  var bend: Float
  var wobble: Float
  var age: Float
  var life: Float
  var tint: Float
  var core: Float
  var host: Float = 0
}

struct LiquidBubbleParams {
  var extent: SIMD2<Float>
  var uphill: SIMD2<Float>
  var stepDt: Float
  var dishRadius: Float
  var seed: Float
  var count: UInt32
  var seeded: UInt32
  var firstBirth: UInt32
  var birthCount: UInt32
  var startsFresh: UInt32
  var births: LiquidLightDrops
  var laterBirths: LiquidLightDrops
}

extension LiquidLightRenderer {
  struct BubblePipelines {
    let step: MTLComputePipelineState
    let tiles: MTLComputePipelineState
    let map: MTLComputePipelineState
  }

  struct Bubbles {
    var population: [MTLBuffer]
    let tiles: MTLBuffer
    var startsFresh = true
    var nextSlot = LiquidLightRenderer.seededBubbles
    var pending: [SIMD4<Float>] = []
    var fizz: Float = 0
    var nozzle: SIMD2<Float> = .zero
    var nextNozzleTime: Float = 0

    var all: [MTLBuffer] { population + [tiles] }
  }

  static let bubbleCount = 220
  static let seededBubbles = 95
  static let maxBubbleBirths = 8
  static let bubbleTile = 16
  static let maxBubbleTiles = 4096
  static let bubbleTileStride = 32 * MemoryLayout<UInt32>.stride
  static let bubbleSettlingSteps = 40
  static let bubbleStep: Float = 1.0 / 300.0
  static let quietFizz: Float = 0.2
  static let maxFizz: Float = 0.6

  static func makeBubbles(device: MTLDevice) -> Bubbles? {
    let length = bubbleCount * MemoryLayout<LiquidBubble>.stride
    guard let first = device.makeBuffer(length: length, options: .storageModePrivate),
          let second = device.makeBuffer(length: length, options: .storageModePrivate),
          let tiles = device.makeBuffer(length: maxBubbleTiles * bubbleTileStride,
                                        options: .storageModePrivate) else { return nil }
    first.label = "LiquidLight.bubblesA"
    second.label = "LiquidLight.bubblesB"
    tiles.label = "LiquidLight.bubbleTiles"
    return Bubbles(population: [first, second], tiles: tiles)
  }

  private func bubbleRoll(_ salt: Float) -> Float {
    let hashed = sin(Float(frameNumber) * 0.7548777 * salt * 12.9898 + Float(bubbles.pending.count) * 4.1) * 43758.5453
    return hashed - hashed.rounded(.down)
  }

  func bubbleUp(at centre: SIMD2<Float>, count: Int, scatter: Float) {
    for index in 0..<count where bubbles.pending.count < 2 * Self.maxBubbleBirths {
      let salt = Float(index) + 1.3
      let angle = bubbleRoll(salt) * 2 * Float.pi
      let position = centre + SIMD2(cos(angle), sin(angle)) * (scatter * bubbleRoll(salt + 7.7).squareRoot())
      bubbles.pending.append(SIMD4(position.x, position.y, 0, 70 + 60 * bubbleRoll(salt + 5.1)))
    }
  }

  func fizzBubbles(audio: SIMD3<Float>) {
    if wallClock >= bubbles.nextNozzleTime {
      let wet = landingProbes.indices.filter { landingProbes[$0].depth >= Self.landingDepth }
      bubbles.nextNozzleTime = wallClock + 0.8 + 2 * bubbleRoll(2.3)
      guard !wet.isEmpty else { return }
      let spot = wet[Int(bubbleRoll(9.1) * Float(wet.count)) % wet.count]
      bubbles.nozzle = Self.landingSpot(spot, reach: landingReach)
    }
    bubbles.fizz += min(Self.maxFizz, Self.quietFizz + 0.5 * audio.z + 0.25 * audio.y) * frameDt
    guard bubbles.fizz >= 1 else { return }
    bubbles.fizz -= bubbles.fizz.rounded(.down)
    bubbleUp(at: bubbles.nozzle, count: 1, scatter: 0.06)
  }

  func stepBubbles(encoder: GPUComputeEncoder, phase: MTLTexture, map: MTLTexture, waves: WaveTextures,
                   audio: SIMD3<Float>) {
    fizzBubbles(audio: audio)
    let births = Array(bubbles.pending.prefix(Self.maxBubbleBirths))
    bubbles.pending.removeFirst(births.count)
    let carry = flowTextures?.carry[1] ?? waves.drift
    let fields = [carry, waves.now, phase, ambientFlow.across, ambientFlow.along, convection.spread]
    if bubbles.startsFresh {
      bubblePass(encoder, fields: fields, params: bubbleParams(stepDt: 0, startsFresh: true))
      let settling = writeUniform(bubbleParams(stepDt: Self.bubbleStep))
      for _ in 0..<Self.bubbleSettlingSteps { bubblePass(encoder, fields: fields, params: settling) }
      bubbles.startsFresh = false
    }
    let steps = max(1, Int((frameDt / Self.bubbleStep).rounded(.up)))
    for step in 0..<steps {
      bubblePass(encoder, fields: fields,
                 params: bubbleParams(stepDt: frameDt / Float(steps), births: step == 0 ? births : []))
    }
    bubbles.nextSlot = (bubbles.nextSlot + births.count) % Self.bubbleCount
    mapBubbles(encoder: encoder, map: map)
  }

  private func bubbleParams(stepDt: Float, births: [SIMD4<Float>] = [],
                            startsFresh: Bool = false) -> LiquidBubbleParams {
    func birth(_ index: Int) -> SIMD4<Float> { index < births.count ? births[index] : .zero }
    return LiquidBubbleParams(extent: dishExtent, uphill: -pull, stepDt: stepDt, dishRadius: Self.floorRadius,
                              seed: (wallClock * 7.31).truncatingRemainder(dividingBy: 97),
                              count: UInt32(Self.bubbleCount), seeded: UInt32(Self.seededBubbles),
                              firstBirth: UInt32(bubbles.nextSlot), birthCount: UInt32(births.count),
                              startsFresh: startsFresh ? 1 : 0,
                              births: LiquidLightDrops(slot0: birth(0), slot1: birth(1), slot2: birth(2),
                                                       slot3: birth(3)),
                              laterBirths: LiquidLightDrops(slot0: birth(4), slot1: birth(5), slot2: birth(6),
                                                            slot3: birth(7)))
  }

  private func bubblePass(_ encoder: GPUComputeEncoder, fields: [MTLTexture], params: LiquidBubbleParams) {
    bubblePass(encoder, fields: fields, params: writeUniform(params))
  }

  private func bubblePass(_ encoder: GPUComputeEncoder, fields: [MTLTexture], params: GPUBufferAddress) {
    encoder.setComputePipelineState(pipelines.bubbles.step)
    for (index, field) in fields.enumerated() { argumentTable.setTexture(field, index: index) }
    argumentTable.setAddress(params, index: 0)
    argumentTable.setBuffer(bubbles.population[0], index: 1)
    argumentTable.setBuffer(bubbles.population[1], index: 2)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: Self.bubbleCount, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    bubbles.population.swapAt(0, 1)
  }

  private func mapBubbles(encoder: GPUComputeEncoder, map: MTLTexture) {
    let tile = Self.bubbleTile
    let tiles = MTLSize(width: (map.width + tile - 1) / tile, height: (map.height + tile - 1) / tile, depth: 1)
    guard tiles.width * tiles.height <= Self.maxBubbleTiles else {
      assertionFailure("Liquid Light sim too large for the bubble tiles")
      return
    }
    argumentTable.setAddress(writeUniform(bubbleParams(stepDt: 0)), index: 0)
    argumentTable.setBuffer(bubbles.population[0], index: 1)
    argumentTable.setBuffer(bubbles.tiles, index: 2)
    argumentTable.setTexture(map, index: 0)
    encoder.setComputePipelineState(pipelines.bubbles.tiles)
    encoder.dispatchThreads(threadsPerGrid: tiles, threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    encoder.setComputePipelineState(pipelines.bubbles.map)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: map.width, height: map.height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }
}

#endif
