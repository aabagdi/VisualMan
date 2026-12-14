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
          let lineLoad = lineLoadTexture, warmthA != nil, warmthB != nil else {
      return nil
    }

    guard ensureDisplayIntermediate(width: drawableWidth,
                                    height: drawableHeight),
          let displayTex = displayIntermediate else {
      return nil
    }

    guard let encoder = beginFrame() else { return nil }
    encoder.barrier(afterQueueStages: [.dispatch, .fragment], beforeStages: .dispatch)

    let (shouldStep, params) = updateAudioAndParams(bass: bass, mid: mid)
    let ripple = updateRipple()
    let warmth = updateWarmth(ripple: ripple.params)

    encodeRipple(encoder: encoder, steps: ripple.steps, params: ripple.params)
    if let warmth {
      encodeWarmth(encoder: encoder, params: warmth)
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
                   warmth: warmthSource, outputTex: displayTex, params: params)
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

  func updateAudioAndParams(bass: Float, mid: Float) ->
  (shouldStep: Bool, params: GameOfLifeParams) {
    let now = frameClock()
    if lastFrameTime == 0 {
      frameDt = 1.0 / 60.0
    } else {
      frameDt = Float(min(max(now - lastFrameTime, 1.0 / 240.0), 1.0 / 30.0))
    }
    lastFrameTime = now

    if needsAudioReseed {
      smoothedBass = bass
      smoothedMid = mid
      needsAudioReseed = false
    } else {
      let bassTau: Float = bass > smoothedBass ? 0.04 : 0.15
      let midTau: Float = mid > smoothedMid ? 0.05 : 0.18
      smoothedBass += (bass - smoothedBass) * (1 - exp(-frameDt / bassTau))
      smoothedMid += (mid - smoothedMid) * (1 - exp(-frameDt / midTau))
    }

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
    if let cellLayout {
      params.cellSize = cellLayout.size
      params.cellOrigin = cellLayout.origin
    }

    if shouldStep && simWidth > 3 && simHeight > 3 {
      let gliderChance = min(0.5, max(0, (bass - 0.15) * 0.6))
      if Float.random(in: 0..<1) < gliderChance {
        params.gliderSpawn = 1
        params.gliderX = UInt32.random(in: 0..<UInt32(simWidth))
        params.gliderY = UInt32.random(in: 0..<UInt32(simHeight))
        params.gliderVariant = UInt32.random(in: 0..<4)
      }
    }
    return (shouldStep, params)
  }

  func encodeStep(encoder: GPUComputeEncoder,
                  simA: MTLTexture,
                  simB: MTLTexture,
                  params: GameOfLifeParams) {
    encoder.setComputePipelineState(stepPipeline)
    argumentTable.setTexture(simA, index: 0)
    argumentTable.setTexture(simB, index: 1)
    if let gapA { argumentTable.setTexture(gapA, index: 2) }
    if let warmthA { argumentTable.setTexture(warmthA, index: 3) }
    argumentTable.setAddress(writeUniform(params), index: 0)

    let simTG = MTLSize(width: 16, height: 16, depth: 1)
    let simGrid = MTLSize(width: simWidth, height: simHeight, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: simGrid, threadsPerThreadgroup: simTG)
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
    argumentTable.setAddress(writeUniform(params), index: 0)

    let renderTG = MTLSize(width: 16, height: 16, depth: 1)
    let renderGrid = MTLSize(width: outputTex.width, height: outputTex.height, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: renderGrid, threadsPerThreadgroup: renderTG)
  }
}

#endif
