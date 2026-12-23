//
//  GameOfLifeRenderer+Extensions.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/12/26.
//

#if !targetEnvironment(simulator)
import Metal
import os

extension GameOfLifeRenderer {
  nonisolated static func createPipelines(device: MTLDevice, compiler: GPUPipelineCompiler) -> Pipelines? {
    guard let library = device.makeDefaultLibrary() else {
      gameOfLifeLogger.error("Failed to create default Metal library")
      return nil
    }

    func makePipeline(_ name: String) -> MTLComputePipelineState? {
      Self.makePipeline(name, library: library, compiler: compiler)
    }

    guard let step = makePipeline("gameOfLifeStep"),
          let render = makePipeline("gameOfLifeRender"),
          let press = makePipeline("gameOfLifePress"),
          let gapStep = makePipeline("gameOfLifeGapStep"),
          let lineLoad = makePipeline("gameOfLifeLineLoad"),
          let warmth = makePipeline("gameOfLifeWarmth"),
          let cellResponse = makePipeline("gameOfLifeCellResponse"),
          let bendGather = makePipeline("gameOfLifeBendGather"),
          let bendFilter = makePipeline("gameOfLifeBendFilter"),
          let bendApply = makePipeline("gameOfLifeBendApply") else {
      return nil
    }
    return Pipelines(step: step, render: render, press: press, gapStep: gapStep, lineLoad: lineLoad,
                     warmth: warmth, cellResponse: cellResponse, bendGather: bendGather, bendFilter: bendFilter,
                     bendApply: bendApply)
  }

  static func createSimTextures(device: MTLDevice, width: Int, height: Int) -> (a: MTLTexture, b: MTLTexture)? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rg8Unorm,
      width: width,
      height: height,
      mipmapped: false
    )
    desc.usage = [.shaderRead, .shaderWrite]
    desc.storageMode = .shared

    guard let simA = device.makeTexture(descriptor: desc),
          let simB = device.makeTexture(descriptor: desc) else {
      return nil
    }
    return (simA, simB)
  }

  struct WarmUpTextures {
    let simA: MTLTexture
    let simB: MTLTexture
    let display: MTLTexture
    let gapA: MTLTexture
    let gapB: MTLTexture
    let press: MTLTexture
    let lineLoad: MTLTexture
    let warmthA: MTLTexture
    let warmthB: MTLTexture
    let bendCoarse: MTLTexture
    let bendDelta: MTLTexture
    let response: MTLTexture
  }

  func makeWarmUpTextures() -> WarmUpTextures? {
    let simDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rg8Unorm,
      width: 64,
      height: 64,
      mipmapped: false
    )
    simDesc.usage = [.shaderRead, .shaderWrite]
    simDesc.storageMode = .shared

    let displayDesc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: 256,
      height: 256,
      mipmapped: false
    )
    displayDesc.usage = [.shaderRead, .shaderWrite]
    displayDesc.storageMode = .private

    guard let dummySimA = device.makeTexture(descriptor: simDesc),
          let dummySimB = device.makeTexture(descriptor: simDesc),
          let dummyDisplay = device.makeTexture(descriptor: displayDesc),
          let ripple = Self.createRippleTextures(device: device, width: 64 * Self.rippleTexelsPerCell,
                                                 height: 64 * Self.rippleTexelsPerCell),
          let lineLoad = Self.createLineLoadTexture(device: device, length: 64) else {
      return nil
    }
    return WarmUpTextures(simA: dummySimA, simB: dummySimB, display: dummyDisplay,
                          gapA: ripple.gapA, gapB: ripple.gapB, press: ripple.press, lineLoad: lineLoad,
                          warmthA: ripple.warmthA, warmthB: ripple.warmthB,
                          bendCoarse: ripple.bendCoarse, bendDelta: ripple.bendDelta, response: ripple.response)
  }

  func warmUpGPU() {
    guard let textures = makeWarmUpTextures() else { return }

    residencySet.addAllocation(textures.simA)
    residencySet.addAllocation(textures.simB)
    residencySet.addAllocation(textures.display)
    residencySet.addAllocation(textures.gapA)
    residencySet.addAllocation(textures.gapB)
    residencySet.addAllocation(textures.press)
    residencySet.addAllocation(textures.lineLoad)
    residencySet.addAllocation(textures.warmthA)
    residencySet.addAllocation(textures.warmthB)
    residencySet.addAllocation(textures.bendCoarse)
    residencySet.addAllocation(textures.bendDelta)
    residencySet.addAllocation(textures.response)
    residencySet.commit()

    let warmupFrame: UInt64 = 1
    let frameIndex = Int(warmupFrame % Self.maxFramesInFlight)
    let allocator = commandAllocators[frameIndex]
    currentUniformBuffer = uniformBuffers[frameIndex]
    allocator.reset()
    uniformOffset = 0

    commandBuffer.beginCommandBuffer(allocator: allocator)
    commandBuffer.useResidencySet(residencySet)
    guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
    encoder.setArgumentTable(argumentTable)

    encodeWarmUpPasses(encoder: encoder, textures: textures)

    encoder.endEncoding()
    commandBuffer.endCommandBuffer()
    commandQueue.commit(commandBuffer, signaling: sharedEvent, value: warmupFrame)
    frameNumber = warmupFrame

    sharedEvent.wait(untilSignaledValue: warmupFrame, timeoutMS: 1000)
    residencySet.removeAllocation(textures.simA)
    residencySet.removeAllocation(textures.simB)
    residencySet.removeAllocation(textures.display)
    residencySet.removeAllocation(textures.gapA)
    residencySet.removeAllocation(textures.gapB)
    residencySet.removeAllocation(textures.press)
    residencySet.removeAllocation(textures.lineLoad)
    residencySet.removeAllocation(textures.warmthA)
    residencySet.removeAllocation(textures.warmthB)
    residencySet.removeAllocation(textures.bendCoarse)
    residencySet.removeAllocation(textures.bendDelta)
    residencySet.removeAllocation(textures.response)
    residencySet.commit()
  }

  func encodeWarmUpPasses(encoder: GPUComputeEncoder, textures: WarmUpTextures) {
    let params = GameOfLifeParams(
      bass: 0, mid: 0,
      simWidth: 64, simHeight: 64,
      frameCount: 0, spawnRate: 0
    )

    encoder.setComputePipelineState(stepPipeline)
    argumentTable.setTexture(textures.simA, index: 0)
    argumentTable.setTexture(textures.simB, index: 1)
    argumentTable.setTexture(textures.response, index: 2)
    argumentTable.setTexture(textures.lineLoad, index: 3)
    argumentTable.setAddress(writeUniform(params), index: 0)
    let simTG = MTLSize(width: 16, height: 16, depth: 1)
    let simGroups = MTLSize(width: (textures.simA.width + 15) / 16, height: (textures.simA.height + 15) / 16,
                            depth: 1)
    encoder.dispatchThreadgroups(threadgroupsPerGrid: simGroups, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encodeRippleWarmUpPasses(encoder: encoder, textures: textures)
    encodeCellResponseWarmUp(encoder: encoder, textures: textures)

    encoder.setComputePipelineState(lineLoadPipeline)
    argumentTable.setTexture(textures.simB, index: 0)
    argumentTable.setTexture(textures.lineLoad, index: 1)
    argumentTable.setAddress(writeUniform(params), index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: 64, height: 3, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 1, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(renderPipeline)
    argumentTable.setTexture(textures.simB, index: 0)
    argumentTable.setTexture(textures.display, index: 1)
    argumentTable.setTexture(textures.gapB, index: 2)
    argumentTable.setTexture(textures.lineLoad, index: 3)
    argumentTable.setTexture(textures.warmthB, index: 4)
    argumentTable.setTexture(viewTables.offTable, index: 5)
    argumentTable.setTexture(viewTables.onTable, index: 6)
    argumentTable.setTexture(textures.response, index: 7)
    argumentTable.setAddress(writeUniform(params), index: 0)
    let renderTG = MTLSize(width: 16, height: 16, depth: 1)
    let renderGrid = MTLSize(width: textures.display.width, height: textures.display.height, depth: 1)
    encoder.dispatchThreads(threadsPerGrid: renderGrid, threadsPerThreadgroup: renderTG)
  }

  func encodeRippleWarmUpPasses(encoder: GPUComputeEncoder, textures: WarmUpTextures) {
    let simTG = MTLSize(width: 16, height: 16, depth: 1)
    let simGrid = MTLSize(width: textures.gapA.width, height: textures.gapA.height, depth: 1)
    let coarseGrid = MTLSize(width: textures.bendCoarse.width, height: textures.bendCoarse.height, depth: 1)
    let rippleParams = GameOfLifeRippleParams(rippleDt: Self.rippleStepSeconds,
                                              gridWidth: UInt32(textures.gapA.width),
                                              gridHeight: UInt32(textures.gapA.height))
    let rippleAddress = writeUniform(rippleParams)

    encoder.setComputePipelineState(pressPipeline)
    argumentTable.setTexture(textures.press, index: 0)
    argumentTable.setAddress(rippleAddress, index: 0)
    encoder.dispatchThreads(threadsPerGrid: simGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(gapStepPipeline)
    argumentTable.setTexture(textures.gapA, index: 0)
    argumentTable.setTexture(textures.press, index: 1)
    argumentTable.setTexture(textures.gapB, index: 2)
    argumentTable.setAddress(rippleAddress, index: 0)
    encoder.dispatchThreads(threadsPerGrid: simGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(bendGatherPipeline)
    argumentTable.setTexture(textures.gapB, index: 0)
    argumentTable.setTexture(textures.press, index: 1)
    argumentTable.setTexture(textures.bendCoarse, index: 2)
    argumentTable.setAddress(rippleAddress, index: 0)
    encoder.dispatchThreads(threadsPerGrid: coarseGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(bendFilterPipeline)
    argumentTable.setTexture(textures.bendCoarse, index: 0)
    argumentTable.setTexture(textures.bendDelta, index: 1)
    argumentTable.setAddress(rippleAddress, index: 0)
    argumentTable.setAddress(writeUniformArray(bendKernel.weights), index: 1)
    encoder.dispatchThreads(threadsPerGrid: coarseGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(bendApplyPipeline)
    argumentTable.setTexture(textures.gapB, index: 0)
    argumentTable.setTexture(textures.bendDelta, index: 1)
    argumentTable.setTexture(textures.gapA, index: 2)
    argumentTable.setAddress(rippleAddress, index: 0)
    encoder.dispatchThreads(threadsPerGrid: simGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    encoder.setComputePipelineState(warmthPipeline)
    argumentTable.setTexture(textures.warmthA, index: 0)
    argumentTable.setTexture(textures.warmthB, index: 1)
    argumentTable.setAddress(rippleAddress, index: 0)
    encoder.dispatchThreads(threadsPerGrid: simGrid, threadsPerThreadgroup: simTG)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  func encodeCellResponseWarmUp(encoder: GPUComputeEncoder, textures: WarmUpTextures) {
    let cellParams = GameOfLifeParams(bass: 0, mid: 0, simWidth: UInt32(textures.response.width),
                                      simHeight: UInt32(textures.response.height), frameCount: 0, spawnRate: 0)
    encoder.setComputePipelineState(cellResponsePipeline)
    argumentTable.setTexture(textures.gapA, index: 0)
    argumentTable.setTexture(textures.warmthB, index: 1)
    argumentTable.setTexture(textures.response, index: 2)
    argumentTable.setAddress(writeUniform(cellParams), index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: textures.response.width,
                                                    height: textures.response.height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }

  @concurrent
  nonisolated static func warmLookupTables() async {
    _ = PlateBendKernel.reference
    _ = GameOfLifeGun.frames
  }

  func seedInitialState() {
    guard let simA else { return }
    gun = GameOfLifeGunState()
    if frameNumber > 0 {
      let targetValue = frameNumber
      let signaled = sharedEvent.signaledValue
      if signaled < targetValue {
        sharedEvent.wait(untilSignaledValue: targetValue, timeoutMS: 1000)
      }
    }
    let gridWidth = simWidth
    let gridHeight = simHeight
    var pixels = [UInt8](repeating: 0, count: gridWidth * gridHeight * 2)

    for row in 0..<gridHeight {
      for column in 0..<gridWidth {
        let idx = (row * gridWidth + column) * 2
        let hash = UInt32(truncatingIfNeeded: column) &* 374761393
          &+ UInt32(truncatingIfNeeded: row) &* 668265263 &+ 12345
        let rng = Float((hash ^ (hash >> 13)) &* 1274126177 & 0x00FFFFFF) / Float(0x00FFFFFF)
        if rng < 0.25 {
          pixels[idx] = 255
          pixels[idx + 1] = 0
        }
      }
    }

    let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                           size: MTLSize(width: gridWidth, height: gridHeight, depth: 1))
    simA.replace(region: region, mipmapLevel: 0, withBytes: &pixels, bytesPerRow: gridWidth * 2)
  }
}

#endif
