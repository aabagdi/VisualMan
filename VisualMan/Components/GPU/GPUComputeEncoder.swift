//
//  GPUComputeEncoder.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

private nonisolated let encoderLogger = Logger(subsystem: "com.VisualMan", category: "GPUComputeEncoder")

nonisolated enum GPUComputeEncoder {
  case metal4(any MTL4ComputeCommandEncoder)
  case metal3(Metal3ComputeEncoder)

  func setComputePipelineState(_ pipeline: any MTLComputePipelineState) {
    switch self {
    case .metal4(let encoder): encoder.setComputePipelineState(pipeline)
    case .metal3(let encoder): encoder.setComputePipelineState(pipeline)
    }
  }

  func setArgumentTable(_ table: GPUArgumentTable) {
    switch (self, table) {
    case (.metal4(let encoder), .metal4(let table)): encoder.setArgumentTable(table)
    case (.metal3(let encoder), .metal3(let table)): encoder.setArgumentTable(table)
    default: assertionFailure("Argument table does not belong to this encoder's backend")
    }
  }

  func dispatchThreads(threadsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) {
    switch self {
    case .metal4(let encoder):
      encoder.dispatchThreads(threadsPerGrid: threadsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
    case .metal3(let encoder):
      encoder.dispatchThreads(threadsPerGrid: threadsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
    }
  }

  func dispatchThreadgroups(threadgroupsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) {
    switch self {
    case .metal4(let encoder):
      encoder.dispatchThreadgroups(threadgroupsPerGrid: threadgroupsPerGrid,
                                   threadsPerThreadgroup: threadsPerThreadgroup)
    case .metal3(let encoder):
      encoder.dispatchThreadgroups(threadgroupsPerGrid: threadgroupsPerGrid,
                                   threadsPerThreadgroup: threadsPerThreadgroup)
    }
  }

  func barrier(afterEncoderStages: MTLStages, beforeEncoderStages: MTLStages) {
    if case .metal4(let encoder) = self {
      encoder.barrier(afterEncoderStages: afterEncoderStages, beforeEncoderStages: beforeEncoderStages)
    }
  }

  func barrier(afterQueueStages: MTLStages, beforeStages: MTLStages) {
    if case .metal4(let encoder) = self {
      encoder.barrier(afterQueueStages: afterQueueStages, beforeStages: beforeStages)
    }
  }

  func barrier(afterStages: MTLStages, beforeQueueStages: MTLStages) {
    if case .metal4(let encoder) = self {
      encoder.barrier(afterStages: afterStages, beforeQueueStages: beforeQueueStages)
    }
  }

  func copy(sourceTexture: any MTLTexture, sourceSlice: Int, sourceLevel: Int,
            sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            destinationTexture: any MTLTexture, destinationSlice: Int, destinationLevel: Int,
            destinationOrigin: MTLOrigin) {
    switch self {
    case .metal4(let encoder):
      encoder.copy(sourceTexture: sourceTexture, sourceSlice: sourceSlice, sourceLevel: sourceLevel,
                   sourceOrigin: sourceOrigin, sourceSize: sourceSize,
                   destinationTexture: destinationTexture, destinationSlice: destinationSlice,
                   destinationLevel: destinationLevel, destinationOrigin: destinationOrigin)
    case .metal3(let encoder):
      encoder.copy(sourceTexture: sourceTexture, sourceSlice: sourceSlice, sourceLevel: sourceLevel,
                   sourceOrigin: sourceOrigin, sourceSize: sourceSize,
                   destinationTexture: destinationTexture, destinationSlice: destinationSlice,
                   destinationLevel: destinationLevel, destinationOrigin: destinationOrigin)
    }
  }

  func copy(sourceBuffer: any MTLBuffer, sourceOffset: Int,
            destinationBuffer: any MTLBuffer, destinationOffset: Int, size: Int) {
    switch self {
    case .metal4(let encoder):
      encoder.copy(sourceBuffer: sourceBuffer, sourceOffset: sourceOffset,
                   destinationBuffer: destinationBuffer, destinationOffset: destinationOffset, size: size)
    case .metal3(let encoder):
      encoder.copy(sourceBuffer: sourceBuffer, sourceOffset: sourceOffset,
                   destinationBuffer: destinationBuffer, destinationOffset: destinationOffset, size: size)
    }
  }

  func endEncoding() {
    switch self {
    case .metal4(let encoder): encoder.endEncoding()
    case .metal3(let encoder): encoder.endEncoding()
    }
  }
}

nonisolated enum GPUArgumentTable {
  case metal4(any MTL4ArgumentTable)
  case metal3(Metal3ArgumentTable)

  init?(device: any MTLDevice, maxTextureBindCount: Int, maxBufferBindCount: Int) {
    switch GPUBackend(device: device) {
    case .metal4:
      let descriptor = MTL4ArgumentTableDescriptor()
      descriptor.maxTextureBindCount = maxTextureBindCount
      descriptor.maxBufferBindCount = maxBufferBindCount
      do {
        self = .metal4(try device.makeArgumentTable(descriptor: descriptor))
      } catch {
        encoderLogger.error("Failed to create argument table: \(error.localizedDescription, privacy: .public)")
        return nil
      }
    case .metal3:
      self = .metal3(Metal3ArgumentTable(maxTextureBindCount: maxTextureBindCount,
                                         maxBufferBindCount: maxBufferBindCount))
    case nil:
      return nil
    }
  }

  static func makeTables(device: any MTLDevice, count: Int,
                         maxTextureBindCount: Int, maxBufferBindCount: Int) -> [GPUArgumentTable]? {
    var tables = [GPUArgumentTable]()
    for _ in 0..<count {
      guard let table = GPUArgumentTable(device: device, maxTextureBindCount: maxTextureBindCount,
                                         maxBufferBindCount: maxBufferBindCount) else { return nil }
      tables.append(table)
    }
    return tables
  }

  func setTexture(_ texture: any MTLTexture, index: Int) {
    switch self {
    case .metal4(let table): table.setTexture(texture.gpuResourceID, index: index)
    case .metal3(let table): table.setTexture(texture, index: index)
    }
  }

  func setAddress(_ address: GPUBufferAddress, index: Int) {
    switch self {
    case .metal4(let table):
      table.setAddress(address.buffer.gpuAddress + MTLGPUAddress(address.offset), index: index)
    case .metal3(let table):
      table.setAddress(address, index: index)
    }
  }

  func setBuffer(_ buffer: any MTLBuffer, index: Int) {
    setAddress(GPUBufferAddress(buffer), index: index)
  }
}

#endif
