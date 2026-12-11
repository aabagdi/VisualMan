//
//  GPUPipelineCompiler.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/30/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal

nonisolated struct GPUMissingFunctionError: LocalizedError {
  let name: String

  var errorDescription: String? {
    "The Metal library has no function named '\(name)'"
  }
}

nonisolated enum GPUPipelineCompiler {
  case metal4(any MTL4Compiler)
  case metal3(any MTLDevice)

  init?(device: any MTLDevice) {
    switch GPUBackend(device: device) {
    case .metal4:
      guard let compiler = try? device.makeCompiler(descriptor: MTL4CompilerDescriptor()) else { return nil }
      self = .metal4(compiler)
    case .metal3:
      self = .metal3(device)
    case nil:
      return nil
    }
  }

  func makeComputePipelineState(name: String,
                                library: any MTLLibrary,
                                constants: MTLFunctionConstantValues? = nil) throws -> any MTLComputePipelineState {
    switch self {
    case .metal4(let compiler):
      let descriptor = MTL4ComputePipelineDescriptor()
      let function = Self.functionDescriptor(name, library: library)
      if let constants {
        let specialized = MTL4SpecializedFunctionDescriptor()
        specialized.functionDescriptor = function
        specialized.constantValues = constants
        descriptor.computeFunctionDescriptor = specialized
      } else {
        descriptor.computeFunctionDescriptor = function
      }
      return try compiler.makeComputePipelineState(descriptor: descriptor)
    case .metal3(let device):
      let function = if let constants {
        try library.makeFunction(name: name, constantValues: constants)
      } else {
        try Self.function(name, library: library)
      }
      return try device.makeComputePipelineState(function: function)
    }
  }

  func makeRenderPipelineState(vertex: String, fragment: String, library: any MTLLibrary,
                               pixelFormat: MTLPixelFormat,
                               fragmentConstants: MTLFunctionConstantValues? = nil,
                               fragmentLinkedFunctions: [String] = []) throws
  -> any MTLRenderPipelineState {
    switch self {
    case .metal4(let compiler):
      let descriptor = MTL4RenderPipelineDescriptor()
      descriptor.vertexFunctionDescriptor = Self.functionDescriptor(vertex, library: library)
      let fragmentFunction = Self.functionDescriptor(fragment, library: library)
      if let fragmentConstants {
        let specialized = MTL4SpecializedFunctionDescriptor()
        specialized.functionDescriptor = fragmentFunction
        specialized.constantValues = fragmentConstants
        descriptor.fragmentFunctionDescriptor = specialized
      } else {
        descriptor.fragmentFunctionDescriptor = fragmentFunction
      }
      if !fragmentLinkedFunctions.isEmpty {
        let linking = MTL4StaticLinkingDescriptor()
        linking.functionDescriptors = fragmentLinkedFunctions.map { Self.functionDescriptor($0, library: library) }
        descriptor.fragmentStaticLinkingDescriptor = linking
      }
      descriptor.colorAttachments[0].pixelFormat = pixelFormat
      return try compiler.makeRenderPipelineState(descriptor: descriptor)
    case .metal3(let device):
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = try Self.function(vertex, library: library)
      descriptor.fragmentFunction = if let fragmentConstants {
        try library.makeFunction(name: fragment, constantValues: fragmentConstants)
      } else {
        try Self.function(fragment, library: library)
      }
      if !fragmentLinkedFunctions.isEmpty {
        let linked = MTLLinkedFunctions()
        linked.functions = try fragmentLinkedFunctions.map { try Self.function($0, library: library) }
        descriptor.fragmentLinkedFunctions = linked
      }
      descriptor.colorAttachments[0].pixelFormat = pixelFormat
      return try device.makeRenderPipelineState(descriptor: descriptor)
    }
  }

  private static func functionDescriptor(_ name: String, library: any MTLLibrary) -> MTL4LibraryFunctionDescriptor {
    let descriptor = MTL4LibraryFunctionDescriptor()
    descriptor.name = name
    descriptor.library = library
    return descriptor
  }

  private static func function(_ name: String, library: any MTLLibrary) throws -> any MTLFunction {
    guard let function = library.makeFunction(name: name) else {
      throw GPUMissingFunctionError(name: name)
    }
    return function
  }
}

#endif
