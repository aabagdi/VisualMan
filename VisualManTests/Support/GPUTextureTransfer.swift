//
//  GPUTextureTransfer.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import Testing
@testable import VisualMan

@MainActor
struct GPUTextureTransfer<Renderer: MetalVisualizerRenderer> {
  let renderer: Renderer

  static func waitForFrames(of renderer: Renderer) throws {
    let target = renderer.frameNumber
    if renderer.sharedEvent.signaledValue < target {
      renderer.sharedEvent.wait(untilSignaledValue: target, timeoutMS: 5000)
    }
    try #require(renderer.sharedEvent.signaledValue >= target)
  }

  static func waitForFreeSlot(of renderer: Renderer) throws {
    let next = renderer.frameNumber + 1
    guard next > Renderer.maxFramesInFlight else { return }
    let target = next - Renderer.maxFramesInFlight
    if renderer.sharedEvent.signaledValue < target {
      renderer.sharedEvent.wait(untilSignaledValue: target, timeoutMS: 5000)
    }
    try #require(renderer.sharedEvent.signaledValue >= target)
  }

  static func beginFrame(of renderer: Renderer) throws -> GPUComputeEncoder {
    try waitForFreeSlot(of: renderer)
    return try #require(renderer.beginFrame())
  }

  private func transfer(using staging: any MTLAllocation, _ encode: (GPUComputeEncoder) -> Void) throws {
    renderer.residencySet.addAllocation(staging)
    renderer.residencySet.commit()
    defer {
      renderer.residencySet.removeAllocation(staging)
      renderer.residencySet.commit()
    }
    try Self.waitForFrames(of: renderer)
    let encoder = try Self.beginFrame(of: renderer)
    encoder.barrier(afterQueueStages: [.dispatch, .fragment, .blit], beforeStages: .blit)
    encode(encoder)
    encoder.barrier(afterStages: .blit, beforeQueueStages: [.dispatch, .fragment, .blit])
    encoder.endEncoding()
    renderer.commandBuffer.endCommandBuffer()
    renderer.commandQueue.commit(renderer.commandBuffer, signaling: renderer.sharedEvent,
                                 value: renderer.frameNumber)
    try Self.waitForFrames(of: renderer)
  }

  private func stagingTexture(like texture: MTLTexture) throws -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: texture.pixelFormat,
                                                              width: texture.width, height: texture.height,
                                                              mipmapped: false)
    descriptor.usage = .shaderRead
    descriptor.storageMode = .shared
    return try #require(renderer.device.makeTexture(descriptor: descriptor))
  }

  func bytes(of texture: MTLTexture, slice: Int = 0) throws -> (data: [UInt8], bytesPerRow: Int) {
    let bytesPerPixel = try #require(Self.bytesPerPixel(texture.pixelFormat))
    let bytesPerRow = texture.width * bytesPerPixel
    let size = MTLSize(width: texture.width, height: texture.height, depth: 1)
    let staging = try stagingTexture(like: texture)
    try transfer(using: staging) {
      $0.copy(sourceTexture: texture, sourceSlice: slice, sourceLevel: 0, sourceOrigin: MTLOrigin(),
              sourceSize: size, destinationTexture: staging, destinationSlice: 0, destinationLevel: 0,
              destinationOrigin: MTLOrigin())
    }
    var data = [UInt8](repeating: 0, count: bytesPerRow * texture.height)
    staging.getBytes(&data, bytesPerRow: bytesPerRow,
                     from: MTLRegion(origin: MTLOrigin(), size: size), mipmapLevel: 0)
    return (data, bytesPerRow)
  }

  func floats(of texture: MTLTexture, slice: Int = 0) throws -> [Float] {
    let raw = try bytes(of: texture, slice: slice).data
    switch texture.pixelFormat {
    case .r32Float, .rg32Float, .rgba32Float:
      return raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    case .r16Float, .rg16Float, .rgba16Float:
      return raw.withUnsafeBytes { $0.bindMemory(to: Float16.self).map(Float.init) }
    case .r8Unorm, .rg8Unorm, .rgba8Unorm, .bgra8Unorm, .rgba8Unorm_srgb, .bgra8Unorm_srgb:
      return raw.map { Float($0) / 255 }
    case .r16Unorm, .rg16Unorm, .rgba16Unorm:
      return raw.withUnsafeBytes { $0.bindMemory(to: UInt16.self).map { Float($0) / 65535 } }
    default:
      Issue.record("Unsupported readback format \(texture.pixelFormat.rawValue)")
      return []
    }
  }

  func floats(of buffer: MTLBuffer, count: Int) throws -> [Float] {
    let length = count * MemoryLayout<Float>.stride
    let staging = try #require(renderer.device.makeBuffer(length: length, options: .storageModeShared))
    try transfer(using: staging) {
      $0.copy(sourceBuffer: buffer, sourceOffset: 0, destinationBuffer: staging, destinationOffset: 0,
              size: length)
    }
    let pointer = staging.contents().bindMemory(to: Float.self, capacity: count)
    return Array(UnsafeBufferPointer(start: pointer, count: count))
  }

  func upload(_ values: [Float], to texture: MTLTexture) throws {
    var raw: [UInt8]
    switch texture.pixelFormat {
    case .r32Float, .rg32Float, .rgba32Float:
      raw = values.withUnsafeBytes { Array($0) }
    case .r16Float, .rg16Float, .rgba16Float:
      raw = values.map(Float16.init).withUnsafeBytes { Array($0) }
    default:
      Issue.record("Unsupported upload format \(texture.pixelFormat.rawValue)")
      return
    }
    let bytesPerRow = try #require(Self.bytesPerPixel(texture.pixelFormat)) * texture.width
    try #require(raw.count == bytesPerRow * texture.height)
    let size = MTLSize(width: texture.width, height: texture.height, depth: 1)
    let staging = try stagingTexture(like: texture)
    staging.replace(region: MTLRegion(origin: MTLOrigin(), size: size), mipmapLevel: 0,
                    withBytes: &raw, bytesPerRow: bytesPerRow)
    try transfer(using: staging) {
      $0.copy(sourceTexture: staging, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
              sourceSize: size, destinationTexture: texture, destinationSlice: 0, destinationLevel: 0,
              destinationOrigin: MTLOrigin())
    }
  }

  static func bytesPerPixel(_ format: MTLPixelFormat) -> Int? {
    switch format {
    case .r8Unorm: 1
    case .rg8Unorm, .r16Float, .r16Unorm: 2
    case .rgba8Unorm, .bgra8Unorm, .rgba8Unorm_srgb, .bgra8Unorm_srgb, .r32Float, .rg16Float, .rg16Unorm,
         .rgb10a2Unorm, .bgr10a2Unorm, .rg11b10Float: 4
    case .rgba16Float, .rg32Float, .rgba16Unorm: 8
    case .rgba32Float: 16
    default: nil
    }
  }
}

func channel(_ values: [Float], _ index: Int, of count: Int) -> [Float] {
  stride(from: index, to: values.count, by: count).map { values[$0] }
}

func mean(_ values: [Float]) -> Float {
  values.isEmpty ? 0 : values.reduce(0, +) / Float(values.count)
}

#endif
