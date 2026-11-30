//
//  AudioCAMetalLayerView+Blit.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/15/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore
import os

extension AudioCAMetalLayerView.Coordinator {
  static func makeBlitResources(device: MTLDevice, pixelFormat: MTLPixelFormat)
  -> (pipeline: (any MTLRenderPipelineState)?, tables: [GPUArgumentTable]) {
    guard let library = device.makeDefaultLibrary() else {
      blitLogger.error("Failed to create default Metal library for blit pipeline")
      return (nil, [])
    }
    guard let compiler = GPUPipelineCompiler(device: device),
          let tables = GPUArgumentTable.makeTables(device: device, count: Int(R.maxFramesInFlight),
                                                   maxTextureBindCount: 1, maxBufferBindCount: 0) else {
      blitLogger.error("Failed to create blit resources")
      return (nil, [])
    }
    do {
      let pipeline = try compiler.makeRenderPipelineState(vertex: "blitVertex", fragment: "blitFragment",
                                                          library: library, pixelFormat: pixelFormat)
      return (pipeline, tables)
    } catch {
      blitLogger.error("Failed to create blit pipeline: \(error.localizedDescription)")
      return (nil, [])
    }
  }

  static func makePresentAllocators(device: MTLDevice) -> [GPUCommandAllocator] {
    var allocators = [GPUCommandAllocator]()
    for _ in 0..<R.maxFramesInFlight {
      guard let allocator = GPUCommandAllocator(device: device) else {
        blitLogger.error("Failed to create present command allocators")
        return []
      }
      allocators.append(allocator)
    }
    return allocators
  }

  static func encodeBlitPass(into commandBuffer: GPUCommandBuffer,
                             allocator: GPUCommandAllocator,
                             target: MTLTexture,
                             clearColor: MTLClearColor,
                             pipeline: any MTLRenderPipelineState,
                             table: GPUArgumentTable,
                             source: MTLTexture?) {
    commandBuffer.beginCommandBuffer(allocator: allocator)
    switch (commandBuffer, table) {
    case (.metal4(let commandBuffer), .metal4(let table)):
      let renderPassDesc = MTL4RenderPassDescriptor()
      configure(renderPassDesc.colorAttachments[0], target: target, clearColor: clearColor)
      guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else { break }
      if let source {
        encoder.barrier(afterQueueStages: .dispatch, beforeStages: .fragment)
        encoder.setRenderPipelineState(pipeline)
        table.setTexture(source.gpuResourceID, index: 0)
        encoder.setArgumentTable(table, stages: .fragment)
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
      }
      encoder.endEncoding()
    case (.metal3(let commandBuffer), _):
      let renderPassDesc = MTLRenderPassDescriptor()
      configure(renderPassDesc.colorAttachments[0], target: target, clearColor: clearColor)
      guard let encoder = commandBuffer.current?.makeRenderCommandEncoder(descriptor: renderPassDesc) else { break }
      if let source {
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      }
      encoder.endEncoding()
    default:
      assertionFailure("Blit argument table does not belong to the command buffer's backend")
    }
    commandBuffer.endCommandBuffer()
  }

  private static func configure(_ attachment: MTLRenderPassColorAttachmentDescriptor,
                                target: MTLTexture, clearColor: MTLClearColor) {
    attachment.texture = target
    attachment.loadAction = .clear
    attachment.storeAction = .store
    attachment.clearColor = clearColor
  }

  static func commitPresent(_ commandBuffer: GPUCommandBuffer, on queue: GPUCommandQueue,
                            drawable: any CAMetalDrawable, event: any MTLSharedEvent, value: UInt64,
                            completion: @escaping @Sendable ((any Error)?) -> Void) {
    switch (queue, commandBuffer) {
    case (.metal4(let queue), .metal4(let commandBuffer)):
      let commitOptions = MTL4CommitOptions()
      commitOptions.addFeedbackHandler { @Sendable feedback in
        completion(feedback.error)
      }
      queue.waitForDrawable(drawable)
      queue.commit([commandBuffer], options: commitOptions)
      queue.signalDrawable(drawable)
      queue.signalEvent(event, value: value)
    case (.metal3, .metal3(let commandBuffer)):
      commandBuffer.commit(signaling: event, value: value, presenting: drawable, completion: completion)
    default:
      assertionFailure("Present command buffer does not belong to the queue's backend")
    }
  }
}

nonisolated final class PresentGate: Sendable {
  private struct State {
    var drawableSignaled = false
    var gpuCompleted = false
    var gpuFailed = false
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  func markDrawableSignaled() -> Bool {
    state.withLock { state in
      state.drawableSignaled = true
      return state.gpuCompleted && !state.gpuFailed
    }
  }

  func markGPUCompleted(failed: Bool) -> Bool {
    state.withLock { state in
      state.gpuCompleted = true
      state.gpuFailed = failed
      return state.drawableSignaled && !failed
    }
  }
}

#endif
