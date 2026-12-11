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

  func rippleParams(pressed: Bool, lengthScale: Float = 1, dt: Float? = nil) -> GameOfLifeRippleParams {
    var params = GameOfLifeRippleParams(dt: dt ?? GameOfLifeRenderer.rippleStepSeconds,
                                        gridWidth: UInt32(gridWidth), gridHeight: UInt32(gridHeight))
    params.lengthScale = lengthScale
    renderer.bendKernel = (lengthScale, PlateBendKernel.weights(lengthScale: lengthScale))
    if pressed {
      params.touches[0] = SIMD4(Self.pressCell.x, Self.pressCell.y, 1.6 * lengthScale,
                                GameOfLifeRenderer.rippleDentDepth)
      params.touchCount = 1
    }
    return params
  }

  func frame(_ encode: (GPUComputeEncoder) -> Void) throws {
    var encoder = renderer.beginFrame()
    for _ in 0..<300 where encoder == nil {
      encoder = renderer.beginFrame()
    }
    let ready = try #require(encoder)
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
    let frames = Int((seconds / params.dt).rounded())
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

  func fillGap(_ gap: Float) throws {
    try fillGap { _, _ in gap }
  }

  func fillGap(_ gap: (_ texelX: Int, _ texelY: Int) -> Float) throws {
    let texture = try #require(renderer.gapA)
    var values = [Float](repeating: 0, count: gridWidth * gridHeight * 4)
    for y in 0..<gridHeight {
      for x in 0..<gridWidth { values[(y * gridWidth + x) * 4] = gap(x, y) }
    }
    texture.replace(region: MTLRegionMake2D(0, 0, gridWidth, gridHeight), mipmapLevel: 0,
                    withBytes: &values, bytesPerRow: gridWidth * 16)
  }

  func fillCheckerboard() throws {
    try fillSim { x, y in (x + y).isMultiple(of: 2) }
  }

  func lifeParams() -> GameOfLifeParams {
    var params = GameOfLifeParams(bass: 0, mid: 0, simWidth: UInt32(Self.cellsWide),
                                  simHeight: UInt32(Self.cellsHigh), frameCount: 0, spawnRate: 0)
    if let layout = GameOfLifeRenderer.cellLayout(drawableWidth: Self.cellsWide * Self.cellPixels,
                                                  drawableHeight: Self.cellsHigh * Self.cellPixels,
                                                  simWidth: Self.cellsWide, simHeight: Self.cellsHigh) {
      params.cellSize = layout.size
      params.cellOrigin = layout.origin
    }
    return params
  }

  func encodeFrame(drawableWidth: Int, drawableHeight: Int, dt: Double = 1.0 / 60.0) -> MTLTexture? {
    clock.advance(by: dt)
    guard let texture = renderer.encodeFrame(bass: 0, mid: 0, high: 0, drawableWidth: drawableWidth,
                                             drawableHeight: drawableHeight) else { return nil }
    renderer.commitCompute()
    return texture
  }

  func liveCells(of texture: MTLTexture) -> Set<SIMD2<Int>> {
    var cells = [UInt8](repeating: 0, count: Self.cellsWide * Self.cellsHigh * 2)
    texture.getBytes(&cells, bytesPerRow: Self.cellsWide * 2,
                     from: MTLRegionMake2D(0, 0, Self.cellsWide, Self.cellsHigh), mipmapLevel: 0)
    var live = Set<SIMD2<Int>>()
    for y in 0..<Self.cellsHigh {
      for x in 0..<Self.cellsWide where cells[(y * Self.cellsWide + x) * 2] > 127 {
        live.insert(SIMD2(x, y))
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
    for y in 0..<Self.cellsHigh {
      for x in 0..<Self.cellsWide where isLive(x, y) {
        cells[(y * Self.cellsWide + x) * 2] = 255
        cells[(y * Self.cellsWide + x) * 2 + 1] = 255
      }
    }
    texture.replace(region: MTLRegionMake2D(0, 0, Self.cellsWide, Self.cellsHigh), mipmapLevel: 0,
                    withBytes: &cells, bytesPerRow: Self.cellsWide * 2)
  }

  func render(tilt: SIMD2<Float> = .zero) throws -> GameOfLifeRenderedBoard {
    let width = Self.cellsWide * Self.cellPixels
    let height = Self.cellsHigh * Self.cellPixels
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
    var params = lifeParams()
    params.tilt = tilt
    try frame {
      renderer.encodeRender(encoder: $0, simSource: sim, gapSource: gap, lineLoad: lineLoad,
                            warmth: warmth, outputTex: output, params: params)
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

  func colour(cellX: Int, cellY: Int) -> SIMD3<Float> {
    let half = GameOfLifeRendererHarness.cellPixels / 2
    let offset = ((cellY * GameOfLifeRendererHarness.cellPixels + half) * width
                  + cellX * GameOfLifeRendererHarness.cellPixels + half) * 4
    return SIMD3(Float(pixels[offset + 2]), Float(pixels[offset + 1]), Float(pixels[offset])) / 255
  }

  func meanColour(live: Bool) -> SIMD3<Float> {
    var total = SIMD3<Float>(repeating: 0)
    var count: Float = 0
    for y in 0..<GameOfLifeRendererHarness.cellsHigh {
      for x in 0..<GameOfLifeRendererHarness.cellsWide where (x + y).isMultiple(of: 2) == live {
        let half = GameOfLifeRendererHarness.cellPixels / 2
        let offset = ((y * GameOfLifeRendererHarness.cellPixels + half) * width
                      + x * GameOfLifeRendererHarness.cellPixels + half) * 4
        total += SIMD3(Float(pixels[offset + 2]), Float(pixels[offset + 1]), Float(pixels[offset])) / 255
        count += 1
      }
    }
    return total / count
  }
}

#endif
