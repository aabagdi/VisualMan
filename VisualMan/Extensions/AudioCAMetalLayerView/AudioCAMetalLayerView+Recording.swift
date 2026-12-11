//
//  AudioCAMetalLayerView+Recording.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore

extension AudioCAMetalLayerView.Coordinator {
  func encodeRecordingFrame(into commandBuffer: GPUCommandBuffer, source: MTLTexture?,
                            slot: Int) -> RecordedVideoFrame? {
    guard let source, let session = recorder.session else { return nil }
    if recordingArgumentTables == nil {
      recordingArgumentTables = Self.makeBlitArgumentTables(device: renderer.device)
    }
    guard let tables = recordingArgumentTables else { return nil }
    return session.encodeMetalFrame(into: commandBuffer,
                                    source: source,
                                    kind: RecordingSourceKind(texture: source, colorSpace: config.colorSpace),
                                    table: tables.isEmpty ? nil : tables[slot],
                                    time: CACurrentMediaTime())
  }
}

#endif
