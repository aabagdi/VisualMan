//
//  AudioCAMetalLayerView+Present.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/25/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore
import os

extension AudioCAMetalLayerView.Coordinator {
  func recoverFromStalledPresents() {
    heldFrame = nil
    guard let presentEvent, presentEvent.signaledValue < presentCount else { return }
    presentEvent.wait(untilSignaledValue: presentCount, timeoutMS: 250)
    if presentEvent.signaledValue < presentCount {
      presentEvent.signaledValue = presentCount
    }
  }

  func holdFrame(_ texture: MTLTexture, submitted: CFTimeInterval) {
    heldFrame = texture
    let pacer = pacer
    let completed: @Sendable (any MTLSharedEvent, UInt64) -> Void = { _, _ in
      pacer.computeCompleted(submitted: submitted)
    }
    renderer.sharedEvent.notify(computeListener, atValue: renderer.frameNumber, block: completed)
  }

  func presentHeldFrame(pipeline: any MTLRenderPipelineState,
                        layer: CAMetalLayer,
                        skipsAfterWait limit: CFTimeInterval?) -> Bool {
    guard let texture = heldFrame else { return false }
    heldFrame = nil
    guard let drawable = pacer.acquireDrawable(skipsAfterWait: limit, layer.nextDrawable) else { return false }
    return presentFrame(pipeline: pipeline,
                        intermediateTex: texture,
                        drawable: drawable,
                        submitted: CACurrentMediaTime())
  }

  private func beginPresent(event: any MTLSharedEvent) -> Int? {
    let inFlight = R.maxFramesInFlight
    let nextPresent = presentCount + 1
    if nextPresent > inFlight {
      let waitValue = nextPresent - inFlight
      if event.signaledValue < waitValue {
        event.wait(untilSignaledValue: waitValue, timeoutMS: 16)
        guard event.signaledValue >= waitValue else { return nil }
      }
    }
    presentCount = nextPresent
    return Int(presentCount % inFlight)
  }

  func presentFrame(pipeline: any MTLRenderPipelineState,
                    intermediateTex: MTLTexture?,
                    drawable: CAMetalDrawable,
                    submitted: CFTimeInterval) -> Bool {
    guard let presentCommandBuffer, let presentEvent, let slot = beginPresent(event: presentEvent) else {
      return false
    }
    presentAllocators[slot].reset()
    let table = blitArgumentTables.flatMap { $0.isEmpty ? nil : $0[slot] }

    var recordedFrame: RecordedVideoFrame?
    let drew = Self.encodeBlitPass(into: presentCommandBuffer,
                                   allocator: presentAllocators[slot],
                                   target: drawable.texture,
                                   clearColor: clearColor,
                                   pipeline: pipeline,
                                   table: table,
                                   source: intermediateTex) { commandBuffer in
      recordedFrame = self.encodeRecordingFrame(into: commandBuffer, source: intermediateTex, slot: slot)
    }
    guard drew else {
      blitLogger.error("Present pass could not be encoded; dropping the drawable")
      Self.commitPresent(presentCommandBuffer, on: renderer.commandQueue, drawable: nil,
                         event: presentEvent, value: presentCount)
      return false
    }

    nonisolated(unsafe) let drawable = drawable
    let pacer = config.pacesFrameRate ? pacer : nil
    let firstFrameState = intermediateTex != nil ? firstFrameState : nil
    if firstFrameState != nil { self.firstFrameState = nil }
    let gate = renderer.commandQueue.presentsWithCommandBuffer ? nil : PresentGate()
    let completion: @Sendable ((any Error)?) -> Void = { [recordedFrame] error in
      if let firstFrameState {
        pointsOfInterest.endInterval("Time to First Frame", firstFrameState)
      }
      if let error {
        blitLogger.error("Present pass failed: \(error.localizedDescription, privacy: .public)")
      } else {
        recordedFrame?.deliver()
      }
      guard let gate else {
        if error == nil { pacer?.frameCompleted(submitted: submitted) }
        return
      }
      guard gate.markGPUCompleted(failed: error != nil) else { return }
      drawable.present()
      pacer?.frameCompleted(submitted: submitted)
    }

    Self.commitPresent(presentCommandBuffer, on: renderer.commandQueue, drawable: drawable,
                       event: presentEvent, value: presentCount, completion: completion)
    if let gate, gate.markDrawableSignaled() {
      drawable.present()
      pacer?.frameCompleted(submitted: submitted)
    }
    return true
  }
}

#endif
