//
//  LiquidLightRendererHarness.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore
import Testing
@testable import VisualMan

@MainActor
struct LiquidLightRendererHarness {
  static let drawableWidth = 160
  static let drawableHeight = 240

  let renderer: LiquidLightRenderer
  let transfer: GPUTextureTransfer

  init() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    renderer = try #require(await LiquidLightRenderer.create(device: device))
    transfer = try GPUTextureTransfer(device: device)
  }

  func makePhaseTextures(width: Int, height: Int,
                         format: MTLPixelFormat? = nil) throws -> (MTLTexture, MTLTexture) {
    let descriptor = LiquidLightRenderer.phaseTextureDescriptor(width: width, height: height)
    if let format { descriptor.pixelFormat = format }
    let a = try #require(renderer.device.makeTexture(descriptor: descriptor))
    let b = try #require(renderer.device.makeTexture(descriptor: descriptor))
    renderer.residencySet.addAllocation(a)
    renderer.residencySet.addAllocation(b)
    renderer.residencySet.commit()
    renderer.simWidth = width
    renderer.simHeight = height
    return (a, b)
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
    try GPUTextureTransfer.waitForFrames(of: renderer)
  }

  func seed(_ phase: MTLTexture) throws {
    try frame { renderer.seedPhase(encoder: $0, phaseOut: phase) }
  }

  @discardableResult
  func relax(from a: MTLTexture, scratch b: MTLTexture, steps: Int) throws -> MTLTexture {
    var src = a
    var dst = b
    var remaining = steps
    while remaining > 0 {
      let batch = min(remaining, 50)
      try frame { encoder in
        for _ in 0..<batch {
          renderer.reduceMassMultiplier(encoder: encoder, phase: src)
          renderer.relaxPhase(encoder: encoder, phaseIn: src, phaseOut: dst)
          encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
          swap(&src, &dst)
        }
      }
      remaining -= batch
    }
    return src
  }

  func layerMeans(_ phase: MTLTexture) throws -> [Float] {
    let values = try transfer.floats(of: phase)
    return (0..<4).map { mean(channel(values, $0, of: 4)) }
  }

  func step(audio: SIMD3<Float> = .zero, dt: Double = 1.0 / 60.0) -> SIMD3<Float> {
    renderer.lastFrameTime = CACurrentMediaTime() - dt
    return renderer.processAudio(bass: audio.x, mid: audio.y, high: audio.z)
  }

  func renderFrames(_ count: Int, audio: SIMD3<Float> = .zero,
                    width: Int = drawableWidth, height: Int = drawableHeight) throws -> MTLTexture {
    var output: MTLTexture?
    for _ in 0..<count {
      renderer.lastFrameTime = CACurrentMediaTime() - 1.0 / 60.0
      guard let texture = renderer.encodeFrame(bass: audio.x, mid: audio.y, high: audio.z,
                                               drawableWidth: width, drawableHeight: height) else { continue }
      renderer.commitCompute()
      output = texture
    }
    try GPUTextureTransfer.waitForFrames(of: renderer)
    return try #require(output)
  }
}

#endif
