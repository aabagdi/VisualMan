//
//  VisualizerVideoWriter.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

import AVFoundation
import CoreVideo
import VideoToolbox
import os

nonisolated let recordingLogger = Logger(subsystem: "com.VisualMan", category: "Recording")

nonisolated struct VisualizerVideoWriterError: LocalizedError {
  let reason: String

  var errorDescription: String? { reason }
}

nonisolated final class VisualizerVideoWriter: @unchecked Sendable {
  static let maxFramesPerSecond: Double = 60
  private static let timescale: CMTimeScale = 1_000_000
  private static let bitsPerPixel: Double = 0.15
  private static let poolAllocationThreshold = 8
  private static let audioResyncTolerance: Double = 0.05
  private static let fragmentInterval: Double = 2

  let url: URL
  let width: Int
  let height: Int
  let format: VisualizerRecordingFormat

  private let writer: AVAssetWriter
  private let videoInput: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let audioInput: AVAssetWriterInput?
  private let audioSampleRate: Double
  private let audioChannelCount: AVAudioChannelCount
  private let pool: CVPixelBufferPool
  private let queue = DispatchQueue(label: "com.VisualMan.Recording", qos: .userInitiated)

  private var sessionStart: CMTime?
  private var lastVideoTime: CMTime = .negativeInfinity
  private var lastAudioEnd: CMTime = .negativeInfinity
  private var isFinishing = false
  private var droppedVideoFrames = 0
  private var droppedAudioBuffers = 0
  private let nextAudioSample = OSAllocatedUnfairLock<Int64?>(initialState: nil)

  init(url: URL, width: Int, height: Int, format: VisualizerRecordingFormat,
       audioFormat: AVAudioFormat?) throws {
    self.url = url
    self.width = width
    self.height = height
    self.format = format

    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    self.writer = writer

    videoInput = AVAssetWriterInput(mediaType: .video,
                                    outputSettings: Self.videoSettings(width: width, height: height, format: format))
    videoInput.expectsMediaDataInRealTime = true
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: videoInput,
      sourcePixelBufferAttributes: Self.pixelBufferAttributes(width: width, height: height, format: format))
    guard writer.canAdd(videoInput) else {
      throw VisualizerVideoWriterError(reason: "The writer cannot take a \(width)×\(height) HEVC track")
    }
    writer.add(videoInput)

    audioSampleRate = audioFormat?.sampleRate ?? 0
    audioChannelCount = audioFormat?.channelCount ?? 0
    audioInput = audioFormat.flatMap { Self.addAudioInput(to: writer, format: $0) }
    writer.movieFragmentInterval = CMTime(seconds: Self.fragmentInterval, preferredTimescale: Self.timescale)

    guard writer.startWriting() else {
      throw writer.error ?? VisualizerVideoWriterError(reason: "The writer did not start")
    }
    guard let pool = adaptor.pixelBufferPool else {
      writer.cancelWriting()
      throw VisualizerVideoWriterError(reason: "The writer has no pixel buffer pool")
    }
    self.pool = pool
  }

  var hasAudio: Bool { audioInput != nil }

  func makePixelBuffer() -> CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    let auxAttributes = [kCVPixelBufferPoolAllocationThresholdKey as String: Self.poolAllocationThreshold]
    let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
      kCFAllocatorDefault, pool, auxAttributes as CFDictionary, &pixelBuffer)
    guard status == kCVReturnSuccess, let pixelBuffer else { return nil }
    let isHDR = format.isHDR
    CVBufferSetAttachment(pixelBuffer, kCVImageBufferColorPrimariesKey,
                          isHDR ? kCVImageBufferColorPrimaries_ITU_R_2020 : kCVImageBufferColorPrimaries_ITU_R_709_2,
                          .shouldPropagate)
    CVBufferSetAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey,
                          isHDR ? kCVImageBufferTransferFunction_ITU_R_2100_HLG
                            : kCVImageBufferTransferFunction_ITU_R_709_2,
                          .shouldPropagate)
    CVBufferSetAttachment(pixelBuffer, kCVImageBufferYCbCrMatrixKey,
                          isHDR ? kCVImageBufferYCbCrMatrix_ITU_R_2020 : kCVImageBufferYCbCrMatrix_ITU_R_709_2,
                          .shouldPropagate)
    return pixelBuffer
  }

  func appendVideo(_ pixelBuffer: CVPixelBuffer, at seconds: CFTimeInterval) {
    nonisolated(unsafe) let pixelBuffer = pixelBuffer
    let time = CMTime(seconds: seconds, preferredTimescale: Self.timescale)
    queue.async { [self] in
      guard !isFinishing, writer.status == .writing, time > lastVideoTime else { return }
      if sessionStart == nil {
        writer.startSession(atSourceTime: time)
        sessionStart = time
      }
      guard videoInput.isReadyForMoreMediaData else {
        droppedVideoFrames += 1
        return
      }
      if adaptor.append(pixelBuffer, withPresentationTime: time) {
        lastVideoTime = time
      } else {
        logFailure("Video append")
      }
    }
  }

  func appendAudio(_ buffer: AVAudioPCMBuffer, hostTime: UInt64) {
    guard audioInput != nil, buffer.frameLength > 0, buffer.format.sampleRate == audioSampleRate,
          buffer.format.channelCount == audioChannelCount else { return }
    let sampleRate = buffer.format.sampleRate
    let hostSample = Int64((AVAudioTime.seconds(forHostTime: hostTime) * sampleRate).rounded())
    let tolerance = Int64(sampleRate * Self.audioResyncTolerance)
    let frameCount = Int64(buffer.frameLength)
    let startSample = nextAudioSample.withLock { next in
      let start = next.map { abs(hostSample - $0) <= tolerance ? $0 : hostSample } ?? hostSample
      next = start + frameCount
      return start
    }
    let time = CMTime(value: startSample, timescale: CMTimeScale(sampleRate))
    guard let sampleBuffer = Self.makeSampleBuffer(buffer, presentationTime: time) else { return }
    nonisolated(unsafe) let sendableBuffer = sampleBuffer
    let duration = CMTime(value: CMTimeValue(buffer.frameLength), timescale: CMTimeScale(buffer.format.sampleRate))
    queue.async { [self] in
      guard !isFinishing, writer.status == .writing, let audioInput, let sessionStart else { return }
      let end = time + duration
      guard end > sessionStart, time >= lastAudioEnd else { return }
      guard audioInput.isReadyForMoreMediaData else {
        droppedAudioBuffers += 1
        return
      }
      if audioInput.append(sendableBuffer) {
        lastAudioEnd = end
      } else {
        logFailure("Audio append")
      }
    }
  }

  func finish() async -> Bool {
    await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
      finish { continuation.resume(returning: $0) }
    }
  }

  func finish(completion: @escaping @Sendable (Bool) -> Void) {
    queue.async { [self] in
      isFinishing = true
      guard writer.status == .writing, sessionStart != nil, lastVideoTime.isNumeric else {
        if writer.status == .writing { writer.cancelWriting() }
        logFailure("Recording finished without frames;")
        completion(false)
        return
      }
      if droppedVideoFrames > 0 || droppedAudioBuffers > 0 {
        recordingLogger.info("Encoder busy: \(self.droppedVideoFrames) frames, \(self.droppedAudioBuffers) audio")
      }
      videoInput.markAsFinished()
      audioInput?.markAsFinished()
      let frame = CMTime(seconds: 1 / Self.maxFramesPerSecond, preferredTimescale: Self.timescale)
      writer.endSession(atSourceTime: lastVideoTime + frame)
      writer.finishWriting { [self] in
        let completed = writer.status == .completed
        if !completed { logFailure("Finishing") }
        completion(completed)
      }
    }
  }

  private func logFailure(_ step: String) {
    let description = writer.error?.localizedDescription ?? "status \(writer.status.rawValue)"
    recordingLogger.error("\(step, privacy: .public) failed: \(description, privacy: .public)")
  }

  private static func videoSettings(width: Int, height: Int, format: VisualizerRecordingFormat) -> [String: Any] {
    let bitRate = Double(width * height) * maxFramesPerSecond * bitsPerPixel
    let colorProperties: [String: String] = format.isHDR
      ? [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
         AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
         AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
      : [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
         AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
         AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
    return [
      AVVideoCodecKey: AVVideoCodecType.hevc,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoColorPropertiesKey: colorProperties,
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: Int(bitRate),
        AVVideoExpectedSourceFrameRateKey: Int(maxFramesPerSecond),
        AVVideoMaxKeyFrameIntervalDurationKey: 1,
        AVVideoProfileLevelKey: format.isHDR
          ? kVTProfileLevel_HEVC_Main10_AutoLevel as String
          : kVTProfileLevel_HEVC_Main_AutoLevel as String,
      ],
    ]
  }

  private static func pixelBufferAttributes(width: Int, height: Int,
                                            format: VisualizerRecordingFormat) -> [String: Any] {
    [
      kCVPixelBufferPixelFormatTypeKey as String: format.isHDR
        ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
      kCVPixelBufferMetalCompatibilityKey as String: true,
      kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ]
  }

  private static func addAudioInput(to writer: AVAssetWriter, format: AVAudioFormat) -> AVAssetWriterInput? {
    guard (1...2).contains(format.channelCount) else { return nil }
    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount,
      AVEncoderBitRateKey: 256_000,
    ])
    input.expectsMediaDataInRealTime = true
    guard writer.canAdd(input) else {
      recordingLogger.error("Writer cannot take an audio track for \(format, privacy: .public)")
      return nil
    }
    writer.add(input)
    return input
  }

  private static func makeSampleBuffer(_ buffer: AVAudioPCMBuffer, presentationTime: CMTime) -> CMSampleBuffer? {
    let sampleRate = CMTimeScale(buffer.format.sampleRate)
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: sampleRate),
                                    presentationTimeStamp: presentationTime,
                                    decodeTimeStamp: .invalid)
    var sampleBuffer: CMSampleBuffer?
    guard CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
                               makeDataReadyCallback: nil, refcon: nil,
                               formatDescription: buffer.format.formatDescription,
                               sampleCount: CMItemCount(buffer.frameLength),
                               sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                               sampleSizeEntryCount: 0, sampleSizeArray: nil,
                               sampleBufferOut: &sampleBuffer) == noErr,
          let sampleBuffer else { return nil }
    guard CMSampleBufferSetDataBufferFromAudioBufferList(sampleBuffer, blockBufferAllocator: kCFAllocatorDefault,
                                                         blockBufferMemoryAllocator: kCFAllocatorDefault,
                                                         flags: 0, bufferList: buffer.audioBufferList) == noErr else {
      return nil
    }
    return sampleBuffer
  }
}
