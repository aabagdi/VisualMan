//
//  Metal3Commands.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

#if !targetEnvironment(simulator)
import Metal

nonisolated final class Metal3CommandBuffer {
  private let queue: any MTLCommandQueue
  private(set) var current: (any MTLCommandBuffer)?
  private var encoder: Metal3ComputeEncoder?

  init(queue: any MTLCommandQueue) {
    self.queue = queue
  }

  func begin() {
    encoder?.endEncoding()
    encoder = nil
    current = queue.makeCommandBuffer()
  }

  func makeComputeEncoder() -> Metal3ComputeEncoder? {
    guard let current else { return nil }
    let encoder = Metal3ComputeEncoder(commandBuffer: current)
    self.encoder = encoder
    return encoder
  }

  func commit(signaling event: any MTLSharedEvent, value: UInt64,
              presenting drawable: (any MTLDrawable)? = nil,
              completion: (@Sendable ((any Error)?) -> Void)? = nil) {
    encoder?.endEncoding()
    encoder = nil
    let recorded = current
    current = nil
    guard let commandBuffer = recorded ?? queue.makeCommandBuffer() else { return }
    if let drawable {
      commandBuffer.present(drawable)
    }
    commandBuffer.encodeSignalEvent(event, value: value)
    if let completion {
      commandBuffer.addCompletedHandler { completion($0.error) }
    }
    commandBuffer.commit()
  }
}

nonisolated final class Metal3ComputeEncoder {
  private enum Pass {
    case idle
    case compute(any MTLComputeCommandEncoder)
    case blit(any MTLBlitCommandEncoder)
  }

  private let commandBuffer: any MTLCommandBuffer
  private var pass = Pass.idle
  private var pipeline: (any MTLComputePipelineState)?
  private var table: Metal3ArgumentTable?
  private var hasEnded = false

  init(commandBuffer: any MTLCommandBuffer) {
    self.commandBuffer = commandBuffer
  }

  func setComputePipelineState(_ pipeline: any MTLComputePipelineState) {
    self.pipeline = pipeline
    if case .compute(let encoder) = pass { encoder.setComputePipelineState(pipeline) }
  }

  func setArgumentTable(_ table: Metal3ArgumentTable) {
    self.table = table
    table.rebindAll()
  }

  func dispatchThreads(threadsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) {
    computeEncoder()?.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
  }

  func dispatchThreadgroups(threadgroupsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) {
    computeEncoder()?.dispatchThreadgroups(threadgroupsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
  }

  func copy(sourceTexture: any MTLTexture, sourceSlice: Int, sourceLevel: Int,
            sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            destinationTexture: any MTLTexture, destinationSlice: Int, destinationLevel: Int,
            destinationOrigin: MTLOrigin) {
    blitEncoder()?.copy(from: sourceTexture, sourceSlice: sourceSlice, sourceLevel: sourceLevel,
                        sourceOrigin: sourceOrigin, sourceSize: sourceSize,
                        to: destinationTexture, destinationSlice: destinationSlice,
                        destinationLevel: destinationLevel, destinationOrigin: destinationOrigin)
  }

  func copy(sourceBuffer: any MTLBuffer, sourceOffset: Int,
            destinationBuffer: any MTLBuffer, destinationOffset: Int, size: Int) {
    blitEncoder()?.copy(from: sourceBuffer, sourceOffset: sourceOffset,
                        to: destinationBuffer, destinationOffset: destinationOffset, size: size)
  }

  func endEncoding() {
    endPass()
    hasEnded = true
    table = nil
  }

  private func endPass() {
    switch pass {
    case .idle: break
    case .compute(let encoder): encoder.endEncoding()
    case .blit(let encoder): encoder.endEncoding()
    }
    pass = .idle
  }

  private func computeEncoder() -> (any MTLComputeCommandEncoder)? {
    if case .compute(let encoder) = pass {
      table?.apply(to: encoder)
      return encoder
    }
    endPass()
    guard !hasEnded, let encoder = commandBuffer.makeComputeCommandEncoder() else { return nil }
    if let pipeline { encoder.setComputePipelineState(pipeline) }
    table?.rebindAll()
    table?.apply(to: encoder)
    pass = .compute(encoder)
    return encoder
  }

  private func blitEncoder() -> (any MTLBlitCommandEncoder)? {
    if case .blit(let encoder) = pass { return encoder }
    endPass()
    guard !hasEnded, let encoder = commandBuffer.makeBlitCommandEncoder() else { return nil }
    pass = .blit(encoder)
    return encoder
  }
}

nonisolated final class Metal3ArgumentTable {
  private struct TextureBinding {
    weak var texture: (any MTLTexture)?
  }

  private struct BufferBinding {
    weak var buffer: (any MTLBuffer)?
    var offset: Int
  }

  private var textures: [TextureBinding?]
  private var buffers: [BufferBinding?]
  private var pendingTextures = [Int]()
  private var pendingBuffers = [Int]()

  init(maxTextureBindCount: Int, maxBufferBindCount: Int) {
    textures = Array(repeating: nil, count: maxTextureBindCount)
    buffers = Array(repeating: nil, count: maxBufferBindCount)
  }

  func setTexture(_ texture: any MTLTexture, index: Int) {
    textures[index] = TextureBinding(texture: texture)
    if !pendingTextures.contains(index) { pendingTextures.append(index) }
  }

  func setAddress(_ address: GPUBufferAddress, index: Int) {
    buffers[index] = BufferBinding(buffer: address.buffer, offset: address.offset)
    if !pendingBuffers.contains(index) { pendingBuffers.append(index) }
  }

  func rebindAll() {
    pendingTextures = textures.indices.filter { textures[$0]?.texture != nil }
    pendingBuffers = buffers.indices.filter { buffers[$0]?.buffer != nil }
  }

  func apply(to encoder: any MTLComputeCommandEncoder) {
    for index in pendingTextures {
      encoder.setTexture(textures[index]?.texture, index: index)
    }
    for index in pendingBuffers {
      guard let binding = buffers[index], let buffer = binding.buffer else { continue }
      encoder.setBuffer(buffer, offset: binding.offset, index: index)
    }
    pendingTextures.removeAll(keepingCapacity: true)
    pendingBuffers.removeAll(keepingCapacity: true)
  }
}

#endif
