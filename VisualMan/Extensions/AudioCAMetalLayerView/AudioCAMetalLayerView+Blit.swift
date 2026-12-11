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
  static func makeBlitPipeline(device: MTLDevice, pixelFormat: MTLPixelFormat) -> (any MTLRenderPipelineState)? {
    guard let library = device.makeDefaultLibrary() else {
      blitLogger.error("Failed to create default Metal library for blit pipeline")
      return nil
    }
    guard let compiler = GPUPipelineCompiler(device: device) else {
      blitLogger.error("Failed to create blit pipeline compiler")
      return nil
    }
    do {
      return try compiler.makeRenderPipelineState(vertex: "blitVertex", fragment: "blitFragment",
                                                  library: library, pixelFormat: pixelFormat)
    } catch {
      blitLogger.error("Failed to create blit pipeline: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  static func makeBlitArgumentTables(device: MTLDevice) -> [GPUArgumentTable]? {
    guard case .metal4 = GPUBackend(device: device) else { return [] }
    guard let tables = GPUArgumentTable.makeTables(device: device, count: Int(R.maxFramesInFlight),
                                                   maxTextureBindCount: 1, maxBufferBindCount: 0) else {
      blitLogger.error("Failed to create blit argument tables")
      return nil
    }
    return tables
  }

  var hasPresentResources: Bool {
    blitPipeline != nil && blitArgumentTables != nil && !presentAllocators.isEmpty
      && presentCommandBuffer != nil && presentEvent != nil
  }

  func configurePresentResources(pixelFormat: MTLPixelFormat, rebuildsPipeline: Bool) {
    if rebuildsPipeline, blitPipeline != nil {
      blitPipeline = Self.makeBlitPipeline(device: renderer.device, pixelFormat: pixelFormat)
    }
    presentResourceRetry.reset()
  }

  func recoverPresentResources(pixelFormat: MTLPixelFormat) -> Bool {
    if presentResourceRetry.isPending, !presentResourceRetry.isDue() { return false }
    let missing = missingPresentResources
    remakeMissingPresentResources(pixelFormat: pixelFormat)
    if hasPresentResources {
      blitLogger.info("""
        \(String(describing: R.self), privacy: .public) remade \(missing, privacy: .public) on attempt \
        \(self.presentResourceRetry.failures + 1)
        """)
      presentResourceRetry.reset()
      return true
    }
    presentResourceRetry.recordFailure()
    if presentResourceRetry.failures == 1 {
      blitLogger.fault("""
        \(String(describing: R.self), privacy: .public) cannot present: \
        \(self.missingPresentResources, privacy: .public); retrying
        """)
    } else if presentResourceRetry.isExhausted {
      blitLogger.fault("""
        \(String(describing: R.self), privacy: .public) still cannot present after \
        \(self.presentResourceRetry.failures) attempts: \(self.missingPresentResources, privacy: .public); \
        waiting for the next window attach
        """)
    }
    return false
  }

  private func remakeMissingPresentResources(pixelFormat: MTLPixelFormat) {
    let device = renderer.device
    if blitPipeline == nil {
      blitPipeline = Self.makeBlitPipeline(device: device, pixelFormat: pixelFormat)
    }
    if blitArgumentTables == nil {
      blitArgumentTables = Self.makeBlitArgumentTables(device: device)
    }
    if presentAllocators.isEmpty {
      presentAllocators = Self.makePresentAllocators(device: device)
    }
    if presentCommandBuffer == nil {
      presentCommandBuffer = renderer.commandQueue.makeCommandBuffer(device: device)
    }
    if presentEvent == nil {
      presentEvent = device.makeSharedEvent()
      presentCount = 0
    }
  }

  private var missingPresentResources: String {
    [blitPipeline == nil ? "blit pipeline" : nil,
     blitArgumentTables == nil ? "argument tables" : nil,
     presentAllocators.isEmpty ? "allocators" : nil,
     presentCommandBuffer == nil ? "command buffer" : nil,
     presentEvent == nil ? "event" : nil]
      .compactMap { $0 }
      .joined(separator: ", ")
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
                             table: GPUArgumentTable?,
                             source: MTLTexture?,
                             encodeMore: ((GPUCommandBuffer) -> Void)? = nil) -> Bool {
    commandBuffer.beginCommandBuffer(allocator: allocator)
    defer { commandBuffer.endCommandBuffer() }
    switch (commandBuffer, table) {
    case (.metal4(let commandBuffer), .metal4(let table)?):
      let renderPassDesc = MTL4RenderPassDescriptor()
      configure(renderPassDesc.colorAttachments[0], target: target, clearColor: clearColor)
      guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else { return false }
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
      guard let encoder = commandBuffer.current?.makeRenderCommandEncoder(descriptor: renderPassDesc) else {
        return false
      }
      if let source {
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      }
      encoder.endEncoding()
    default:
      assertionFailure("Blit argument table does not belong to the command buffer's backend")
      return false
    }
    encodeMore?(commandBuffer)
    return true
  }

  private static func configure(_ attachment: MTLRenderPassColorAttachmentDescriptor,
                                target: MTLTexture, clearColor: MTLClearColor) {
    attachment.texture = target
    attachment.loadAction = .clear
    attachment.storeAction = .store
    attachment.clearColor = clearColor
  }

  static func commitPresent(_ commandBuffer: GPUCommandBuffer, on queue: GPUCommandQueue,
                            drawable: (any CAMetalDrawable)?, event: any MTLSharedEvent, value: UInt64,
                            completion: (@Sendable ((any Error)?) -> Void)? = nil) {
    switch (queue, commandBuffer) {
    case (.metal4(let queue), .metal4(let commandBuffer)):
      let commitOptions = MTL4CommitOptions()
      if let completion {
        commitOptions.addFeedbackHandler { @Sendable feedback in
          completion(feedback.error)
        }
      }
      if let drawable { queue.waitForDrawable(drawable) }
      queue.commit([commandBuffer], options: commitOptions)
      if let drawable { queue.signalDrawable(drawable) }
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
