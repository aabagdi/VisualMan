//
//  LiquidLightRendererHarness.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

@MainActor
struct LiquidLightRendererHarness {
  static let drawableWidth = 160
  static let drawableHeight = 240

  private static var compiled: (device: MTLDevice, pipelines: LiquidLightRenderer.Pipelines)?

  let renderer: LiquidLightRenderer
  let transfer: GPUTextureTransfer<LiquidLightRenderer>
  let clock = TestFrameClock()

  init() async throws {
    if Self.compiled == nil, let device = MTLCreateSystemDefaultDevice(),
       let pipelines = await LiquidLightRenderer.compilePipelines(device: device) {
      Self.compiled = (device, pipelines)
    }
    let compiled = try #require(Self.compiled)
    renderer = try #require(await LiquidLightRenderer.create(device: compiled.device,
                            pipelines: compiled.pipelines))
    renderer.frameClock = { [clock] in clock.time }
    transfer = GPUTextureTransfer(renderer: renderer)
  }

  func makePhaseTextures(width: Int, height: Int,
                         format: MTLPixelFormat? = nil) throws -> (MTLTexture, MTLTexture) {
    let descriptor = LiquidLightRenderer.phaseTextureDescriptor(width: width, height: height)
    if let format { descriptor.pixelFormat = format }
    let firstPhase = try #require(renderer.device.makeTexture(descriptor: descriptor))
    let secondPhase = try #require(renderer.device.makeTexture(descriptor: descriptor))
    renderer.residencySet.addAllocation(firstPhase)
    renderer.residencySet.addAllocation(secondPhase)
    renderer.residencySet.commit()
    renderer.simWidth = width
    renderer.simHeight = height
    return (firstPhase, secondPhase)
  }

  func frame(_ encode: (GPUComputeEncoder) -> Void) throws {
    let ready = try GPUTextureTransfer.beginFrame(of: renderer)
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
  func relax(from phase: MTLTexture, scratch scratchPhase: MTLTexture, steps: Int) throws -> MTLTexture {
    var src = phase
    var dst = scratchPhase
    var remaining = steps
    while remaining > 0 {
      let batch = min(remaining, 50)
      let firstStep = steps - remaining
      try frame { encoder in
        for offset in 0..<batch {
          renderer.reduceMassMultiplier(encoder: encoder, phase: src)
          renderer.relaxPhase(encoder: encoder, phaseIn: src, phaseOut: dst, step: firstStep + offset)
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

  func elapse(_ frameDt: Double) {
    if renderer.lastFrameTime == 0 { renderer.lastFrameTime = clock.time }
    clock.advance(by: frameDt)
  }

  func step(audio: SIMD3<Float> = .zero, frameDt: Double = 1.0 / 60.0) -> SIMD3<Float> {
    elapse(frameDt)
    return renderer.processAudio(bass: audio.x, mid: audio.y, high: audio.z)
  }

  func renderFrames(_ count: Int, audio: SIMD3<Float> = .zero,
                    width: Int = drawableWidth, height: Int = drawableHeight) throws -> MTLTexture {
    var output: MTLTexture?
    for _ in 0..<count {
      try GPUTextureTransfer.waitForFreeSlot(of: renderer)
      elapse(1.0 / 60.0)
      let texture = try #require(renderer.encodeFrame(bass: audio.x, mid: audio.y, high: audio.z,
                                                      drawableWidth: width, drawableHeight: height))
      renderer.commitCompute()
      output = texture
    }
    try GPUTextureTransfer.waitForFrames(of: renderer)
    return try #require(output)
  }
}

#endif
