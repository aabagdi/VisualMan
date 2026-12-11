//
//  VisualizerRecordingSession.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

#if !targetEnvironment(simulator)
import CoreVideo
import Metal
import QuartzCore
import UIKit
import os

nonisolated final class RecordedVideoFrame: @unchecked Sendable {
  private let writer: VisualizerVideoWriter
  private let pixelBuffer: CVPixelBuffer
  private let time: CFTimeInterval

  init(writer: VisualizerVideoWriter, pixelBuffer: CVPixelBuffer, time: CFTimeInterval) {
    self.writer = writer
    self.pixelBuffer = pixelBuffer
    self.time = time
  }

  func deliver() {
    writer.appendVideo(pixelBuffer, at: time)
  }
}

@MainActor
final class VisualizerRecordingSession {
  private static let viewCaptureFramesPerSecond: Double = 30
  private static let viewCaptureScale: Double = 0.5
  private static let directFrameTimeout: CFTimeInterval = 0.25

  let writer: VisualizerVideoWriter
  let frameEncoder: RecordingFrameEncoder
  private var viewCapture: RecordingViewCapture?
  private var shaderCapture: RecordingShaderCapture?
  private var externalCapture: RecordingExternalCapture?
  private var nextFrameDue: CFTimeInterval = 0
  private var lastDirectFrameTime: CFTimeInterval = -.infinity

  init(writer: VisualizerVideoWriter, frameEncoder: RecordingFrameEncoder) {
    self.writer = writer
    self.frameEncoder = frameEncoder
  }

  func encodeMetalFrame(into commandBuffer: GPUCommandBuffer, source: any MTLTexture, kind: RecordingSourceKind,
                        table: GPUArgumentTable?, time: CFTimeInterval) -> RecordedVideoFrame? {
    lastDirectFrameTime = time
    guard claimFrame(at: time, framesPerSecond: VisualizerVideoWriter.maxFramesPerSecond),
          let pixelBuffer = writer.makePixelBuffer(),
          let planes = frameEncoder.planes(of: pixelBuffer),
          frameEncoder.encode(into: commandBuffer, source: source, kind: kind, planes: planes, table: table) else {
      return nil
    }
    return RecordedVideoFrame(writer: writer, pixelBuffer: pixelBuffer, time: time)
  }

  func encodeShaderFrame(_ shader: RecordingShader, audio: SmoothedAudio, payload: RecordingShaderPayload = .init(),
                         viewSize: CGSize) {
    guard viewSize.width > 0, viewSize.height > 0 else { return }
    if shaderCapture == nil {
      shaderCapture = RecordingShaderCapture(encoder: frameEncoder, width: writer.width, height: writer.height)
    }
    guard let shaderCapture, shaderCapture.supports(shader) else { return }
    let time = CACurrentMediaTime()
    lastDirectFrameTime = time
    guard claimFrame(at: time, framesPerSecond: VisualizerVideoWriter.maxFramesPerSecond) else { return }
    shaderCapture.capture(shader, audio: audio, payload: payload, viewSize: viewSize, writer: writer, time: time)
  }

  func encodeExternalFrame(pixelFormat: MTLPixelFormat, width: Int, height: Int,
                           render: (any MTLTexture, any MTLSharedEvent, UInt64) -> Bool) {
    guard width > 0, height > 0 else { return }
    if externalCapture.map({ !$0.matches(pixelFormat: pixelFormat, width: width, height: height) }) ?? true {
      externalCapture = RecordingExternalCapture(encoder: frameEncoder, width: width, height: height,
                                                 pixelFormat: pixelFormat)
    }
    guard let externalCapture else { return }
    let time = CACurrentMediaTime()
    lastDirectFrameTime = time
    guard claimFrame(at: time, framesPerSecond: VisualizerVideoWriter.maxFramesPerSecond) else { return }
    externalCapture.capture(writer: writer, time: time, render: render)
  }

  func captureViewFrame(_ view: UIView?) {
    let time = CACurrentMediaTime()
    guard let view, time - lastDirectFrameTime > Self.directFrameTimeout,
          claimFrame(at: time, framesPerSecond: Self.viewCaptureFramesPerSecond) else { return }
    if viewCapture == nil {
      viewCapture = RecordingViewCapture(encoder: frameEncoder,
                                         width: Int(Double(writer.width) * Self.viewCaptureScale),
                                         height: Int(Double(writer.height) * Self.viewCaptureScale))
    }
    viewCapture?.capture(view, writer: writer, time: time)
  }

  private func claimFrame(at time: CFTimeInterval, framesPerSecond: Double) -> Bool {
    let period = 1 / framesPerSecond
    guard time >= nextFrameDue - period * 0.25 else { return false }
    nextFrameDue = max(nextFrameDue + period, time + period * 0.5)
    return true
  }
}

#endif
