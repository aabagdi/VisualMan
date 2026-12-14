//
//  RecordingFrameEncoder.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

#if !targetEnvironment(simulator)
import CoreVideo
import IOSurface
import Metal
import os

nonisolated struct RecordingSourceKind: Hashable {
  var isLinear: Bool
  var isDisplayP3: Bool

  init(texture: any MTLTexture, colorSpace: CGColorSpace?) {
    switch texture.pixelFormat {
    case .rgba16Float, .rgba32Float, .rg11b10Float, .rgb9e5Float, .bgra8Unorm_srgb, .rgba8Unorm_srgb:
      isLinear = true
    default:
      isLinear = false
    }
    let p3Names = [CGColorSpace.displayP3, CGColorSpace.extendedLinearDisplayP3, CGColorSpace.linearDisplayP3,
                   CGColorSpace.extendedDisplayP3]
    isDisplayP3 = colorSpace?.name.map { name in p3Names.contains(name) } ?? false
  }

  static let encodedSRGB = RecordingSourceKind(isLinear: false, isDisplayP3: false)

  private init(isLinear: Bool, isDisplayP3: Bool) {
    self.isLinear = isLinear
    self.isDisplayP3 = isDisplayP3
  }
}

nonisolated struct RecordingPlanes {
  let luma: any MTLTexture
  let chroma: any MTLTexture
}

@MainActor
final class RecordingFrameEncoder {
  private struct Pipelines {
    let luma: any MTLRenderPipelineState
    let chroma: any MTLRenderPipelineState
  }

  private static let maxCachedSurfaces = 32

  let device: any MTLDevice
  let isHDR: Bool
  let residencySet: GPUResidencySet
  private let library: any MTLLibrary
  private let compiler: GPUPipelineCompiler
  private var pipelines: [RecordingSourceKind: Pipelines] = [:]
  private var surfaceTextures: [IOSurfaceID: [any MTLTexture]] = [:]

  init?(device: any MTLDevice, isHDR: Bool) {
    guard let library = device.makeDefaultLibrary(),
          let compiler = GPUPipelineCompiler(device: device),
          let residencySet = GPUResidencySet(device: device, initialCapacity: 16) else { return nil }
    self.device = device
    self.isHDR = isHDR
    self.library = library
    self.compiler = compiler
    self.residencySet = residencySet
  }

  func planes(of pixelBuffer: CVPixelBuffer) -> RecordingPlanes? {
    let textures = textures(of: pixelBuffer, formats: isHDR ? [.r16Unorm, .rg16Unorm] : [.r8Unorm, .rg8Unorm])
    guard let textures, textures.count == 2 else { return nil }
    return RecordingPlanes(luma: textures[0], chroma: textures[1])
  }

  func bgraTexture(of pixelBuffer: CVPixelBuffer) -> (any MTLTexture)? {
    textures(of: pixelBuffer, formats: [.bgra8Unorm])?.first
  }

  func encode(into commandBuffer: GPUCommandBuffer, source: any MTLTexture, kind: RecordingSourceKind,
              planes: RecordingPlanes, table: GPUArgumentTable?, after stages: MTLStages = .dispatch) -> Bool {
    guard let pipelines = pipelines(for: kind) else { return false }
    commandBuffer.useResidencySet(residencySet)
    return encodePass(into: commandBuffer, pipeline: pipelines.luma, target: planes.luma, source: source,
                      table: table, after: stages)
      && encodePass(into: commandBuffer, pipeline: pipelines.chroma, target: planes.chroma, source: source,
                    table: table, after: stages)
  }

  func makeResident(_ allocation: any MTLAllocation) {
    residencySet.addAllocation(allocation)
    residencySet.commit()
  }

  private func encodePass(into commandBuffer: GPUCommandBuffer, pipeline: any MTLRenderPipelineState,
                          target: any MTLTexture, source: any MTLTexture, table: GPUArgumentTable?,
                          after stages: MTLStages) -> Bool {
    switch (commandBuffer, table) {
    case (.metal4(let commandBuffer), .metal4(let table)?):
      let descriptor = MTL4RenderPassDescriptor()
      configure(descriptor.colorAttachments[0], target: target)
      guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
      encoder.barrier(afterQueueStages: stages, beforeStages: .fragment)
      encoder.setRenderPipelineState(pipeline)
      table.setTexture(source.gpuResourceID, index: 0)
      encoder.setArgumentTable(table, stages: .fragment)
      encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
      encoder.endEncoding()
    case (.metal3(let commandBuffer), _):
      let descriptor = MTLRenderPassDescriptor()
      configure(descriptor.colorAttachments[0], target: target)
      guard let encoder = commandBuffer.current?.makeRenderCommandEncoder(descriptor: descriptor) else {
        return false
      }
      encoder.setRenderPipelineState(pipeline)
      encoder.setFragmentTexture(source, index: 0)
      encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      encoder.endEncoding()
    default:
      assertionFailure("Recording argument table does not belong to the command buffer's backend")
      return false
    }
    return true
  }

  private func configure(_ attachment: MTLRenderPassColorAttachmentDescriptor, target: any MTLTexture) {
    attachment.texture = target
    attachment.loadAction = .dontCare
    attachment.storeAction = .store
  }

  private func pipelines(for kind: RecordingSourceKind) -> Pipelines? {
    if let cached = pipelines[kind] { return cached }
    let constants = MTLFunctionConstantValues()
    var hdr = isHDR
    var linear = kind.isLinear
    var isDisplayP3 = kind.isDisplayP3
    constants.setConstantValue(&hdr, type: .bool, index: 0)
    constants.setConstantValue(&linear, type: .bool, index: 1)
    constants.setConstantValue(&isDisplayP3, type: .bool, index: 2)
    do {
      let made = Pipelines(
        luma: try compiler.makeRenderPipelineState(vertex: "recordVertex", fragment: "recordLumaFragment",
                                                   library: library,
                                                   pixelFormat: isHDR ? .r16Unorm : .r8Unorm,
                                                   fragmentConstants: constants),
        chroma: try compiler.makeRenderPipelineState(vertex: "recordVertex", fragment: "recordChromaFragment",
                                                     library: library,
                                                     pixelFormat: isHDR ? .rg16Unorm : .rg8Unorm,
                                                     fragmentConstants: constants))
      pipelines[kind] = made
      return made
    } catch {
      recordingLogger.error("Failed to create recording pipelines: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  private func textures(of pixelBuffer: CVPixelBuffer, formats: [MTLPixelFormat]) -> [any MTLTexture]? {
    guard let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return nil }
    let id = IOSurfaceGetID(surface)
    if let cached = surfaceTextures[id] { return cached }
    if surfaceTextures.count >= Self.maxCachedSurfaces {
      recordingLogger.warning("Recording surface cache passed \(Self.maxCachedSurfaces) surfaces; clearing it")
      for texture in surfaceTextures.values.joined() {
        residencySet.removeAllocation(texture)
      }
      surfaceTextures.removeAll()
    }

    let isPlanar = CVPixelBufferIsPlanar(pixelBuffer)
    var textures = [any MTLTexture]()
    for (plane, format) in formats.enumerated() {
      let width = isPlanar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, plane) : CVPixelBufferGetWidth(pixelBuffer)
      let height = isPlanar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, plane) : CVPixelBufferGetHeight(pixelBuffer)
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height,
                                                                mipmapped: false)
      descriptor.usage = [.renderTarget, .shaderRead]
      descriptor.storageMode = .shared
      guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: plane) else {
        recordingLogger.error("Failed to wrap recording surface plane \(plane) as \(format.rawValue)")
        return nil
      }
      textures.append(texture)
    }
    for texture in textures {
      residencySet.addAllocation(texture)
    }
    residencySet.commit()
    surfaceTextures[id] = textures
    return textures
  }
}

#endif
