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
struct GPUTextureTransfer {
  let device: MTLDevice
  let queue: MTLCommandQueue

  init(device: MTLDevice) throws {
    self.device = device
    queue = try #require(device.makeCommandQueue())
  }

  static func waitForFrames<R: MetalVisualizerRenderer>(of renderer: R) throws {
    let target = renderer.frameNumber
    if renderer.sharedEvent.signaledValue < target {
      renderer.sharedEvent.wait(untilSignaledValue: target, timeoutMS: 5000)
    }
    try #require(renderer.sharedEvent.signaledValue >= target)
  }

  func bytes(of texture: MTLTexture, slice: Int = 0) throws -> (data: [UInt8], bytesPerRow: Int) {
    let bytesPerPixel = try #require(Self.bytesPerPixel(texture.pixelFormat))
    let bytesPerRow = texture.width * bytesPerPixel
    let length = bytesPerRow * texture.height
    let staging = try #require(device.makeBuffer(length: length, options: .storageModeShared))
    let commands = try #require(queue.makeCommandBuffer())
    let blit = try #require(commands.makeBlitCommandEncoder())
    blit.copy(from: texture, sourceSlice: slice, sourceLevel: 0, sourceOrigin: MTLOrigin(),
              sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
              to: staging, destinationOffset: 0, destinationBytesPerRow: bytesPerRow,
              destinationBytesPerImage: length)
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    try #require(commands.status == .completed)
    let pointer = staging.contents().bindMemory(to: UInt8.self, capacity: length)
    return (Array(UnsafeBufferPointer(start: pointer, count: length)), bytesPerRow)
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
    let staging = try #require(device.makeBuffer(length: length, options: .storageModeShared))
    let commands = try #require(queue.makeCommandBuffer())
    let blit = try #require(commands.makeBlitCommandEncoder())
    blit.copy(from: buffer, sourceOffset: 0, to: staging, destinationOffset: 0, size: length)
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    try #require(commands.status == .completed)
    let pointer = staging.contents().bindMemory(to: Float.self, capacity: count)
    return Array(UnsafeBufferPointer(start: pointer, count: count))
  }

  func upload(_ values: [Float], to texture: MTLTexture) throws {
    let raw: [UInt8]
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
    let staging = try #require(raw.withUnsafeBytes {
      device.makeBuffer(bytes: $0.baseAddress!, length: raw.count, options: .storageModeShared)
    })
    let commands = try #require(queue.makeCommandBuffer())
    let blit = try #require(commands.makeBlitCommandEncoder())
    blit.copy(from: staging, sourceOffset: 0, sourceBytesPerRow: bytesPerRow, sourceBytesPerImage: raw.count,
              sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
              to: texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    try #require(commands.status == .completed)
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
