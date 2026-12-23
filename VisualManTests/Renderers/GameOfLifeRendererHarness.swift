//
//  GameOfLifeRendererHarness.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

@MainActor
struct GameOfLifeRendererHarness {
  static let cellsWide = 22
  static let cellsHigh = 48
  static let cellPixels = 10
  static let stepsPerFrame = 8
  static let pressCell = SIMD2<Float>(11, 14)

  private static var compiled: (device: MTLDevice, pipelines: GameOfLifeRenderer.Pipelines)?

  let renderer: GameOfLifeRenderer
  let clock = TestFrameClock()

  var gridWidth: Int { Self.cellsWide * GameOfLifeRenderer.rippleTexelsPerCell }
  var gridHeight: Int { Self.cellsHigh * GameOfLifeRenderer.rippleTexelsPerCell }

  init() async throws {
    if Self.compiled == nil, let device = MTLCreateSystemDefaultDevice(),
       let pipelines = await GameOfLifeRenderer.compilePipelines(device: device) {
      Self.compiled = (device, pipelines)
    }
    let compiled = try #require(Self.compiled)
    renderer = try #require(await GameOfLifeRenderer.create(device: compiled.device,
                            pipelines: compiled.pipelines))
    renderer.frameClock = { [clock] in clock.time }
    renderer.ensureSimTextures(drawableWidth: Self.cellsWide * Self.cellPixels,
                               drawableHeight: Self.cellsHigh * Self.cellPixels)
    try #require(renderer.simWidth == Self.cellsWide && renderer.simHeight == Self.cellsHigh)
  }

  func rippleParams(pressed: Bool, lengthScale: Float = 1, rippleDt: Float? = nil) -> GameOfLifeRippleParams {
    var params = GameOfLifeRippleParams(rippleDt: rippleDt ?? GameOfLifeRenderer.rippleStepSeconds,
                                        gridWidth: UInt32(gridWidth), gridHeight: UInt32(gridHeight))
    params.lengthScale = lengthScale
    if pressed {
      params.touches[0] = SIMD4(Self.pressCell.x, Self.pressCell.y, 1.6 * lengthScale,
                                GameOfLifeRenderer.rippleDentDepth)
      params.origins[0] = SIMD2(Self.pressCell.x, Self.pressCell.y)
      params.touchCount = 1
    }
    return params
  }

  func useBendKernel(lengthScale: Float) {
    renderer.bendKernel = (lengthScale, PlateBendKernel.weights(lengthScale: lengthScale))
  }

  func frame(_ encode: (GPUComputeEncoder) -> Void) throws {
    let ready = try GPUTextureTransfer.beginFrame(of: renderer)
    ready.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)
    encode(ready)
    ready.endEncoding()
    renderer.commitCompute()
  }

  func finish() throws {
    let target = renderer.frameNumber
    if renderer.sharedEvent.signaledValue < target {
      renderer.sharedEvent.wait(untilSignaledValue: target, timeoutMS: 5000)
    }
    try #require(renderer.sharedEvent.signaledValue >= target)
  }

  func runRipple(seconds: Float, params: GameOfLifeRippleParams) throws {
    let frames = Int((seconds / (Float(Self.stepsPerFrame) * GameOfLifeRenderer.rippleStepSeconds)).rounded())
    for _ in 0..<frames {
      try frame { renderer.encodeRipple(encoder: $0, steps: Self.stepsPerFrame, params: params) }
    }
    try finish()
  }

  func runWarmth(seconds: Float, params: GameOfLifeRippleParams) throws {
    let frames = Int((seconds / params.rippleDt).rounded())
    for _ in 0..<frames {
      try frame { renderer.encodeWarmth(encoder: $0, params: params) }
    }
    try finish()
  }

  func gaps() throws -> [Float] {
    let texture = try #require(renderer.gapA)
    var values = [Float](repeating: 0, count: gridWidth * gridHeight * 4)
    texture.getBytes(&values, bytesPerRow: gridWidth * 16,
                     from: MTLRegionMake2D(0, 0, gridWidth, gridHeight), mipmapLevel: 0)
    return stride(from: 0, to: values.count, by: 4).map { values[$0] }
  }

  func responses() throws -> [SIMD2<Float>] {
    let texture = try #require(renderer.cellResponseTexture)
    var values = [Float16](repeating: 0, count: texture.width * texture.height * 2)
    texture.getBytes(&values, bytesPerRow: texture.width * 4,
                     from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
    return stride(from: 0, to: values.count, by: 2).map { SIMD2(Float(values[$0]), Float(values[$0 + 1])) }
  }

  func fillResponses(_ response: SIMD2<Float>) throws {
    let texture = try #require(renderer.cellResponseTexture)
    let values = (0..<(texture.width * texture.height)).flatMap { _ in
      [Float16(response.x), Float16(response.y)]
    }
    texture.replace(region: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0,
                    withBytes: values, bytesPerRow: texture.width * 4)
  }

  func warmth() throws -> [Float] {
    let texture = try #require(renderer.warmthA)
    var values = [Float](repeating: 0, count: gridWidth * gridHeight)
    texture.getBytes(&values, bytesPerRow: gridWidth * 4,
                     from: MTLRegionMake2D(0, 0, gridWidth, gridHeight), mipmapLevel: 0)
    return values
  }

  func value(_ field: [Float], cellX: Float, cellY: Float) -> Float {
    let scale = Float(GameOfLifeRenderer.rippleTexelsPerCell)
    return field[Int(cellY * scale) * gridWidth + Int(cellX * scale)]
  }

  func crestDistance(_ gap: [Float]) -> Float {
    let scale = GameOfLifeRenderer.rippleTexelsPerCell
    let column = Int(Self.pressCell.x) * scale
    let firstRow = Int(Self.pressCell.y) * scale
    var best = firstRow
    for row in firstRow..<gridHeight where gap[row * gridWidth + column] > gap[best * gridWidth + column] {
      best = row
    }
    return Float(best - firstRow) / Float(scale)
  }

  func step(params: GameOfLifeParams) throws {
    let source = try #require(renderer.simA)
    let target = try #require(renderer.simB)
    let response = try #require(renderer.cellResponseTexture)
    try frame {
      renderer.encodeCellResponse(encoder: $0, response: response, params: params)
      renderer.encodeStep(encoder: $0, simA: source, simB: target, params: params)
    }
    try finish()
  }

  func fillWarmth(_ warmth: Float) throws {
    for texture in [renderer.warmthA, renderer.warmthB] {
      let target = try #require(texture)
      let values = [Float](repeating: warmth, count: gridWidth * gridHeight)
      target.replace(region: MTLRegionMake2D(0, 0, gridWidth, gridHeight), mipmapLevel: 0,
                     withBytes: values, bytesPerRow: gridWidth * 4)
    }
  }

  func fillGap(_ gap: Float, disturbance: Float = 0) throws {
    try fillGap(disturbance: disturbance) { _, _ in gap }
  }

  func fillGap(disturbance: Float = 0, _ gap: (_ texelX: Int, _ texelY: Int) -> Float) throws {
    let texture = try #require(renderer.gapA)
    var values = [Float](repeating: 0, count: gridWidth * gridHeight * 4)
    for texelY in 0..<gridHeight {
      for texelX in 0..<gridWidth {
        values[(texelY * gridWidth + texelX) * 4] = gap(texelX, texelY)
        values[(texelY * gridWidth + texelX) * 4 + 3] = disturbance
      }
    }
    texture.replace(region: MTLRegionMake2D(0, 0, gridWidth, gridHeight), mipmapLevel: 0,
                    withBytes: &values, bytesPerRow: gridWidth * 16)
  }

  func fillCheckerboard() throws {
    try fillSim { cellX, cellY in (cellX + cellY).isMultiple(of: 2) }
  }

  func lifeParams(drawableWidth: Int = Self.cellsWide * Self.cellPixels,
                  drawableHeight: Int = Self.cellsHigh * Self.cellPixels) -> GameOfLifeParams {
    var params = GameOfLifeParams(bass: 0, mid: 0, simWidth: UInt32(Self.cellsWide),
                                  simHeight: UInt32(Self.cellsHigh), frameCount: 0, spawnRate: 0)
    if let layout = GameOfLifeRenderer.cellLayout(drawableWidth: drawableWidth, drawableHeight: drawableHeight,
                                                  simWidth: Self.cellsWide, simHeight: Self.cellsHigh) {
      params.cellSize = layout.size
      params.cellOrigin = layout.origin
    }
    return params
  }

  func encodeFrame(drawableWidth: Int, drawableHeight: Int, frameDt: Double = 1.0 / 60.0) throws -> MTLTexture {
    try GPUTextureTransfer.waitForFreeSlot(of: renderer)
    clock.advance(by: frameDt)
    let texture = try #require(renderer.encodeFrame(bass: 0, mid: 0, high: 0, drawableWidth: drawableWidth,
                                                    drawableHeight: drawableHeight))
    renderer.commitCompute()
    return texture
  }

  func liveCells(of texture: MTLTexture) -> Set<SIMD2<Int>> {
    var cells = [UInt8](repeating: 0, count: Self.cellsWide * Self.cellsHigh * 2)
    texture.getBytes(&cells, bytesPerRow: Self.cellsWide * 2,
                     from: MTLRegionMake2D(0, 0, Self.cellsWide, Self.cellsHigh), mipmapLevel: 0)
    var live = Set<SIMD2<Int>>()
    for cellY in 0..<Self.cellsHigh {
      for cellX in 0..<Self.cellsWide where cells[(cellY * Self.cellsWide + cellX) * 2] > 127 {
        live.insert(SIMD2(cellX, cellY))
      }
    }
    return live
  }

  func runLineLoad() throws -> [[Float]] {
    let sim = try #require(renderer.simA)
    let lineLoad = try #require(renderer.lineLoadTexture)
    let params = lifeParams()
    try frame { renderer.encodeLineLoad(encoder: $0, simSource: sim, lineLoad: lineLoad, params: params) }
    try finish()
    var values = [Float](repeating: 0, count: lineLoad.width * 3)
    lineLoad.getBytes(&values, bytesPerRow: lineLoad.width * 4,
                      from: MTLRegionMake2D(0, 0, lineLoad.width, 3), mipmapLevel: 0)
    return (0..<3).map { Array(values[($0 * lineLoad.width)..<(($0 + 1) * lineLoad.width)]) }
  }

  func fillSim(_ isLive: (_ x: Int, _ y: Int) -> Bool) throws {
    let texture = try #require(renderer.simA)
    var cells = [UInt8](repeating: 0, count: Self.cellsWide * Self.cellsHigh * 2)
    for cellY in 0..<Self.cellsHigh {
      for cellX in 0..<Self.cellsWide where isLive(cellX, cellY) {
        cells[(cellY * Self.cellsWide + cellX) * 2] = 255
        cells[(cellY * Self.cellsWide + cellX) * 2 + 1] = 255
      }
    }
    texture.replace(region: MTLRegionMake2D(0, 0, Self.cellsWide, Self.cellsHigh), mipmapLevel: 0,
                    withBytes: &cells, bytesPerRow: Self.cellsWide * 2)
  }

  func render(tilt: SIMD2<Float> = .zero, stepElapsed: Float = 0, lobeAxis: SIMD2<Float>? = nil,
              width: Int = Self.cellsWide * Self.cellPixels,
              height: Int = Self.cellsHigh * Self.cellPixels) throws -> GameOfLifeRenderedBoard {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                              height: height, mipmapped: false)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .shared
    let output = try #require(renderer.device.makeTexture(descriptor: descriptor))
    renderer.residencySet.addAllocation(output)
    renderer.residencySet.commit()

    let sim = try #require(renderer.simA)
    let gap = try #require(renderer.gapA)
    let lineLoad = try #require(renderer.lineLoadTexture)
    let warmth = try #require(renderer.warmthA)
    let response = try #require(renderer.cellResponseTexture)
    var params = lifeParams(drawableWidth: width, drawableHeight: height)
    params.tilt = tilt
    params.stepElapsed = stepElapsed
    params.lobeAxis = lobeAxis ?? params.lobeAxis
    try frame {
      renderer.encodeCellResponse(encoder: $0, response: response, params: params)
      renderer.encodeRender(encoder: $0, simSource: sim, gapSource: gap, lineLoad: lineLoad,
                            warmth: warmth, response: response, outputTex: output, params: params)
    }
    try finish()

    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    output.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    return GameOfLifeRenderedBoard(pixels: pixels, width: width)
  }
}

struct GameOfLifeRenderedBoard {
  let pixels: [UInt8]
  let width: Int

  func green(pixelX: Int, pixelY: Int) -> Float {
    Float(pixels[(pixelY * width + pixelX) * 4 + 1]) / 255
  }

  func colour(cellX: Int, cellY: Int) -> SIMD3<Float> {
    let half = GameOfLifeRendererHarness.cellPixels / 2
    let offset = ((cellY * GameOfLifeRendererHarness.cellPixels + half) * width
                  + cellX * GameOfLifeRendererHarness.cellPixels + half) * 4
    return SIMD3(Float(pixels[offset + 2]), Float(pixels[offset + 1]), Float(pixels[offset])) / 255
  }

  func meanColour(live: Bool) -> SIMD3<Float> {
    var total = SIMD3<Float>(repeating: 0)
    var count: Float = 0
    for cellY in 0..<GameOfLifeRendererHarness.cellsHigh {
      for cellX in 0..<GameOfLifeRendererHarness.cellsWide where (cellX + cellY).isMultiple(of: 2) == live {
        let half = GameOfLifeRendererHarness.cellPixels / 2
        let offset = ((cellY * GameOfLifeRendererHarness.cellPixels + half) * width
                      + cellX * GameOfLifeRendererHarness.cellPixels + half) * 4
        total += SIMD3(Float(pixels[offset + 2]), Float(pixels[offset + 1]), Float(pixels[offset])) / 255
        count += 1
      }
    }
    return total / count
  }
}

#endif
