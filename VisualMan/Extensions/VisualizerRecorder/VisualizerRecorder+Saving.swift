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
  nonisolated enum FragmentSave {
    case saved
    case unplayable
    case failed
  }
  nonisolated static let recoveryRetention: TimeInterval = 7 * 24 * 60 * 60
  nonisolated static func saveFragments(of url: URL) async -> Bool {
    await fragmentSave(of: url) == .saved
  }
  nonisolated static func fragmentSave(of url: URL) async -> FragmentSave {
    let fileManager = FileManager.default
    let asset = AVURLAsset(url: url)
    guard let duration = try? await asset.load(.duration), duration.seconds >= 1,
          let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
      recordingLogger.info("Discarded unplayable recording \(url.lastPathComponent, privacy: .public)")
      return .unplayable
    }
    let repaired = fileManager.temporaryDirectory.appending(path: url.lastPathComponent)
    try? fileManager.removeItem(at: repaired)
    defer { try? fileManager.removeItem(at: repaired) }
    do {
      try await export.export(to: repaired, as: .mov)
    } catch {
      recordingLogger.error("Could not repair recording: \(error.localizedDescription, privacy: .public)")
      return .failed
    }
    guard await saveToPhotos(repaired) else { return .failed }
    recordingLogger.info("Saved \(duration.seconds, format: .fixed(precision: 1)) s from written fragments")
    return .saved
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
  func saveLate(_ finishing: Task<Bool, Never>, url: URL) {
    lateSaves[url] = Task { [weak self] in
      let saved = await Self.saveLateFinish(of: finishing, url: url)
      self?.lateSaves[url] = nil
      self?.lateSaveHandler?(saved)
    }
  }
  @concurrent
  nonisolated static func saveLateFinish(of finishing: Task<Bool, Never>, url: URL) async -> Bool {
    guard await finishing.value, await saveToPhotos(url) else {
      recordingLogger.info("Kept unsaved recording \(url.lastPathComponent, privacy: .public) for the next launch")
      return false
    }
    try? FileManager.default.removeItem(at: url)
    recordingLogger.info("Saved the recording after the writer finished late")
    return true
  }
  nonisolated static func recoverInterruptedRecordings(createdBefore cutoff: Date) async {
    let fileManager = FileManager.default
    guard let leftovers = try? fileManager.contentsOfDirectory(at: recordingsDirectory,
                                                               includingPropertiesForKeys: [.creationDateKey])
    else { return }
    for url in leftovers {
      let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantFuture
      guard created < cutoff else { continue }
      guard url.pathExtension == "mov" else {
        try? fileManager.removeItem(at: url)
        continue
      }
      let expired = created < cutoff.addingTimeInterval(-recoveryRetention)
      guard await fragmentSave(of: url) != .failed || expired else {
        recordingLogger.info("Kept unsaved recording \(url.lastPathComponent, privacy: .public) for the next launch")
        continue
      }
      try? fileManager.removeItem(at: url)
    }
  }
}
