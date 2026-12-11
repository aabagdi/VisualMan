//
//  RecordingViewCapture.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

#if !targetEnvironment(simulator)
import CoreVideo
import Metal
import UIKit
import os

@MainActor
final class RecordingViewCapture {
  private let encoder: RecordingFrameEncoder
  private let submitter: RecordingSubmitter
  private let tables: [GPUArgumentTable]
  private let pool: CVPixelBufferPool
  private let colorSpace: CGColorSpace

  init?(encoder: RecordingFrameEncoder, width: Int, height: Int) {
    let device = encoder.device
    guard let submitter = RecordingSubmitter(device: device),
          let tables = GPUArgumentTable.makeTables(device: device, count: Int(RecordingSubmitter.framesInFlight),
                                                   maxTextureBindCount: 1, maxBufferBindCount: 0),
          let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

    var pool: CVPixelBufferPool?
    let attributes: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
      kCVPixelBufferMetalCompatibilityKey as String: true,
      kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
      kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ]
    guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
          let pool else { return nil }

    self.encoder = encoder
    self.submitter = submitter
    self.tables = tables
    self.pool = pool
    self.colorSpace = colorSpace
  }

  func capture(_ view: UIView, writer: VisualizerVideoWriter, time: CFTimeInterval) {
    guard let slot = submitter.nextSlot else { return }
    let captureState = pointsOfInterest.beginInterval("Recording View Capture")
    defer { pointsOfInterest.endInterval("Recording View Capture", captureState) }
    var bgraBuffer: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bgraBuffer) == kCVReturnSuccess,
          let bgraBuffer, draw(view, into: bgraBuffer),
          let source = encoder.bgraTexture(of: bgraBuffer),
          let target = writer.makePixelBuffer(),
          let planes = encoder.planes(of: target) else { return }

    submitter.submit(slot: slot, encode: { commandBuffer in
      guard encoder.encode(into: commandBuffer, source: source, kind: .encodedSRGB, planes: planes,
                           table: tables[slot]) else { return nil }
      return RecordedVideoFrame(writer: writer, pixelBuffer: target, time: time)
    }, retaining: bgraBuffer)
  }

  private func draw(_ view: UIView, into pixelBuffer: CVPixelBuffer) -> Bool {
    let bounds = view.bounds
    guard bounds.width > 0, bounds.height > 0 else { return false }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    guard let context = CGContext(
      data: CVPixelBufferGetBaseAddress(pixelBuffer),
      width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
      return false
    }
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: CGFloat(width) / bounds.width, y: -CGFloat(height) / bounds.height)
    UIGraphicsPushContext(context)
    let drew = view.drawHierarchy(in: bounds, afterScreenUpdates: false)
    UIGraphicsPopContext()
    return drew
  }
}

#endif
