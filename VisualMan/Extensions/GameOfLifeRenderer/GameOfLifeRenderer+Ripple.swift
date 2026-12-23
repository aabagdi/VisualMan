//
//  GameOfLifeRenderer+Ripple.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/10/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore
import simd

struct GameOfLifeRippleParams {
  var touches = InlineArray<8, SIMD4<Float>>(repeating: .zero)
  var origins = InlineArray<8, SIMD2<Float>>(repeating: .zero)
  var touchCount: UInt32 = 0
  var rippleDt: Float = 0
  var gridWidth: UInt32 = 0
  var gridHeight: UInt32 = 0
  var settleRate: Float = 0
  var lengthScale: Float = 1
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
  var sweepStart: SIMD2<Float>?
  var contactPosition: SIMD2<Float>?
  var isDown = true
}

struct GameOfLifeCellLayout {
  var isLandscape: Bool
  var size: SIMD2<Float>
  var origin: SIMD2<Float>

  var unitPixels: Float { (size.x + size.y) / 2 }
}

struct GameOfLifeRippleTextures {
  let gapA: MTLTexture
  let gapB: MTLTexture
  let press: MTLTexture
  let warmthA: MTLTexture
  let warmthB: MTLTexture
  let bendCoarse: MTLTexture
  let bendDelta: MTLTexture
  let response: MTLTexture
}

extension GameOfLifeRenderer {
  static let rippleTexelsPerCell = 4
  static let rippleStepSeconds: Float = 1.0 / 240.0
  static let rippleMaxSteps = 8
  static let rippleMaxTouches = 8
  static let rippleSweepLimit: Float = 8
  static let ripplePositionSmoothingSeconds: Float = 0.02
  static let rippleSettleSeconds: CFTimeInterval = 6
  static let rippleFadeSeconds: CFTimeInterval = 2
  static let rippleFadeRate: Float = 4
  static let rippleDentDepth: Float = 0.4
  static let rippleLightestDent: Float = 0.1
  static let rippleContactGrowthGain: Float = 1.5
  static let rippleContactSmoothingSeconds: Float = 0.15
  static let lineLoadSmoothingSeconds: Float = 0.12
  static let ripplePressSeconds: Float = 0.03
  static let rippleReleaseSeconds: Float = 0.05
  static let warmthHoldSeconds: CFTimeInterval = 20
  static let rippleStepsPerBend = 4
  static let rippleReferenceCellCentimetres: Float = 0.31
  static let rippleLengthScaleRange: ClosedRange<Float> = 0.4...1.4
  static let cellMaxStretch: Float = 1.04

  static func gridCells(drawableWidth: Int, drawableHeight: Int) -> (short: Int, long: Int)? {
    let longScreen = max(drawableWidth, drawableHeight)
    let shortScreen = min(drawableWidth, drawableHeight)
    guard longScreen > 0 else { return nil }
    let aspect = Float(shortScreen) / Float(longScreen)
    let short = Int((Float(longAxisCells) * aspect).rounded())
    guard short < minShortAxisCells else { return (short, longAxisCells) }
    let long = aspect > 0 ? min((Float(minShortAxisCells) / aspect).rounded(), Float(maxLongAxisCells))
                          : Float(maxLongAxisCells)
    return (minShortAxisCells, max(Int(long), longAxisCells))
  }

  static func cellLayout(drawableWidth: Int, drawableHeight: Int,
                         simWidth: Int, simHeight: Int) -> GameOfLifeCellLayout? {
    let isLandscape = drawableWidth > drawableHeight
    let map = SIMD2(Float(isLandscape ? simHeight : simWidth), Float(isLandscape ? simWidth : simHeight))
    guard map.x > 0, map.y > 0 else { return nil }
    let drawable = SIMD2(Float(drawableWidth), Float(drawableHeight))
    let fit = drawable / map
    let size = pointwiseMax(pointwiseMax(fit, SIMD2(repeating: fit.max() / cellMaxStretch)), SIMD2(repeating: 1))
    return GameOfLifeCellLayout(isLandscape: isLandscape, size: size, origin: (drawable - size * map) / 2)
  }

  var cellLayout: GameOfLifeCellLayout? {
    Self.cellLayout(drawableWidth: lastDrawableWidth, drawableHeight: lastDrawableHeight,
                    simWidth: simWidth, simHeight: simHeight)
  }

  var displayLengthScale: Float {
    guard let cellLayout else { return 1 }
    return DisplayDensity.lengthScale(unitPixels: cellLayout.unitPixels,
                                      pixelsPerCentimetre: pixelsPerCentimetre,
                                      referenceCentimetres: Self.rippleReferenceCellCentimetres,
                                      range: Self.rippleLengthScaleRange)
  }

  var usesTilt: Bool { viewTables.isLoaded }

  func setTilt(_ tilt: SIMD2<Float>) {
    self.tilt = usesTilt ? tilt : .zero
  }

  func setDisplayDensity(pixelsPerCentimetre: Float) {
    self.pixelsPerCentimetre = pixelsPerCentimetre
  }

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

    let warmthDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r32Float, width: width, height: height, mipmapped: false)
    warmthDesc.usage = [.shaderRead, .shaderWrite]
    warmthDesc.storageMode = .shared

    guard let gapA = device.makeTexture(descriptor: gapDesc),
          let gapB = device.makeTexture(descriptor: gapDesc),
          let press = device.makeTexture(descriptor: pressDesc),
          let warmthA = device.makeTexture(descriptor: warmthDesc),
          let warmthB = device.makeTexture(descriptor: warmthDesc) else {
      return nil
    }

    warmthDesc.width = max(width / rippleTexelsPerCell, 1)
    warmthDesc.height = max(height / rippleTexelsPerCell, 1)
    let responseDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rg16Float, width: warmthDesc.width, height: warmthDesc.height, mipmapped: false)
    responseDesc.usage = [.shaderRead, .shaderWrite]
    responseDesc.storageMode = .shared
    guard let bendCoarse = device.makeTexture(descriptor: warmthDesc),
          let bendDelta = device.makeTexture(descriptor: warmthDesc),
          let response = device.makeTexture(descriptor: responseDesc) else {
      return nil
    }
    let unitResponse = [Float16](repeating: 1, count: responseDesc.width * responseDesc.height * 2)
    response.replace(region: MTLRegionMake2D(0, 0, responseDesc.width, responseDesc.height), mipmapLevel: 0,
                     withBytes: unitResponse, bytesPerRow: responseDesc.width * 4)

    let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                           size: MTLSize(width: width, height: height, depth: 1))
    let zeros = [UInt8](repeating: 0, count: width * height * 16)
    gapA.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 16)
    gapB.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 16)
    press.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 2)
    warmthA.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 4)
    warmthB.replace(region: region, mipmapLevel: 0, withBytes: zeros, bytesPerRow: width * 4)
    return GameOfLifeRippleTextures(gapA: gapA, gapB: gapB, press: press, warmthA: warmthA, warmthB: warmthB,
                                    bendCoarse: bendCoarse, bendDelta: bendDelta, response: response)
  }

  static func createLineLoadTexture(device: MTLDevice, length: Int) -> MTLTexture? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r32Float, width: length, height: 3, mipmapped: false)
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: desc) else { return nil }
    let zeros = [UInt8](repeating: 0, count: length * 3 * 4)
    texture.replace(region: MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                                      size: MTLSize(width: length, height: 3, depth: 1)),
                    mipmapLevel: 0, withBytes: zeros, bytesPerRow: length * 4)
    return texture
  }

  func relaxRippleTouches() {
    let contactBlend = 1 - exp(-frameDt / Self.rippleContactSmoothingSeconds)
    let positionBlend = 1 - exp(-frameDt / Self.ripplePositionSmoothingSeconds)
    for index in rippleTouches.indices {
      rippleTouches[index].contactRadius += (rippleTouches[index].radius - rippleTouches[index].contactRadius)
        * contactBlend
      rippleTouches[index].contactPressure += (rippleTouches[index].pressure - rippleTouches[index].contactPressure)
        * contactBlend
      let touch = rippleTouches[index]
      let finger = SIMD2(Float(touch.position.x), Float(touch.position.y))
      rippleTouches[index].contactPosition = touch.contactPosition.map { $0 + (finger - $0) * positionBlend } ?? finger
      let target: Float = touch.isDown ? Self.rippleLoad(for: touch) : 0
      let tau = target > touch.load ? Self.ripplePressSeconds : Self.rippleReleaseSeconds
      rippleTouches[index].load += (target - touch.load) * (1 - exp(-frameDt / tau))
    }
    rippleTouches.removeAll { !$0.isDown && $0.load < 0.002 }
  }

  func refreshBendKernel(for lengthScale: Float) {
    if let building = buildingBendLengthScale {
      queuedBendLengthScale = abs(lengthScale - building) > 1e-3 ? lengthScale : nil
      return
    }
    guard abs(lengthScale - bendKernel.lengthScale) > 1e-3 else { return }
    buildingBendLengthScale = lengthScale
    bendKernelTask = Task { [weak self] in
      let weights = await PlateBendKernel.backgroundWeights(lengthScale: lengthScale)
      guard let self, !Task.isCancelled else { return }
      bendKernel = (lengthScale, weights)
      bendKernelTask = nil
      buildingBendLengthScale = nil
      if let queued = queuedBendLengthScale {
        queuedBendLengthScale = nil
        refreshBendKernel(for: queued)
      }
    }
  }

  func updateRipple() -> (steps: Int, params: GameOfLifeRippleParams) {
    relaxRippleTouches()

    var params = GameOfLifeRippleParams(
      rippleDt: Self.rippleStepSeconds,
      gridWidth: UInt32(simWidth * Self.rippleTexelsPerCell),
      gridHeight: UInt32(simHeight * Self.rippleTexelsPerCell))

    guard let layout = cellLayout else { return (0, params) }
    let drawable = SIMD2(Float(lastDrawableWidth), Float(lastDrawableHeight))

    for (index, touch) in rippleTouches.enumerated() {
      let finger = touch.contactPosition ?? SIMD2(Float(touch.position.x), Float(touch.position.y))
      let cell = (finger * drawable - layout.origin) / layout.size
      let point = layout.isLandscape ? SIMD2(cell.y, cell.x) : cell
      let start = touch.sweepStart ?? point
      params.touches[index] = SIMD4(point.x, point.y, touch.contactRadius * drawable.x / layout.unitPixels,
                                    touch.load * Self.rippleDentDepth)
      params.origins[index] = simd_distance(start, point) < Self.rippleSweepLimit ? start : point
      rippleTouches[index].sweepStart = point
    }
    params.touchCount = UInt32(rippleTouches.count)
    params.lengthScale = displayLengthScale
    refreshBendKernel(for: displayLengthScale)

    let now = frameClock()
    if !rippleTouches.isEmpty {
      rippleActiveUntil = now + Self.rippleSettleSeconds + Self.rippleFadeSeconds
    }
    if now >= rippleActiveUntil - Self.rippleFadeSeconds {
      params.settleRate = Self.rippleFadeRate
    }
    guard now < rippleActiveUntil else {
      rippleAccumulator = 0
      bendStepCount = 0
      lobeAxis = Self.lobeAxisAtRest
      return (0, params)
    }

    rippleAccumulator += frameDt
    let steps = min(Int(rippleAccumulator / Self.rippleStepSeconds), Self.rippleMaxSteps)
    rippleAccumulator -= Float(steps) * Self.rippleStepSeconds
    if rippleAccumulator > Self.rippleStepSeconds {
      rippleAccumulator = 0
    }
    return (steps, params)
  }

  func updateWarmth(ripple: GameOfLifeRippleParams) -> GameOfLifeRippleParams? {
    let now = frameClock()
    if !rippleTouches.isEmpty {
      warmthActiveUntil = now + Self.warmthHoldSeconds + Self.rippleFadeSeconds
    }
    guard now < warmthActiveUntil else { return nil }
    var params = ripple
    params.rippleDt = frameDt
    params.settleRate = now >= warmthActiveUntil - Self.rippleFadeSeconds ? Self.rippleFadeRate : 0
    return params
  }

  func encodeWarmth(encoder: GPUComputeEncoder, params: GameOfLifeRippleParams) {
    guard let source = warmthA, let target = warmthB else { return }
    encoder.setComputePipelineState(warmthPipeline)
    argumentTable.setTexture(source, index: 0)
    argumentTable.setTexture(target, index: 1)
    argumentTable.setAddress(writeUniform(params), index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: Int(params.gridWidth), height: Int(params.gridHeight),
                                                    depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    swap(&warmthA, &warmthB)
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

    var kernel: GPUBufferAddress?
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

      bendStepCount += 1
      if bendStepCount >= Self.rippleStepsPerBend {
        bendStepCount = 0
        let kernelAddress = kernel ?? writeUniformArray(bendKernel.weights)
        kernel = kernelAddress
        encodeBend(encoder: encoder, press: press, address: address, kernel: kernelAddress, grid: grid)
        encoder.setComputePipelineState(gapStepPipeline)
      }
    }
  }

  func encodeBend(encoder: GPUComputeEncoder, press: MTLTexture, address: GPUBufferAddress,
                  kernel: GPUBufferAddress, grid: MTLSize) {
    guard let source = gapA, let target = gapB, let coarse = bendCoarse, let delta = bendDelta else { return }
    let threadgroup = MTLSize(width: 16, height: 16, depth: 1)
    let coarseGrid = MTLSize(width: coarse.width, height: coarse.height, depth: 1)

    encoder.setComputePipelineState(bendGatherPipeline)
    argumentTable.setTexture(source, index: 0)
    argumentTable.setTexture(press, index: 1)
    argumentTable.setTexture(coarse, index: 2)
    argumentTable.setAddress(address, index: 0)
    encoder.dispatchThreads(threadsPerGrid: coarseGrid, threadsPerThreadgroup: threadgroup)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(bendFilterPipeline)
    argumentTable.setTexture(coarse, index: 0)
    argumentTable.setTexture(delta, index: 1)
    argumentTable.setAddress(address, index: 0)
    argumentTable.setAddress(kernel, index: 1)
    encoder.dispatchThreads(threadsPerGrid: coarseGrid, threadsPerThreadgroup: threadgroup)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(bendApplyPipeline)
    argumentTable.setTexture(source, index: 0)
    argumentTable.setTexture(delta, index: 1)
    argumentTable.setTexture(target, index: 2)
    argumentTable.setAddress(address, index: 0)
    encoder.dispatchThreads(threadsPerGrid: grid, threadsPerThreadgroup: threadgroup)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    swap(&gapA, &gapB)
  }
}

#endif
