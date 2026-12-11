//
//  ThreeDBarsRecordingTap.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

#if !targetEnvironment(simulator)
import Metal
import MetalPerformanceShaders
import RealityKit
import os

nonisolated final class ThreeDBarsRecordingTap: Sendable {
  struct SourceInfo: Equatable {
    let pixelFormat: MTLPixelFormat
    let width: Int
    let height: Int
  }

  struct Request {
    let texture: any MTLTexture
    let event: any MTLSharedEvent
    let value: UInt64
  }

  private struct State {
    var source: SourceInfo?
    var request: Request?
  }

  private let state = OSAllocatedUnfairLock(uncheckedState: State())

  var sourceInfo: SourceInfo? {
    state.withLockUnchecked { $0.source }
  }

  func request(_ request: Request) {
    state.withLockUnchecked { $0.request = request }
  }

  fileprivate func publish(_ source: SourceInfo) -> Request? {
    state.withLockUnchecked { state in
      state.source = source
      guard let request = state.request,
            request.texture.pixelFormat == source.pixelFormat,
            request.texture.width == source.width,
            request.texture.height == source.height else { return nil }
      state.request = nil
      return request
    }
  }
}

nonisolated struct ThreeDBarsRecordingEffect: PostProcessEffect {
  let tap: ThreeDBarsRecordingTap
  nonisolated(unsafe) private var conversion: MPSImageConversion?

  init(tap: ThreeDBarsRecordingTap) {
    self.tap = tap
  }

  mutating func prepare(for device: any MTLDevice) {
    conversion = MPSImageConversion(device: device, srcAlpha: .alphaIsOne, destAlpha: .alphaIsOne,
                                    backgroundColor: nil, conversionInfo: nil)
  }

  mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
    let source = context.sourceColorTexture
    let target = context.targetColorTexture
    let commandBuffer = context.commandBuffer
    let request = tap.publish(ThreeDBarsRecordingTap.SourceInfo(pixelFormat: source.pixelFormat,
                                                                width: source.width, height: source.height))
    let sameLayout = source.pixelFormat == target.pixelFormat
      && source.width == target.width && source.height == target.height
    if !sameLayout {
      conversion?.encode(commandBuffer: commandBuffer, sourceTexture: source, destinationTexture: target)
    }
    if sameLayout || request != nil, let blit = commandBuffer.makeBlitCommandEncoder() {
      if sameLayout {
        blit.copy(from: source, to: target)
      }
      if let request {
        blit.copy(from: source, to: request.texture)
      }
      blit.endEncoding()
    }
    if let request {
      commandBuffer.encodeSignalEvent(request.event, value: request.value)
    }
  }
}

#endif
