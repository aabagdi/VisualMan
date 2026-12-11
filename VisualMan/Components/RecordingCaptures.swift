//
//  RecordingCaptures.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

#if !targetEnvironment(simulator)
import CoreVideo
import Metal
import QuartzCore
import UIKit
import os

@MainActor
final class RecordingSubmitter {
  static let framesInFlight: UInt64 = 3

  private let queue: GPUCommandQueue
  let commandBuffer: GPUCommandBuffer
  private let allocators: [GPUCommandAllocator]
  private let event: any MTLSharedEvent
  private var submitted: UInt64 = 0

  init?(device: any MTLDevice) {
    guard let queue = GPUCommandQueue(device: device),
          let commandBuffer = queue.makeCommandBuffer(device: device),
          let event = device.makeSharedEvent() else { return nil }
    let allocators = (0..<Self.framesInFlight).compactMap { _ in GPUCommandAllocator(device: device) }
    guard allocators.count == Int(Self.framesInFlight) else { return nil }
    self.queue = queue
    self.commandBuffer = commandBuffer
    self.allocators = allocators
    self.event = event
  }

  var nextSlot: Int? {
    let next = submitted + 1
    if next > Self.framesInFlight, event.signaledValue < next - Self.framesInFlight { return nil }
    return Int(next % Self.framesInFlight)
  }

  func submit(slot: Int, waitingFor wait: (event: any MTLSharedEvent, value: UInt64)? = nil,
              encode: (GPUCommandBuffer) -> RecordedVideoFrame?, retaining held: AnyObject? = nil) {
    submitted += 1
    allocators[slot].reset()
    commandBuffer.beginCommandBuffer(allocator: allocators[slot])
    if let wait, case .metal3(let commandBuffer) = commandBuffer {
      commandBuffer.current?.encodeWaitForEvent(wait.event, value: wait.value)
    }
    let frame = encode(commandBuffer)
    commandBuffer.endCommandBuffer()
    nonisolated(unsafe) let held = held
    let completion: @Sendable ((any Error)?) -> Void = { error in
      withExtendedLifetime(held) {}
      if let error {
        recordingLogger.error("Recording pass failed: \(error.localizedDescription, privacy: .public)")
        return
      }
      frame?.deliver()
    }
    switch (queue, commandBuffer) {
    case (.metal4(let queue), .metal4(let commandBuffer)):
      let options = MTL4CommitOptions()
      options.addFeedbackHandler { @Sendable feedback in
        completion(feedback.error)
      }
      if let wait { queue.waitForEvent(wait.event, value: wait.value) }
      queue.commit([commandBuffer], options: options)
      queue.signalEvent(event, value: submitted)
    case (.metal3, .metal3(let commandBuffer)):
      commandBuffer.commit(signaling: event, value: submitted, completion: completion)
    default:
      assertionFailure("Recording command buffer does not belong to the queue's backend")
    }
  }
}

nonisolated struct RecordingShaderPayload {
  static let colorCapacity = 4
  static let dataCapacity = 544

  var colors: [SIMD4<Float>] = []
  var data: [Float] = []
}

nonisolated enum RecordingShader: Hashable {
  case stitchable(StitchableShader)
  case bars
  case oscilloscope

  var functionConstant: Int32 {
    switch self {
    case .stitchable(let shader): Int32(StitchableShader.allCases.firstIndex(of: shader) ?? 0)
    case .bars: Int32(StitchableShader.allCases.count)
    case .oscilloscope: Int32(StitchableShader.allCases.count + 1)
    }
  }

  var linkedFunctions: [String] {
    switch self {
    case .stitchable(let shader): [shader.rawValue]
    case .bars, .oscilloscope: []
    }
  }

  var renderScale: Double {
    switch self {
    case .stitchable(.fireworks): 0.5
    case .stitchable, .bars, .oscilloscope: 1
    }
  }

  var name: String {
    switch self {
    case .stitchable(let shader): shader.rawValue
    case .bars: "bars"
    case .oscilloscope: "oscilloscope"
    }
  }
}

@MainActor
final class RecordingShaderCapture {
  private static let headerCount = 3
  private static let paramsStride = 2304

  private let encoder: RecordingFrameEncoder
  private let submitter: RecordingSubmitter
  private let library: any MTLLibrary
  private let compiler: GPUPipelineCompiler
  private let width: Int
  private let height: Int
  private var targetSets: [Double: [any MTLTexture]] = [:]
  private let params: any MTLBuffer
  private let shaderTables: [GPUArgumentTable]
  private let recordTables: [GPUArgumentTable]
  private var pipelines: [RecordingShader: any MTLRenderPipelineState] = [:]
  private var unsupported: Set<RecordingShader> = []

  init?(encoder: RecordingFrameEncoder, width: Int, height: Int) {
    let device = encoder.device
    let count = Int(RecordingSubmitter.framesInFlight)
    guard let submitter = RecordingSubmitter(device: device),
          let library = device.makeDefaultLibrary(),
          let compiler = GPUPipelineCompiler(device: device),
          let params = device.makeBuffer(length: Self.paramsStride * count, options: .storageModeShared),
          let shaderTables = GPUArgumentTable.makeTables(device: device, count: count,
                                                         maxTextureBindCount: 1, maxBufferBindCount: 1),
          let recordTables = GPUArgumentTable.makeTables(device: device, count: count,
                                                         maxTextureBindCount: 1, maxBufferBindCount: 0) else {
      return nil
    }
    encoder.makeResident(params)
    self.encoder = encoder
    self.submitter = submitter
    self.library = library
    self.compiler = compiler
    self.width = width
    self.height = height
    self.params = params
    self.shaderTables = shaderTables
    self.recordTables = recordTables
  }

  func supports(_ shader: RecordingShader) -> Bool {
    !unsupported.contains(shader)
  }

  private func targets(scale: Double) -> [any MTLTexture]? {
    if let cached = targetSets[scale] { return cached }
    let count = Int(RecordingSubmitter.framesInFlight)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                              width: max(Int(Double(width) * scale), 1),
                                                              height: max(Int(Double(height) * scale), 1),
                                                              mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .private
    let targets = (0..<count).compactMap { _ in encoder.device.makeTexture(descriptor: descriptor) }
    guard targets.count == count else { return nil }
    targets.forEach { encoder.makeResident($0) }
    targetSets[scale] = targets
    return targets
  }

  func capture(_ shader: RecordingShader, audio: SmoothedAudio, payload: RecordingShaderPayload, viewSize: CGSize,
               writer: VisualizerVideoWriter, time: CFTimeInterval) {
    guard let pipeline = pipeline(for: shader), let targets = targets(scale: shader.renderScale),
          let slot = submitter.nextSlot,
          let pixelBuffer = writer.makePixelBuffer(), let planes = encoder.planes(of: pixelBuffer) else { return }
    let target = targets[slot]
    let offset = slot * Self.paramsStride
    let scale = Float(Double(target.width) / viewSize.width)
    var vectors: [SIMD4<Float>] = [
      SIMD4(audio.time, audio.bass, audio.mid, audio.high),
      SIMD4(audio.bandTime, 0),
      SIMD4(Float(viewSize.width), Float(viewSize.height), scale, 0),
    ]
    vectors += payload.colors.prefix(RecordingShaderPayload.colorCapacity)
    vectors += Array(repeating: .zero,
                     count: Self.headerCount + RecordingShaderPayload.colorCapacity - vectors.count)
    let destination = params.contents() + offset
    vectors.withUnsafeBytes { bytes in
      guard let base = bytes.baseAddress else { return }
      destination.copyMemory(from: base, byteCount: bytes.count)
    }
    let dataOffset = MemoryLayout<SIMD4<Float>>.stride * vectors.count
    let dataCount = min(payload.data.count, RecordingShaderPayload.dataCapacity)
    payload.data.withUnsafeBytes { bytes in
      guard let base = bytes.baseAddress, dataCount > 0 else { return }
      (destination + dataOffset).copyMemory(from: base, byteCount: dataCount * MemoryLayout<Float>.stride)
    }
    submitter.submit(slot: slot) { commandBuffer in
      guard encodeShader(into: commandBuffer, pipeline: pipeline, target: target, slot: slot, offset: offset),
            encoder.encode(into: commandBuffer, source: target, kind: .encodedSRGB, planes: planes,
                           table: recordTables[slot], after: .fragment) else { return nil }
      return RecordedVideoFrame(writer: writer, pixelBuffer: pixelBuffer, time: time)
    }
  }

  private func encodeShader(into commandBuffer: GPUCommandBuffer, pipeline: any MTLRenderPipelineState,
                            target: any MTLTexture, slot: Int, offset: Int) -> Bool {
    switch (commandBuffer, shaderTables[slot]) {
    case (.metal4(let commandBuffer), .metal4(let table)):
      let descriptor = MTL4RenderPassDescriptor()
      configure(descriptor.colorAttachments[0], target: target)
      guard let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
      renderEncoder.setRenderPipelineState(pipeline)
      table.setAddress(params.gpuAddress + UInt64(offset), index: 0)
      renderEncoder.setArgumentTable(table, stages: .fragment)
      renderEncoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
      renderEncoder.endEncoding()
    case (.metal3(let commandBuffer), _):
      let descriptor = MTLRenderPassDescriptor()
      configure(descriptor.colorAttachments[0], target: target)
      guard let renderEncoder = commandBuffer.current?.makeRenderCommandEncoder(descriptor: descriptor) else {
        return false
      }
      renderEncoder.setRenderPipelineState(pipeline)
      renderEncoder.setFragmentBuffer(params, offset: offset, index: 0)
      renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      renderEncoder.endEncoding()
    default:
      return false
    }
    return true
  }

  private func configure(_ attachment: MTLRenderPassColorAttachmentDescriptor, target: any MTLTexture) {
    attachment.texture = target
    attachment.loadAction = .dontCare
    attachment.storeAction = .store
  }

  private func pipeline(for shader: RecordingShader) -> (any MTLRenderPipelineState)? {
    if let cached = pipelines[shader] { return cached }
    let constants = MTLFunctionConstantValues()
    var functionConstant = shader.functionConstant
    constants.setConstantValue(&functionConstant, type: .int, index: 0)
    do {
      let pipeline = try compiler.makeRenderPipelineState(vertex: "recordStitchableVertex",
                                                          fragment: "recordStitchableFragment",
                                                          library: library, pixelFormat: .bgra8Unorm,
                                                          fragmentConstants: constants,
                                                          fragmentLinkedFunctions: shader.linkedFunctions)
      pipelines[shader] = pipeline
      return pipeline
    } catch {
      recordingLogger.error("""
        Recording shader \(shader.name, privacy: .public) unavailable, using view capture: \
        \(error.localizedDescription, privacy: .public)
        """)
      unsupported.insert(shader)
      return nil
    }
  }
}

@MainActor
final class RecordingExternalCapture {
  let pixelFormat: MTLPixelFormat
  let width: Int
  let height: Int
  private let encoder: RecordingFrameEncoder
  private let submitter: RecordingSubmitter
  private let targets: [any MTLTexture]
  private let tables: [GPUArgumentTable]
  private let event: any MTLSharedEvent
  private var rendered: UInt64 = 0

  init?(encoder: RecordingFrameEncoder, width: Int, height: Int, pixelFormat: MTLPixelFormat) {
    let device = encoder.device
    let count = Int(RecordingSubmitter.framesInFlight)
    guard let submitter = RecordingSubmitter(device: device),
          let tables = GPUArgumentTable.makeTables(device: device, count: count,
                                                   maxTextureBindCount: 1, maxBufferBindCount: 0),
          let event = device.makeSharedEvent() else { return nil }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height,
                                                              mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .private
    let targets = (0..<count).compactMap { _ in device.makeTexture(descriptor: descriptor) }
    guard targets.count == count else { return nil }
    targets.forEach { encoder.makeResident($0) }
    self.pixelFormat = pixelFormat
    self.width = width
    self.height = height
    self.encoder = encoder
    self.submitter = submitter
    self.targets = targets
    self.tables = tables
    self.event = event
  }

  isolated deinit {
    if event.signaledValue < rendered {
      event.signaledValue = rendered
    }
  }

  func matches(pixelFormat: MTLPixelFormat, width: Int, height: Int) -> Bool {
    self.pixelFormat == pixelFormat && self.width == width && self.height == height
  }

  func capture(writer: VisualizerVideoWriter, time: CFTimeInterval,
               render: (any MTLTexture, any MTLSharedEvent, UInt64) -> Bool) {
    guard let slot = submitter.nextSlot, let pixelBuffer = writer.makePixelBuffer(),
          let planes = encoder.planes(of: pixelBuffer) else { return }
    let target = targets[slot]
    rendered += 1
    let value = rendered
    guard render(target, event, value) else { return }
    let kind = RecordingSourceKind(texture: target, colorSpace: nil)
    submitter.submit(slot: slot, waitingFor: (event, value), encode: { commandBuffer in
      guard encoder.encode(into: commandBuffer, source: target, kind: kind, planes: planes,
                           table: tables[slot]) else { return nil }
      return RecordedVideoFrame(writer: writer, pixelBuffer: pixelBuffer, time: time)
    })
  }
}

#endif
