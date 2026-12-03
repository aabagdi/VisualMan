//
//  GPUBackend.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal

nonisolated enum GPUBackend: Sendable {
  case metal4
  case metal3

  static let forceMetal3Key = "VisualizerForceMetal3"
  private static let forcesMetal3 = UserDefaults.standard.bool(forKey: forceMetal3Key)

  init?(device: any MTLDevice) {
    if device.supportsFamily(.metal4), !Self.forcesMetal3 {
      self = .metal4
    } else if device.supportsFamily(.apple6) {
      self = .metal3
    } else {
      return nil
    }
  }
}

nonisolated struct GPUShaderFeatures: Sendable {
  static let forceFallbacksKey = "VisualizerForceShaderFallbacks"
  private static let forcesFallbacks = UserDefaults.standard.bool(forKey: forceFallbacksKey)

  static let filtersFloat32Index = 0

  let filtersFloat32: Bool
  let readWritesRG16Float: Bool

  init(device: any MTLDevice) {
    filtersFloat32 = device.supports32BitFloatFiltering && !Self.forcesFallbacks
    readWritesRG16Float = device.supportsFamily(.apple9) && !Self.forcesFallbacks
  }

  var constantValues: MTLFunctionConstantValues {
    let values = MTLFunctionConstantValues()
    var filters = filtersFloat32
    values.setConstantValue(&filters, type: .bool, index: Self.filtersFloat32Index)
    return values
  }
}

nonisolated struct GPUBufferAddress {
  let buffer: any MTLBuffer
  let offset: Int

  init(_ buffer: any MTLBuffer, offset: Int = 0) {
    self.buffer = buffer
    self.offset = offset
  }

  static func + (address: GPUBufferAddress, bytes: Int) -> GPUBufferAddress {
    GPUBufferAddress(address.buffer, offset: address.offset + bytes)
  }
}

nonisolated enum GPUCommandAllocator {
  case metal4(any MTL4CommandAllocator)
  case metal3

  init?(device: any MTLDevice) {
    switch GPUBackend(device: device) {
    case .metal4:
      guard let allocator = device.makeCommandAllocator() else { return nil }
      self = .metal4(allocator)
    case .metal3:
      self = .metal3
    case nil:
      return nil
    }
  }

  func reset() {
    if case .metal4(let allocator) = self { allocator.reset() }
  }
}

nonisolated enum GPUResidencySet {
  case metal4(any MTLResidencySet)
  case metal3

  init?(device: any MTLDevice, initialCapacity: Int) {
    switch GPUBackend(device: device) {
    case .metal4:
      let descriptor = MTLResidencySetDescriptor()
      descriptor.initialCapacity = initialCapacity
      guard let set = try? device.makeResidencySet(descriptor: descriptor) else { return nil }
      self = .metal4(set)
    case .metal3:
      self = .metal3
    case nil:
      return nil
    }
  }

  func addAllocation(_ allocation: any MTLAllocation) {
    if case .metal4(let set) = self { set.addAllocation(allocation) }
  }

  func removeAllocation(_ allocation: any MTLAllocation) {
    if case .metal4(let set) = self { set.removeAllocation(allocation) }
  }

  func commit() {
    if case .metal4(let set) = self { set.commit() }
  }
}

#endif
