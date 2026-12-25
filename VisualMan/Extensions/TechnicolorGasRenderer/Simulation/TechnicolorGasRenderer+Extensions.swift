//
//  TechnicolorGasRenderer+Extensions.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

extension TechnicolorGasRenderer {
  func advanceBuoyancy() -> SIMD4<Float> {
    stepSinceReinit += frameDt * Self.advectionTimeScale
    let loudness = max(bassBand.envelope, midBand.envelope, highBand.envelope)
    let confinement = Self.vortexConfinement * min(loudness / Self.vortexConfinementLoudness, 1)
    return SIMD4<Float>(stepSinceReinit * Self.buoyancyStrength, Self.buoyancySettleSpeed,
                        stepSinceReinit * confinement, 0)
  }

  func tentFilter(encoder: GPUComputeEncoder,
                  src: MTLTexture,
                  dst: MTLTexture,
                  tapStep: Float) {
    encoder.setComputePipelineState(pipelines.tentFilter)
    argumentTable.setTexture(src, index: 0)
    argumentTable.setTexture(dst, index: 1)
    argumentTable.setAddress(writeUniform(tapStep), index: 0)
    dispatchGrid(encoder: encoder, width: dst.width, height: dst.height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func smoothDyeVelocity(encoder: GPUComputeEncoder) {
    tentFilter(encoder: encoder, src: velocityA, dst: dyeVelocityA, tapStep: 2)
    tentFilter(encoder: encoder, src: dyeVelocityA, dst: dyeVelocityB, tapStep: Self.dyeVelocitySmoothing)
  }

  func findVortices(encoder: GPUComputeEncoder) {
    tentFilter(encoder: encoder, src: dyeVelocityB, dst: vortexFlowA, tapStep: 1)
    tentFilter(encoder: encoder, src: vortexFlowA, dst: vortexFlowB, tapStep: 1)

    let uniforms = VortexUniforms(cells: Float(gridWidth) / Float(vortexField.width),
                                  floor: Self.vortexConfinementFloor,
                                  cap: Self.vortexConfinementCap,
                                  swirlScale: Self.renderCloudVortexScale)
    encoder.setComputePipelineState(pipelines.vortexField)
    argumentTable.setTexture(vortexFlowB, index: 0)
    argumentTable.setTexture(vortexField, index: 1)
    argumentTable.setAddress(writeUniform(uniforms), index: 0)
    dispatchGrid(encoder: encoder, width: vortexField.width, height: vortexField.height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func lightCloud(encoder: GPUComputeEncoder) {
    let uniforms = CloudUniforms(
      advectStep: frameDt * Self.advectionTimeScale,
      regrow: 1 - exp(-frameDt / Self.renderCloudBillowRegrowTime),
      time: time,
      billow: Self.renderCloudBillow,
      billowScale: Self.renderCloudBillowScale,
      shadow: Self.renderCloudShadow,
      relief: Self.renderCloudRelief,
      cavity: Self.renderCloudCavity,
      ambient: Self.renderCloudAmbient,
      sun: Self.renderCloudSun,
      thickness: Self.renderCloudThickness,
      vortexLift: Self.renderCloudVortexLift,
      vortexPresence: Self.renderCloudVortexPresence,
      lobes: Self.renderCloudLobes,
      lobeScale: Self.renderCloudLobeScale,
      lobeRoll: Self.renderCloudLobeRoll,
      lobeGrip: exp(-frameDt / Self.renderCloudLobeSlip),
      lobeHeight: Self.renderCloudLobeHeight)
    let uniformsAddress = writeUniform(uniforms)

    encoder.setComputePipelineState(pipelines.cloudDensity)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(dyeVelocityB, index: 1)
    argumentTable.setTexture(cloudBillow.front, index: 2)
    argumentTable.setTexture(cloudBillow.back, index: 3)
    argumentTable.setTexture(cloudDensity[0], index: 4)
    argumentTable.setTexture(vortexField, index: 5)
    argumentTable.setTexture(turbulence.front, index: 6)
    argumentTable.setAddress(uniformsAddress, index: 0)
    dispatchGrid(encoder: encoder, width: cloudDensity[0].width, height: cloudDensity[0].height)
    cloudBillow.flip()
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    for level in 1..<cloudDensity.count {
      tentFilter(encoder: encoder, src: cloudDensity[level - 1], dst: cloudDensity[level], tapStep: 1)
    }

    encoder.setComputePipelineState(pipelines.cloudLight)
    for (index, texture) in cloudDensity.enumerated() {
      argumentTable.setTexture(texture, index: index)
    }
    argumentTable.setTexture(cloudLight, index: cloudDensity.count)
    argumentTable.setAddress(uniformsAddress, index: 0)
    dispatchGrid(encoder: encoder, width: cloudLight.width, height: cloudLight.height)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func advectPsi(encoder: GPUComputeEncoder, stepFraction: Float = 1) {
    encoder.setComputePipelineState(pipelines.psiAdvect)
    argumentTable.setTexture(velocityA, index: 0)
    argumentTable.setTexture(psiA, index: 1)
    argumentTable.setTexture(psiB, index: 2)
    argumentTable.setAddress(writeUniform(frameDt * Self.advectionTimeScale * stepFraction), index: 0)
    let traceLimits = SIMD2<Float>(Self.flowMapTraceStepCells, Self.flowMapTraceMaxSteps)
    argumentTable.setAddress(writeUniform(traceLimits), index: 1)
    dispatchGrid(encoder: encoder)
  }

  func covectorPullback(encoder: GPUComputeEncoder,
                        psi: MTLTexture,
                        dissipation: Float,
                        statsAddress: GPUBufferAddress,
                        span: Float,
                        forces: SIMD4<Float> = .zero) {
    encoder.setComputePipelineState(pipelines.covectorPullback)
    argumentTable.setTexture(psi, index: 0)
    argumentTable.setTexture(flowMapStartVelocity, index: 1)
    argumentTable.setTexture(velocityB, index: 2)
    argumentTable.setTexture(dyeA, index: 3)
    argumentTable.setTexture(vortexField, index: 4)
    argumentTable.setTexture(turbulence.front, index: 5)
    let dragPerSpeed = Self.plumeReach > 0 ? span / (gridScale * Self.plumeReach) : 0
    argumentTable.setAddress(writeUniform(SIMD4<Float>(dissipation, dragPerSpeed, span, 0)), index: 0)
    argumentTable.setAddress(statsAddress, index: 1)
    argumentTable.setAddress(writeUniform(Self.flowMapStretchThreshold), index: 2)
    argumentTable.setAddress(writeUniform(Self.maxSpeed), index: 3)
    argumentTable.setAddress(writeUniform(forces), index: 4)
    dispatchGrid(encoder: encoder)
  }

  func predictMidStepVelocity(encoder: GPUComputeEncoder, dissipation: Float) {
    advectPsi(encoder: encoder, stepFraction: 0.5)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    covectorPullback(encoder: encoder, psi: psiB, dissipation: dissipation,
                     statsAddress: currentStretchStatsAddress + 8,
                     span: stepSinceReinit + 0.5 * frameDt * Self.advectionTimeScale)
    swap(&velocityA, &velocityB)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    gpuMark(encoder, .afterPredictorTrace)

    projectPressure(encoder: encoder, multigridCycles: Self.multigridPredictorCycles)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    gpuMark(encoder, .afterPredictorProjection)
  }

  func projectPressure(encoder: GPUComputeEncoder, multigridCycles: Int, expands: Bool = false) {
    let expansion = writeUniformArray(expansionUniforms(active: expands))
    switch solver {
    case .jacobi:
      project(encoder: encoder, jacobiIterations: jacobiIterations, expansion: expansion)
    case .pressureMultigrid:
      projectPressureMultigrid(encoder: encoder, cycles: multigridCycles, expansion: expansion)
    }
  }

  var currentStretchStatsSlot: Int { Int(frameNumber % Self.maxFramesInFlight) }

  var currentStretchStatsAddress: GPUBufferAddress {
    GPUBufferAddress(stretchStatsBuffer, offset: currentStretchStatsSlot * Self.stretchStatsStride)
  }

  func consumeStretchStats() {
    consumeSwirlReadings()
    let ptr = stretchStatsBuffer.contents() + currentStretchStatsSlot * Self.stretchStatsStride
    let stretched = ptr.load(as: UInt32.self)
    let fast = ptr.load(fromByteOffset: 4, as: UInt32.self)
    ptr.storeBytes(of: 0, as: UInt32.self)
    ptr.storeBytes(of: 0, toByteOffset: 4, as: UInt32.self)
    let dyeStray = max(ptr.load(fromByteOffset: 16, as: UInt32.self),
                       ptr.load(fromByteOffset: 20, as: UInt32.self))
    ptr.storeBytes(of: 0, toByteOffset: 16, as: UInt64.self)
    let light = ptr.load(fromByteOffset: 24, as: UInt32.self)
    ptr.storeBytes(of: 0, toByteOffset: 24, as: UInt32.self)
    if let history = taaHistoryA {
      let tiles = ((history.width + 15) / 16) * ((history.height + 15) / 16)
      pictureLight = Float(light) / (256 * Float(tiles) * Self.renderTechnicolorLampGain)
    }
    let cells = Float(gridWidth * gridHeight)
    lastStretchedFraction = Float(stretched) / cells
    lastFastFraction = Float(fast) / cells
    lastDyeStrayFraction = Float(dyeStray) / Float(dyePsiA.width * dyePsiA.height)

    statsLogCountdown -= 1
    if statsLogCountdown <= 0 {
      statsLogCountdown = 90
      let stretchedPct = lastStretchedFraction * 100
      let fastPct = lastFastFraction * 100
      let sinceReinit = framesSinceReinit
      Self.logger.info("""
        flow: stretched \(stretchedPct, format: .fixed(precision: 2))%  \
        fast \(fastPct, format: .fixed(precision: 2))%  framesSinceReinit \(sinceReinit)
        """)
    }
  }

  func shouldReinitFlowMap() -> Bool {
    if framesSinceReinit >= Self.reinitMaxInterval { return true }
    if framesSinceReinit < Self.reinitMinInterval { return false }
    return lastStretchedFraction > Self.reinitStretchFraction
  }

  func reinitFlowMap(encoder: GPUComputeEncoder) {
    encoder.setComputePipelineState(pipelines.copyRG)
    argumentTable.setTexture(velocityA, index: 0)
    argumentTable.setTexture(flowMapStartVelocity, index: 1)
    dispatchGrid(encoder: encoder)

    encoder.setComputePipelineState(pipelines.psiInit)
    argumentTable.setTexture(psiA, index: 0)
    dispatchGrid(encoder: encoder)
  }

  func project(encoder: GPUComputeEncoder, jacobiIterations: Int, expansion: GPUBufferAddress) {
    computeDivergence(encoder: encoder, expansion: expansion)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(pipelines.jacobiMerged)
    argumentTable.setTexture(pressure, index: 0)
    argumentTable.setTexture(divergenceTexture, index: 1)

    let mergedIterations = max(jacobiIterations / 2, 2)
    for _ in 0..<mergedIterations {
      dispatchGrid(encoder: encoder)
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    }

    gradientSubtract(encoder: encoder, pressure: pressure)
  }

  func computeDivergence(encoder: GPUComputeEncoder, expansion: GPUBufferAddress) {
    encoder.setComputePipelineState(pipelines.divergence)
    argumentTable.setAddress(expansion, index: 0)
    argumentTable.setTexture(velocityA, index: 0)
    argumentTable.setTexture(divergenceTexture, index: 1)

    dispatchGrid(encoder: encoder)
  }

  func gradientSubtract(encoder: GPUComputeEncoder, pressure: MTLTexture) {
    let pass = velocityPass(pipelines.gradientSubtract, packed: pipelines.gradientSubtractPacked,
                            velocity: velocityA)
    encoder.setComputePipelineState(pass.pipeline)
    argumentTable.setTexture(pressure, index: 0)
    argumentTable.setTexture(pass.texture, index: 1)
    argumentTable.setAddress(writeUniform(Self.maxSpeed), index: 0)

    dispatchGrid(encoder: encoder)
  }

  func render(encoder: GPUComputeEncoder,
              historyIn: MTLTexture,
              historyOut: MTLTexture) {
    guard let exposure = taaExposure, let grainedFrame else { return }
    encoder.setComputePipelineState(pipelines.render)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(cloudLight, index: 1)
    argumentTable.setTexture(bloomA, index: 2)
    argumentTable.setTexture(bloomMidA, index: 3)
    argumentTable.setTexture(bloomLoA, index: 4)
    argumentTable.setTexture(historyIn, index: 5)
    argumentTable.setTexture(historyOut, index: 6)
    argumentTable.setTexture(technicolorLUT, index: 7)
    argumentTable.setTexture(halationA, index: 8)
    argumentTable.setTexture(technicolorGrain, index: 9)
    argumentTable.setTexture(exposure, index: 10)
    argumentTable.setTexture(grainedFrame, index: 11)
    argumentTable.setTexture(dyeSoft, index: 12)
    argumentTable.setAddress(frameUniformsAddress, index: 0)
    argumentTable.setAddress(currentStretchStatsAddress + 24, index: 1)

    dispatchGrid(encoder: encoder, width: historyOut.width, height: historyOut.height)
  }

  func makeFrameUniforms(bass: Float, mid: Float, high: Float, audioEnergy: Float) -> FrameUniforms {
    let blendPerFrame60 = max(0.55, taaBlendFactor - audioEnergy * 0.30)
    let blend = frameDt > 0 ? pow(blendPerFrame60, frameDt * 60.0) : blendPerFrame60
    let targetCeiling = max(1, min(displayHeadroom, Self.renderTechnicolorMaxHeadroom))
    technicolorCeiling += (targetCeiling - technicolorCeiling) * (1 - exp(-frameDt / 0.5))
    return FrameUniforms(
      bass: bass, mid: mid, high: high,
      time: time, frameDt: frameDt,
      taaBlend: blend,
      historyValid: taaHistoryValid ? 1 : 0,
      bloom: Self.renderBloomStrength,
      shading: Self.renderShading,
      detail: Self.renderDetail,
      jitter: Self.renderJitter,
      thinFade: Self.renderThinFade,
      technicolorPresence: Self.renderTechnicolorPresence,
      technicolorNeutralReach: Self.renderTechnicolorNeutralReach,
      technicolorLampGain: Self.renderTechnicolorLampGain
        * (1 + (technicolorCeiling - 1) * Self.renderTechnicolorHeadroomLamp),
      technicolorCeiling: technicolorCeiling,
      technicolorTheme: SIMD4<Float>(technicolorThemeDye, 0),
      technicolorMisregistration: Self.technicolorMisregistrationShift,
      technicolorMisregistrationWarp: Self.technicolorMisregistrationWarp,
      technicolorGateWeave: technicolorGateWeave,
      technicolorGateJump: SIMD4<Float>(lowHalf: gateJump, highHalf: gateStep),
      technicolorHalation: Self.technicolorHalation,
      technicolorGrain: SIMD4<Float>(lowHalf: grainShift + gateJump,
                                     highHalf: SIMD2(Self.renderTechnicolorBreathGrain, 0)),
      technicolorDepth: SIMD4<Float>(Self.renderTechnicolorThinDepth,
                                     Self.renderTechnicolorDepthStart,
                                     Self.renderTechnicolorDepthEnd, 0),
      technicolorPrint: SIMD4<Float>(Self.renderTechnicolorPrintDensity,
                                     0.5 * Self.renderTechnicolorSharpen, 0, 0),
      technicolorSoftness: SIMD4<Float>(Self.renderTechnicolorCyanSoftness,
                                        Self.renderTechnicolorYellowSoftness,
                                        technicolorBreath,
                                        Self.renderTechnicolorBreathEdge)
    )
  }

  func runSimulationPass(encoder: GPUComputeEncoder,
                         bass: Float, mid: Float, high: Float,
                         historyIn: MTLTexture,
                         historyOut: MTLTexture) {
    let audioEnergy = min(1.0, (bass + mid + high) / 3.0)
    frameUniformsAddress = writeUniform(makeFrameUniforms(bass: bass, mid: mid, high: high,
                                                          audioEnergy: audioEnergy))
    consumeStretchStats()

    let suppress = resumeSuppressionRemaining > 0
    let dissipation = pow(Self.velocityDissipation, frameDt * 60.0)

    gpuTiming?.beginFrame(frameNumber: frameNumber)
    gpuMark(encoder, .frameStart)
    predictMidStepVelocity(encoder: encoder, dissipation: dissipation)

    advectPsi(encoder: encoder)
    swap(&psiA, &psiB)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    let forces = advanceBuoyancy()
    covectorPullback(encoder: encoder, psi: psiA, dissipation: dissipation,
                     statsAddress: currentStretchStatsAddress, span: stepSinceReinit, forces: forces)
    swap(&velocityA, &velocityB)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    injectAudioSplats(encoder: encoder, bass: bass, mid: mid, high: high, suppressed: suppress)
    driveSwirls(encoder: encoder)
    gpuMark(encoder, .afterFlowStep)

    projectPressure(encoder: encoder, multigridCycles: Self.multigridFinalCycles, expands: true)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    framesSinceReinit += 1
    if shouldReinitFlowMap() {
      reinitFlowMap(encoder: encoder)
      framesSinceReinit = 0
      stepSinceReinit = 0
      encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    }
    gpuMark(encoder, .afterProjection)

    smoothDyeVelocity(encoder: encoder)
    findVortices(encoder: encoder)
    stirDyeVelocity(encoder: encoder)
    gpuMark(encoder, .afterVortices)

    advectDyeThroughMap(encoder: encoder)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    gpuMark(encoder, .afterDyeMap)

    let dyeDecay = min(Self.dyeDissipation + bass * 0.004 + mid * 0.003, 0.997)
    diffuseDye(encoder: encoder, bass: bass, mid: mid, decay: pow(dyeDecay, frameDt * 60.0))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
    gpuMark(encoder, .afterDyeDiffuse)

    runBloomPasses(encoder: encoder, bass: bass, mid: mid)
    gpuMark(encoder, .afterBloom)
    runHalationPasses(encoder: encoder, history: historyIn)
    gpuMark(encoder, .afterHalation)
    lightCloud(encoder: encoder)
    gpuMark(encoder, .afterCloud)

    softenDye(encoder: encoder)
    render(encoder: encoder, historyIn: historyIn, historyOut: historyOut)
    gpuMark(encoder, .afterRender)
  }

  func dispatchGrid(encoder: GPUComputeEncoder, width: Int? = nil, height: Int? = nil) {
    let dispatchWidth = width ?? gridWidth
    let dispatchHeight = height ?? gridHeight
    let threadGroupSize = MTLSize(width: 16, height: 16, depth: 1)
    let gridDimensions = MTLSize(width: dispatchWidth, height: dispatchHeight, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: gridDimensions,
                            threadsPerThreadgroup: threadGroupSize)
  }
}

#endif
