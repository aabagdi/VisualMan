//
//  MetalVisualizerRenderer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/9/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

private nonisolated let rendererLogger = Logger(subsystem: "com.VisualMan", category: "MetalVisualizerRenderer")

@MainActor
protocol MetalVisualizerRenderer: AnyObject {
  var device: MTLDevice { get }
  var commandQueue: GPUCommandQueue { get }
  var commandBuffer: GPUCommandBuffer { get }
  var sharedEvent: MTLSharedEvent { get }
  var frameNumber: UInt64 { get set }
  var commandAllocators: [GPUCommandAllocator] { get }
  var uniformBuffers: [MTLBuffer] { get }
  var currentUniformBuffer: MTLBuffer { get set }
  var uniformOffset: Int { get set }
  var residencySet: GPUResidencySet { get }
  var argumentTables: [GPUArgumentTable] { get }

  static var maxFramesInFlight: UInt64 { get }
  static var uniformBufferSize: Int { get }

  func encodeFrame(bass: Float, mid: Float, high: Float, drawableWidth: Int, drawableHeight: Int) -> MTLTexture?
  func commitCompute()
  func prepareForResume()
  func becameSelected()
  func setDisplayHeadroom(_ headroom: Float)
  func setSimulationDetail(_ detail: Float)
  func setTouches(_ touches: [VisualizerTouch])
  var usesTilt: Bool { get }
  var tiltMemorySeconds: Float { get }
  func setTilt(_ tilt: SIMD2<Float>)
  func setTurn(_ turn: DeviceTurn)
  func setDisplayDensity(pixelsPerCentimetre: Float)
}

extension MetalVisualizerRenderer {
  var argumentTable: GPUArgumentTable {
    argumentTables[Int(frameNumber % Self.maxFramesInFlight)]
  }

  func prepareForResume() {}
  func becameSelected() {}
  func setDisplayHeadroom(_ headroom: Float) {}
  func setSimulationDetail(_ detail: Float) {}
  func setTouches(_ touches: [VisualizerTouch]) {}
  var usesTilt: Bool { false }
  var tiltMemorySeconds: Float { TiltTracker.recentreSeconds }
  func setTilt(_ tilt: SIMD2<Float>) {}
  func setTurn(_ turn: DeviceTurn) {}
  func setDisplayDensity(pixelsPerCentimetre: Float) {}

  static func createAllocatorsAndBuffers(device: MTLDevice)
  -> (allocators: [GPUCommandAllocator], buffers: [MTLBuffer])? {
    var allocators = [GPUCommandAllocator]()
    var buffers = [MTLBuffer]()
    for _ in 0..<maxFramesInFlight {
      guard let allocator = GPUCommandAllocator(device: device),
            let buffer = device.makeBuffer(length: uniformBufferSize, options: .storageModeShared) else {
        return nil
      }
      allocators.append(allocator)
      buffers.append(buffer)
    }
    return (allocators, buffers)
  }

  nonisolated static func makePipeline(
    _ name: String, library: MTLLibrary, compiler: GPUPipelineCompiler,
    constants: MTLFunctionConstantValues? = nil
  ) -> MTLComputePipelineState? {
    do {
      return try compiler.makeComputePipelineState(name: name, library: library, constants: constants)
    } catch {
      rendererLogger.error("Failed to create pipeline '\(name)': \(error.localizedDescription)")
      return nil
    }
  }

  func drainPendingReleases(_ releases: inout [(frame: UInt64, texture: MTLTexture)]) {
    guard !releases.isEmpty else { return }
    let signaled = sharedEvent.signaledValue
    var removedAny = false
    releases.removeAll { entry in
      if signaled >= entry.frame {
        residencySet.removeAllocation(entry.texture)
        removedAny = true
        return true
      }
      return false
    }
    if removedAny {
      residencySet.commit()
    }
  }

  func recoverFromStalledGPU() {
    guard sharedEvent.signaledValue < frameNumber else { return }
    sharedEvent.wait(untilSignaledValue: frameNumber, timeoutMS: 250)
    let signaled = sharedEvent.signaledValue
    let target = frameNumber
    guard signaled < target else { return }
    rendererLogger.warning(
      "GPU work for frames \(signaled + 1)...\(target) never completed (backgrounded?); resynchronising")
    sharedEvent.signaledValue = target
  }

  func writeUniform<T>(_ value: T) -> GPUBufferAddress {
    let aligned = (uniformOffset + 15) & ~15
    let stride = MemoryLayout<T>.stride
    let end = aligned + stride
    guard end <= Self.uniformBufferSize else {
      assertionFailure("Uniform buffer overflow: need \(end) bytes, have \(Self.uniformBufferSize)")
      rendererLogger.error("Uniform buffer overflow: need \(end) bytes, have \(Self.uniformBufferSize)")
      let fallbackAligned = (0 + 15) & ~15
      (currentUniformBuffer.contents() + fallbackAligned).storeBytes(of: value, as: T.self)
      uniformOffset = fallbackAligned + stride
      return GPUBufferAddress(currentUniformBuffer, offset: fallbackAligned)
    }
    (currentUniformBuffer.contents() + aligned).storeBytes(of: value, as: T.self)
    let addr = GPUBufferAddress(currentUniformBuffer, offset: aligned)
    uniformOffset = end
    return addr
  }

  func writeUniformArray<T>(_ values: [T]) -> GPUBufferAddress {
    values.withUnsafeBufferPointer { buf in
      writeUniformArray(buf)
    }
  }

  func writeUniformArray<T>(_ values: UnsafeBufferPointer<T>) -> GPUBufferAddress {
    let aligned = (uniformOffset + 15) & ~15
    let size = MemoryLayout<T>.stride * values.count
    let end = aligned + size
    guard end <= Self.uniformBufferSize else {
      assertionFailure("Uniform array buffer overflow: need \(end) bytes, have \(Self.uniformBufferSize)")
      rendererLogger.error("Uniform array buffer overflow: need \(end) bytes, have \(Self.uniformBufferSize)")
      let clampedSize = min(size, Self.uniformBufferSize)
      if let baseAddress = values.baseAddress, clampedSize > 0 {
        memcpy(currentUniformBuffer.contents(), baseAddress, clampedSize)
      }
      uniformOffset = clampedSize
      return GPUBufferAddress(currentUniformBuffer)
    }
    let ptr = currentUniformBuffer.contents() + aligned
    if let baseAddress = values.baseAddress {
      memcpy(ptr, baseAddress, size)
    }
    let addr = GPUBufferAddress(currentUniformBuffer, offset: aligned)
    uniformOffset = end
    return addr
  }

  func beginFrame() -> GPUComputeEncoder? {
    let nextFrame = frameNumber + 1
    if nextFrame > Self.maxFramesInFlight {
      let waitValue = nextFrame - Self.maxFramesInFlight
      if sharedEvent.signaledValue < waitValue {
        sharedEvent.wait(untilSignaledValue: waitValue, timeoutMS: 16)
        guard sharedEvent.signaledValue >= waitValue else { return nil }
      }
    }
    let frameIndex = Int(nextFrame % Self.maxFramesInFlight)
    let allocator = commandAllocators[frameIndex]
    currentUniformBuffer = uniformBuffers[frameIndex]
    allocator.reset()
    uniformOffset = 0

    commandBuffer.beginCommandBuffer(allocator: allocator)
    commandBuffer.useResidencySet(residencySet)
    guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
      commandBuffer.endCommandBuffer()
      return nil
    }
    frameNumber = nextFrame
    encoder.setArgumentTable(argumentTable)
    return encoder
  }

  func commitCompute() {
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: frameNumber)
  }

}

#endif
