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
    var encoder = renderer.beginFrame()
    for _ in 0..<300 where encoder == nil {
      encoder = renderer.beginFrame()
    }
    let ready = try #require(encoder)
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
                    drawableHeight: Int = TechnicolorGasRendererHarness.drawableSize) throws -> MTLTexture? {
    var output: MTLTexture?
    for _ in 0..<count {
      clock.advance(by: 1.0 / 60.0)
      guard let texture = renderer.encodeFrame(bass: bass, mid: mid, high: high,
                                               drawableWidth: drawableWidth,
                                               drawableHeight: drawableHeight) else { continue }
      renderer.commitCompute()
      output = texture
    }
    try finish()
    return output
  }

  func velocity() throws -> [Float] {
    try transfer.floats(of: renderer.velocityA)
  }

  func dye() throws -> [Float] {
    try transfer.floats(of: renderer.dyeA)
  }

  func uploadVelocity(_ field: (_ x: Int, _ y: Int) -> SIMD2<Float>) throws {
    var values = [Float](repeating: 0, count: width * height * 2)
    for y in 0..<height {
      for x in 0..<width {
        let v = field(x, y)
        values[(y * width + x) * 2] = v.x
        values[(y * width + x) * 2 + 1] = v.y
      }
    }
    try transfer.upload(values, to: renderer.velocityA)
  }

  func uploadDye(_ value: SIMD4<Float>) throws {
    var values = [Float](repeating: 0, count: width * height * 4)
    for i in 0..<(width * height) {
      values[i * 4] = value.x
      values[i * 4 + 1] = value.y
      values[i * 4 + 2] = value.z
      values[i * 4 + 3] = value.w
    }
    try transfer.upload(values, to: renderer.dyeA)
  }

  func divergence(_ velocity: [Float]) -> [Float] {
    var result = [Float](repeating: 0, count: width * height)
    func u(_ x: Int, _ y: Int) -> Float { velocity[(y * width + x) * 2] }
    func v(_ x: Int, _ y: Int) -> Float { velocity[(y * width + x) * 2 + 1] }
    for y in 0..<height {
      for x in 0..<width {
        let left = x == 0 ? 0 : u(x, y)
        let bottom = y == 0 ? 0 : v(x, y)
        let right = x + 1 < width ? u(x + 1, y) : 0
        let top = y + 1 < height ? v(x, y + 1) : 0
        result[y * width + x] = right - left + top - bottom
      }
    }
    return result
  }

  func rms(_ values: [Float]) -> Float {
    (values.reduce(0) { $0 + $1 * $1 } / Float(max(values.count, 1))).squareRoot()
  }

  static func noise(_ x: Int, _ y: Int, salt: UInt32) -> Float {
    var h = UInt32(truncatingIfNeeded: x) &* 0x8DA6B343
    h ^= UInt32(truncatingIfNeeded: y) &* 0xD8163841 ^ salt &* 0xCB1AB31F
    h ^= h >> 13
    h = h &* 0x5BD1E995
    h ^= h >> 15
    return Float(h & 0xFFFF) / 65535 - 0.5
  }
}

#endif
