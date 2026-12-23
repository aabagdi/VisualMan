//
//  GameOfLifeRenderer+Rendering.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/14/26.
//

#if !targetEnvironment(simulator)
import Metal
import QuartzCore

extension GameOfLifeRenderer {
  func encodeFrame(bass: Float, mid: Float, high: Float, drawableWidth: Int, drawableHeight: Int) -> MTLTexture? {
    drainPendingTextureReleases()

    ensureSimTextures(drawableWidth: drawableWidth,
                      drawableHeight: drawableHeight)
    guard let localSimA = simA, let localSimB = simB, gapA != nil, gapB != nil,
          let lineLoad = lineLoadTexture, warmthA != nil, warmthB != nil,
          let cellResponse = cellResponseTexture else {
      return nil
    }

    guard ensureDisplayIntermediate(width: drawableWidth,
                                    height: drawableHeight),
          let displayTex = displayIntermediate else {
      return nil
    }

    guard let encoder = beginFrame() else { return nil }
    encoder.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)

    let (shouldStep, audioParams) = updateAudioAndParams(bass: bass, mid: mid, high: high)
    let ripple = updateRipple()
    var params = audioParams
    params.lobeAxis = updateLobeAxis(ripple: ripple.params)
    let warmth = updateWarmth(ripple: ripple.params)

    encodeRipple(encoder: encoder, steps: ripple.steps, params: ripple.params)
    if let warmth {
      encodeWarmth(encoder: encoder, params: warmth)
    }
    if ripple.steps > 0 || warmth != nil {
      encodeCellResponse(encoder: encoder, response: cellResponse, params: params)
    }

    if shouldStep {
      stepAccumulator = 0
      simFrameCount += 1
      encodeStep(encoder: encoder, simA: localSimA, simB: localSimB, params: params)
    }

    encodeLineLoad(encoder: encoder, simSource: shouldStep ? localSimB : localSimA,
                   lineLoad: lineLoad, params: params)

    let simSource = shouldStep ? localSimB : localSimA
    if let gapSource = gapA, let warmthSource = warmthA {
      encodeRender(encoder: encoder, simSource: simSource, gapSource: gapSource, lineLoad: lineLoad,
                   warmth: warmthSource, response: cellResponse, outputTex: displayTex, params: params)
    }

    encoder.barrier(afterStages: .dispatch, beforeQueueStages: .fragment)
    encoder.endEncoding()

    pendingShouldStep = shouldStep
    return displayTex
  }

  func commitCompute() {
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: frameNumber)

    advanceSimulationIfNeeded()
  }

  private func advanceSimulationIfNeeded() {
    if pendingShouldStep {
      swap(&simA, &simB)
      pendingShouldStep = false
    }
  }

  func updateAudioAndParams(bass: Float, mid: Float, high: Float) ->
  (shouldStep: Bool, params: GameOfLifeParams) {
    let now = frameClock()
    if lastFrameTime == 0 {
      frameDt = 1.0 / 60.0
    } else {
      frameDt = Float(min(max(now - lastFrameTime, 1.0 / 240.0), 1.0 / 30.0))
    }
    lastFrameTime = now

    smoothAudio(bass: bass, mid: mid, high: high)

    let stepInterval = max(Self.minStepSeconds,
                           Self.baseStepSeconds - smoothedBass * Self.bassStepSpeedup)
    stepAccumulator += frameDt
    let shouldStep = stepAccumulator >= stepInterval

    let spawnRate: Float = 0.0004 + smoothedBass * 0.002

    var params = GameOfLifeParams(
      bass: bass,
      mid: smoothedMid,
      simWidth: UInt32(simWidth),
      simHeight: UInt32(simHeight),
      frameCount: simFrameCount,
      spawnRate: spawnRate
    )
    params.lineBlend = 1 - exp(-frameDt / Self.lineLoadSmoothingSeconds)
    params.lengthScale = displayLengthScale
    params.tilt = tilt
    params.high = smoothedHigh
    params.stepElapsed = shouldStep ? 0 : stepAccumulator
    params.previousStepSpan = stepAccumulator
    params.crowdLimit = Self.crowdLimit(loudness: max(smoothedBass, smoothedMid, smoothedHigh))
    if let cellLayout {
      params.cellSize = cellLayout.size
      params.cellOrigin = cellLayout.origin
    }

    if shouldStep {
      if let pattern = GameOfLifePattern.pick(bass: bass, mid: smoothedMid, high: smoothedHigh) {
        stamp(pattern, at: randomCell(), orientation: UInt32.random(in: 0..<8), into: &params)
      }
      advanceGun(mid: smoothedMid, into: &params)
    }
    return (shouldStep, params)
  }

  static func crowdLimit(loudness: Float) -> Float {
    let level = min(max(loudness, 0), 1)
    return quietCrowdLimit + loudCrowdGain * level * level
  }

  private func smoothAudio(bass: Float, mid: Float, high: Float) {
    if needsAudioReseed {
      smoothedBass = bass
      smoothedMid = mid
      smoothedHigh = high
      needsAudioReseed = false
    } else {
      let bassTau: Float = bass > smoothedBass ? 0.04 : 0.15
      let midTau: Float = mid > smoothedMid ? 0.05 : 0.18
      let highTau: Float = high > smoothedHigh ? 0.03 : 0.12
      smoothedBass += (bass - smoothedBass) * (1 - exp(-frameDt / bassTau))
      smoothedMid += (mid - smoothedMid) * (1 - exp(-frameDt / midTau))
      smoothedHigh += (high - smoothedHigh) * (1 - exp(-frameDt / highTau))
    }
  }

  func encodeStep(encoder: GPUComputeEncoder,
                  simA: MTLTexture,
                  simB: MTLTexture,
                  params: GameOfLifeParams) {
    encoder.setComputePipelineState(stepPipeline)
    argumentTable.setTexture(simA, index: 0)
    argumentTable.setTexture(simB, index: 1)
    if let cellResponseTexture { argumentTable.setTexture(cellResponseTexture, index: 2) }
    if let lineLoadTexture { argumentTable.setTexture(lineLoadTexture, index: 3) }
    argumentTable.setAddress(writeUniform(params), index: 0)

    let simTG = MTLSize(width: 16, height: 16, depth: 1)
    let simGroups = MTLSize(width: (simWidth + 15) / 16, height: (simHeight + 15) / 16, depth: 1)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: simGroups, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func encodeCellResponse(encoder: GPUComputeEncoder, response: MTLTexture, params: GameOfLifeParams) {
    guard let gapA, let warmthA else { return }
    encoder.setComputePipelineState(cellResponsePipeline)
    argumentTable.setTexture(gapA, index: 0)
    argumentTable.setTexture(warmthA, index: 1)
    argumentTable.setTexture(response, index: 2)
    argumentTable.setAddress(writeUniform(params), index: 0)
    let grid = MTLSize(width: Int(params.simWidth), height: Int(params.simHeight), depth: 1)
    encoder.dispatchThreads(threadsPerGrid: grid,
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func encodeLineLoad(encoder: GPUComputeEncoder,
                      simSource: MTLTexture,
                      lineLoad: MTLTexture,
                      params: GameOfLifeParams) {
    encoder.setComputePipelineState(lineLoadPipeline)
    argumentTable.setTexture(simSource, index: 0)
    argumentTable.setTexture(lineLoad, index: 1)
    argumentTable.setAddress(writeUniform(params), index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: lineLoad.width, height: 3, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func encodeRender(encoder: GPUComputeEncoder,
                    simSource: MTLTexture,
                    gapSource: MTLTexture,
                    lineLoad: MTLTexture,
                    warmth: MTLTexture,
                    response: MTLTexture,
                    outputTex: MTLTexture,
                    params: GameOfLifeParams) {
    encoder.setComputePipelineState(renderPipeline)
    argumentTable.setTexture(simSource, index: 0)
    argumentTable.setTexture(outputTex, index: 1)
    argumentTable.setTexture(gapSource, index: 2)
    argumentTable.setTexture(lineLoad, index: 3)
    argumentTable.setTexture(warmth, index: 4)
    argumentTable.setTexture(viewTables.offTable, index: 5)
    argumentTable.setTexture(viewTables.onTable, index: 6)
    argumentTable.setTexture(response, index: 7)
    argumentTable.setAddress(writeUniform(params), index: 0)

    let renderTG = MTLSize(width: 16, height: 16, depth: 1)
    let renderGrid = MTLSize(width: outputTex.width, height: outputTex.height, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: renderGrid, threadsPerThreadgroup: renderTG)
  }
}

#endif
