//
//  GameOfLifeRenderer+Ripple.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/10/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore

struct GameOfLifeRippleParams {
  var touches = InlineArray<8, SIMD4<Float>>(repeating: .zero)
  var touchCount: UInt32 = 0
  var dt: Float = 0
  var gridWidth: UInt32 = 0
  var gridHeight: UInt32 = 0
}

struct GameOfLifeRippleTouch {
  var id: ObjectIdentifier
  var position: CGPoint
  var radius: Float
  var pressure: Float
  var lightestRadius: Float
  var contactRadius: Float
  var contactPressure: Float
  var load: Float = 0
  var isDown = true
}

struct GameOfLifeRippleTextures {
  let a: MTLTexture
  let b: MTLTexture
  let press: MTLTexture
}

extension GameOfLifeRenderer {
  static let rippleTexelsPerCell = 4
  static let rippleStepSeconds: Float = 1.0 / 240.0
  static let rippleMaxSteps = 8
  static let rippleMaxTouches = 8
  static let rippleSettleSeconds: CFTimeInterval = 6
  static let rippleDentDepth: Float = 0.4
  static let rippleLightestDent: Float = 0.1
  static let rippleContactGrowthGain: Float = 1.5
  static let rippleContactSmoothingSeconds: Float = 0.15
  static let ripplePressSeconds: Float = 0.03
  static let rippleReleaseSeconds: Float = 0.05

  func setTouches(_ touches: [VisualizerTouch]) {
    for index in rippleTouches.indices where rippleTouches[index].isDown {
      let id = rippleTouches[index].id
      if let touch = touches.first(where: { $0.id == id }) {
        rippleTouches[index].position = touch.position
        rippleTouches[index].radius = Float(touch.radius)
        rippleTouches[index].pressure = Float(touch.pressure)
        rippleTouches[index].lightestRadius = min(rippleTouches[index].lightestRadius, Float(touch.radius))
      } else {
        rippleTouches[index].isDown = false
      }
    }
    for touch in touches where !rippleTouches.contains(where: { $0.isDown && $0.id == touch.id }) {
      guard rippleTouches.count < Self.rippleMaxTouches else { break }
      rippleTouches.append(GameOfLifeRippleTouch(id: touch.id, position: touch.position,
                                                 radius: Float(touch.radius), pressure: Float(touch.pressure),
                                                 lightestRadius: Float(touch.radius),
                                                 contactRadius: Float(touch.radius),
                                                 contactPressure: Float(touch.pressure)))
    }
  }

  static func rippleLoad(for touch: GameOfLifeRippleTouch) -> Float {
    let growth = touch.lightestRadius > 0 ? max(touch.contactRadius / touch.lightestRadius - 1, 0) : 0
    let pressure = min(touch.contactPressure + growth * rippleContactGrowthGain, 1)
    return rippleLightestDent + (1 - rippleLightestDent) * pow(pressure, 1.3)
  }

  static func createRippleTextures(device: MTLDevice, width: Int, height: Int) -> GameOfLifeRippleTextures? {
    let gapDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba32Float, width: width, height: height, mipmapped: false)
    gapDesc.usage = [.shaderRead, .shaderWrite]
    gapDesc.storageMode = .shared

    let pressDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r16Float, width: width, height: height, mipmapped: false)
    pressDesc.usage = [.shaderRead, .shaderWrite]
    pressDesc.storageMode = .shared

    guard let a = device.makeTexture(descriptor: gapDesc),
          let b = device.makeTexture(descriptor: gapDesc),
          let press = device.makeTexture(descriptor: pressDesc) else {
      return nil
    }

    let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                           size: MTLSize(width: width, height: height, depth: 1))
    let zeros = [UInt8](repeating: 0, count: width * height * 16)
    a.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 16)
    b.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 16)
    press.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 2)
    return GameOfLifeRippleTextures(a: a, b: b, press: press)
  }

  func updateRipple() -> (steps: Int, params: GameOfLifeRippleParams) {
    let contactBlend = 1 - exp(-dt / Self.rippleContactSmoothingSeconds)
    for index in rippleTouches.indices {
      rippleTouches[index].contactRadius += (rippleTouches[index].radius - rippleTouches[index].contactRadius)
        * contactBlend
      rippleTouches[index].contactPressure += (rippleTouches[index].pressure - rippleTouches[index].contactPressure)
        * contactBlend
      let touch = rippleTouches[index]
      let target: Float = touch.isDown ? Self.rippleLoad(for: touch) : 0
      let tau = target > touch.load ? Self.ripplePressSeconds : Self.rippleReleaseSeconds
      rippleTouches[index].load += (target - touch.load) * (1 - exp(-dt / tau))
    }
    rippleTouches.removeAll { !$0.isDown && $0.load < 0.002 }

    var params = GameOfLifeRippleParams(
      dt: Self.rippleStepSeconds,
      gridWidth: UInt32(simWidth * Self.rippleTexelsPerCell),
      gridHeight: UInt32(simHeight * Self.rippleTexelsPerCell))

    let landscape = lastDrawableWidth > lastDrawableHeight
    let mapWidth = landscape ? simHeight : simWidth
    let mapHeight = landscape ? simWidth : simHeight
    guard mapWidth > 0, mapHeight > 0 else { return (0, params) }
    let cellPixels = Float(max(1, min(lastDrawableWidth / mapWidth, lastDrawableHeight / mapHeight)))
    let width = Float(lastDrawableWidth)
    let height = Float(lastDrawableHeight)
    let originX = (width - cellPixels * Float(mapWidth)) / 2
    let originY = (height - cellPixels * Float(mapHeight)) / 2

    for (index, touch) in rippleTouches.enumerated() {
      let cellX = (Float(touch.position.x) * width - originX) / cellPixels
      let cellY = (Float(touch.position.y) * height - originY) / cellPixels
      params.touches[index] = SIMD4(landscape ? cellY : cellX,
                                    landscape ? cellX : cellY,
                                    touch.contactRadius * width / cellPixels,
                                    touch.load * Self.rippleDentDepth)
    }
    params.touchCount = UInt32(rippleTouches.count)

    let now = CACurrentMediaTime()
    if !rippleTouches.isEmpty {
      rippleActiveUntil = now + Self.rippleSettleSeconds
    }
    guard now < rippleActiveUntil else {
      rippleAccumulator = 0
      return (0, params)
    }

    rippleAccumulator += dt
    let steps = min(Int(rippleAccumulator / Self.rippleStepSeconds), Self.rippleMaxSteps)
    rippleAccumulator -= Float(steps) * Self.rippleStepSeconds
    if rippleAccumulator > Self.rippleStepSeconds {
      rippleAccumulator = 0
    }
    return (steps, params)
  }

  func encodeRipple(encoder: GPUComputeEncoder, steps: Int, params: GameOfLifeRippleParams) {
    guard steps > 0, let press = pressTexture else { return }
    let address = writeUniform(params)
    let threadgroup = MTLSize(width: 16, height: 16, depth: 1)
    let grid = MTLSize(width: Int(params.gridWidth), height: Int(params.gridHeight), depth: 1)

    encoder.setComputePipelineState(pressPipeline)
    argumentTable.setTexture(press, index: 0)
    argumentTable.setAddress(address, index: 0)
    encoder.dispatchThreads(threadsPerGrid: grid, threadsPerThreadgroup: threadgroup)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(gapStepPipeline)
    for _ in 0..<steps {
      guard let source = gapA, let target = gapB else { return }
      argumentTable.setTexture(source, index: 0)
      argumentTable.setTexture(press, index: 1)
      argumentTable.setTexture(target, index: 2)
      argumentTable.setAddress(address, index: 0)
      encoder.dispatchThreads(threadsPerGrid: grid, threadsPerThreadgroup: threadgroup)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
      swap(&gapA, &gapB)
    }
  }
}

#endif
