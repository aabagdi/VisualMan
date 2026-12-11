//
//  VisualizerRecorder+Saving.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/10/26.
//

import AVFoundation
import Foundation
import Photos
import os

extension VisualizerRecorder {
  nonisolated static func value(of task: Task<Bool, Never>, within seconds: Double) async -> Bool? {
    await withCheckedContinuation { continuation in
      let resumed = OSAllocatedUnfairLock(initialState: false)
      let resume: @Sendable (Bool?) -> Void = { value in
        let first = resumed.withLock { wasResumed in
          defer { wasResumed = true }
          return !wasResumed
        }
        if first { continuation.resume(returning: value) }
      }
      Task.detached { resume(await task.value) }
      Task.detached {
        try? await Task.sleep(for: .seconds(seconds))
        resume(nil)
      }
    }
  }
  nonisolated static func saveFragments(of url: URL) async -> Bool {
    let fileManager = FileManager.default
    let asset = AVURLAsset(url: url)
    guard let duration = try? await asset.load(.duration), duration.seconds >= 1,
          let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
      recordingLogger.info("Discarded unplayable recording \(url.lastPathComponent, privacy: .public)")
      return false
    }
    let repaired = fileManager.temporaryDirectory.appending(path: url.lastPathComponent)
    try? fileManager.removeItem(at: repaired)
    defer { try? fileManager.removeItem(at: repaired) }
    do {
      try await export.export(to: repaired, as: .mov)
    } catch {
      recordingLogger.error("Could not repair recording: \(error.localizedDescription, privacy: .public)")
      return false
    }
    guard await saveToPhotos(repaired) else { return false }
    recordingLogger.info("Saved \(duration.seconds, format: .fixed(precision: 1)) s from written fragments")
    return true
  }
  nonisolated static func saveToPhotos(_ url: URL) async -> Bool {
    do {
      try await PHPhotoLibrary.shared().performChanges {
        PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
      }
      return true
    } catch {
      recordingLogger.error("Could not save recording: \(error.localizedDescription, privacy: .public)")
      return false
    }
  }
  nonisolated static func recoverInterruptedRecordings(createdBefore cutoff: Date) async {
    let fileManager = FileManager.default
    guard let leftovers = try? fileManager.contentsOfDirectory(at: recordingsDirectory,
                                                               includingPropertiesForKeys: [.creationDateKey])
    else { return }
    for url in leftovers {
      let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantFuture
      guard created < cutoff else { continue }
      defer { try? fileManager.removeItem(at: url) }
      guard url.pathExtension == "mov" else { continue }
      _ = await saveFragments(of: url)
    }
  }
}
