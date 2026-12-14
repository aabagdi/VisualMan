//
//  TechnicolorGasRendererHarness.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

@MainActor
struct TechnicolorGasRendererHarness {
  static let detail: Float = 0.02
  static let drawableSize = 160
  static let gridSize = 128

  private static var compiled: (device: MTLDevice, pipelines: TechnicolorGasRenderer.Pipelines)?

  let renderer: TechnicolorGasRenderer
  let transfer: GPUTextureTransfer<TechnicolorGasRenderer>
  let clock = TestFrameClock()

  var width: Int { renderer.gridWidth }
  var height: Int { renderer.gridHeight }

  init() async throws {
    if Self.compiled == nil, let device = MTLCreateSystemDefaultDevice(),
       let pipelines = await TechnicolorGasRenderer.compilePipelines(device: device) {
      Self.compiled = (device, pipelines)
    }
    let compiled = try #require(Self.compiled)
    renderer = try #require(await TechnicolorGasRenderer.create(device: compiled.device,
                            pipelines: compiled.pipelines))
    renderer.frameClock = { [clock] in clock.time }
    transfer = GPUTextureTransfer(renderer: renderer)
    renderer.setSimulationDetail(Self.detail)
    renderer.ensureSimulationGrid(drawableWidth: Self.drawableSize, drawableHeight: Self.drawableSize)
    try #require(renderer.gridWidth == Self.gridSize && renderer.gridHeight == Self.gridSize)
  }

  func frame(_ encode: (GPUComputeEncoder) -> Void) throws {
    let ready = try GPUTextureTransfer.beginFrame(of: renderer)
    ready.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)
    encode(ready)
    ready.endEncoding()
    renderer.commitCompute()
    try finish()
  }

  func finish() throws {
    try GPUTextureTransfer.waitForFrames(of: renderer)
  }

  func renderFrames(_ count: Int, bass: Float, mid: Float, high: Float,
                    drawableWidth: Int = TechnicolorGasRendererHarness.drawableSize,
                    drawableHeight: Int = TechnicolorGasRendererHarness.drawableSize) throws -> MTLTexture {
    var output: MTLTexture?
    for _ in 0..<count {
      try GPUTextureTransfer.waitForFreeSlot(of: renderer)
      clock.advance(by: 1.0 / 60.0)
      let texture = try #require(renderer.encodeFrame(bass: bass, mid: mid, high: high,
                                                      drawableWidth: drawableWidth,
                                                      drawableHeight: drawableHeight))
      renderer.commitCompute()
      output = texture
    }
    try finish()
    return try #require(output)
  }

  func velocity() throws -> [Float] {
    try transfer.floats(of: renderer.velocityA)
  }

  func dye() throws -> [Float] {
    try transfer.floats(of: renderer.dyeA)
  }

  func uploadVelocity(_ field: (_ x: Int, _ y: Int) -> SIMD2<Float>) throws {
    var values = [Float](repeating: 0, count: width * height * 2)
    for row in 0..<height {
      for column in 0..<width {
        let cellVelocity = field(column, row)
        values[(row * width + column) * 2] = cellVelocity.x
        values[(row * width + column) * 2 + 1] = cellVelocity.y
      }
    }
    try transfer.upload(values, to: renderer.velocityA)
  }

  func uploadDye(_ value: SIMD4<Float>) throws {
    var values = [Float](repeating: 0, count: width * height * 4)
    for cellIndex in 0..<(width * height) {
      values[cellIndex * 4] = value.x
      values[cellIndex * 4 + 1] = value.y
      values[cellIndex * 4 + 2] = value.z
      values[cellIndex * 4 + 3] = value.w
    }
    try transfer.upload(values, to: renderer.dyeA)
  }

  func divergence(_ velocity: [Float]) -> [Float] {
    var result = [Float](repeating: 0, count: width * height)
    func u(_ column: Int, _ row: Int) -> Float { velocity[(row * width + column) * 2] }
    func v(_ column: Int, _ row: Int) -> Float { velocity[(row * width + column) * 2 + 1] }
    for row in 0..<height {
      for column in 0..<width {
        let left = column == 0 ? 0 : u(column, row)
        let bottom = row == 0 ? 0 : v(column, row)
        let right = column + 1 < width ? u(column + 1, row) : 0
        let top = row + 1 < height ? v(column, row + 1) : 0
        result[row * width + column] = right - left + top - bottom
      }
    }
    return result
  }

  func rms(_ values: [Float]) -> Float {
    (values.reduce(0) { $0 + $1 * $1 } / Float(max(values.count, 1))).squareRoot()
  }

  static func noise(_ column: Int, _ row: Int, salt: UInt32) -> Float {
    var hash = UInt32(truncatingIfNeeded: column) &* 0x8DA6B343
    hash ^= UInt32(truncatingIfNeeded: row) &* 0xD8163841 ^ salt &* 0xCB1AB31F
    hash ^= hash >> 13
    hash = hash &* 0x5BD1E995
    hash ^= hash >> 15
    return Float(hash & 0xFFFF) / 65535 - 0.5
  }
}

#endif
