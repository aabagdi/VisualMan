//
//  GPUCommandQueue.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

#if !targetEnvironment(simulator)
import Metal

nonisolated enum GPUCommandQueue {
  case metal4(any MTL4CommandQueue)
  case metal3(any MTLCommandQueue)

  init?(device: any MTLDevice) {
    switch GPUBackend(device: device) {
    case .metal4:
      guard let queue = device.makeMTL4CommandQueue() else { return nil }
      self = .metal4(queue)
    case .metal3:
      guard let queue = device.makeCommandQueue() else { return nil }
      self = .metal3(queue)
    case nil:
      return nil
    }
  }

  func makeCommandBuffer(device: any MTLDevice) -> GPUCommandBuffer? {
    switch self {
    case .metal4:
      return device.makeCommandBuffer().map(GPUCommandBuffer.metal4)
    case .metal3(let queue):
      return .metal3(Metal3CommandBuffer(queue: queue))
    }
  }

  var presentsWithCommandBuffer: Bool {
    if case .metal3 = self { return true }
    return false
  }

  func addResidencySet(_ set: GPUResidencySet) {
    if case .metal4(let queue) = self, case .metal4(let set) = set {
      queue.addResidencySet(set)
    }
  }

  func commit(_ commandBuffer: GPUCommandBuffer, signaling event: any MTLSharedEvent, value: UInt64) {
    switch (self, commandBuffer) {
    case (.metal4(let queue), .metal4(let commandBuffer)):
      queue.commit([commandBuffer])
      queue.signalEvent(event, value: value)
    case (.metal3, .metal3(let commandBuffer)):
      commandBuffer.commit(signaling: event, value: value)
    default:
      assertionFailure("Command buffer does not belong to this queue's backend")
    }
  }
}

nonisolated enum GPUCommandBuffer {
  case metal4(any MTL4CommandBuffer)
  case metal3(Metal3CommandBuffer)

  func beginCommandBuffer(allocator: GPUCommandAllocator) {
    switch (self, allocator) {
    case (.metal4(let commandBuffer), .metal4(let allocator)):
      commandBuffer.beginCommandBuffer(allocator: allocator)
    case (.metal3(let commandBuffer), _):
      commandBuffer.begin()
    default:
      assertionFailure("Allocator does not belong to this command buffer's backend")
    }
  }

  func useResidencySet(_ set: GPUResidencySet) {
    if case .metal4(let commandBuffer) = self, case .metal4(let set) = set {
      commandBuffer.useResidencySet(set)
    }
  }

  func makeComputeCommandEncoder() -> GPUComputeEncoder? {
    switch self {
    case .metal4(let commandBuffer):
      return commandBuffer.makeComputeCommandEncoder().map(GPUComputeEncoder.metal4)
    case .metal3(let commandBuffer):
      return commandBuffer.makeComputeEncoder().map(GPUComputeEncoder.metal3)
    }
  }

  func endCommandBuffer() {
    if case .metal4(let commandBuffer) = self { commandBuffer.endCommandBuffer() }
  }
}

#endif
