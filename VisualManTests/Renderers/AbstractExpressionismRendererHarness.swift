//
//  AbstractExpressionismRendererHarness.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

@MainActor
struct AbstractExpressionismRendererHarness {
  static let drawableWidth = 200
  static let drawableHeight = 360

  private static var compiled: (device: MTLDevice, pipelines: AbstractExpressionismRenderer.Pipelines)?

  let renderer: AbstractExpressionismRenderer
  let transfer: GPUTextureTransfer<AbstractExpressionismRenderer>
  let clock = TestFrameClock()

  init() async throws {
    if Self.compiled == nil, let device = MTLCreateSystemDefaultDevice(),
       let pipelines = await AbstractExpressionismRenderer.compilePipelines(device: device) {
      Self.compiled = (device, pipelines)
    }
    let compiled = try #require(Self.compiled)
    renderer = try #require(await AbstractExpressionismRenderer.create(device: compiled.device,
                            pipelines: compiled.pipelines))
    renderer.frameClock = { [clock] in clock.time }
    transfer = GPUTextureTransfer(renderer: renderer)
    renderer.beginSong(key: "VisualManTests")
  }

  func elapse(_ dt: Double) {
    if renderer.lastFrameTime == 0 { renderer.lastFrameTime = clock.time }
    clock.advance(by: dt)
  }

  @discardableResult
  func frame(bass: Float = 0, mid: Float = 0, high: Float = 0,
             width: Int = drawableWidth, height: Int = drawableHeight,
             dt: Double = 1.0 / 60.0) throws -> MTLTexture {
    var output: MTLTexture?
    for _ in 0..<300 where output == nil {
      elapse(dt)
      output = renderer.encodeFrame(bass: bass, mid: mid, high: high,
                                    drawableWidth: width, drawableHeight: height)
    }
    let texture = try #require(output)
    renderer.commitCompute()
    return texture
  }

  func frames(_ count: Int, bass: Float = 0, mid: Float = 0, high: Float = 0,
              dt: Double = 1.0 / 60.0) throws {
    for _ in 0..<count {
      try frame(bass: bass, mid: mid, high: high, dt: dt)
    }
  }

  func paint(frames count: Int = 60) throws {
    try frames(count, bass: 0.8, mid: 0.8, high: 0.8)
    try finish()
  }

  func encode(_ body: (GPUComputeEncoder) -> Void) throws {
    var encoder = renderer.beginFrame()
    for _ in 0..<300 where encoder == nil {
      encoder = renderer.beginFrame()
    }
    let ready = try #require(encoder)
    ready.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)
    body(ready)
    ready.endEncoding()
    renderer.commitCompute()
  }

  func finish() throws {
    try GPUTextureTransfer.waitForFrames(of: renderer)
  }

  func latestColor() throws -> [Float] {
    try transfer.floats(of: try #require(renderer.currentIsA ? renderer.colorA : renderer.colorB))
  }

  func latestHeightWet() throws -> [Float] {
    try transfer.floats(of: try #require(renderer.currentIsA ? renderer.heightWetA : renderer.heightWetB))
  }

  static func stroke(_ type: AbExStrokeType, at position: SIMD2<Float> = .zero, angle: Float = 0,
                     length: Float = 0.05, width: Float = 0.01) -> AbExStroke {
    AbExStroke(posAngle: SIMD4(position.x, position.y, angle, length),
               sizeOpacity: SIMD4(width, 1, 0, type.shaderValue),
               color: SIMD4(0.5, 0.2, 0.1, 0),
               animation: SIMD4(0, 1, 1, 0))
  }

  static func largest(_ values: [Float]) -> Float {
    values.reduce(0) { max($0, abs($1)) }
  }
}

#endif
