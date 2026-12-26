//
//  TechnicolorGasRenderer+Bloom.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/15/26.
//

#if !targetEnvironment(simulator)
import Metal

extension TechnicolorGasRenderer {
  static let bloomStepCount: Int = 4

  func encodeBloom(step: Int, encoder: GPUComputeEncoder, bass: Float, mid: Float) {
    switch step {
    case 0: bloomThresholdBlurH(encoder: encoder, dst: bloomB, size: Self.bloomSize, bass: bass, mid: mid)
    case 1: blurBloomV(encoder: encoder, src: bloomB, dst: bloomA, size: Self.bloomSize)
    case 2: bloomDownsample(encoder: encoder, src: bloomA, dst: bloomMidA, dstSize: Self.bloomSizeMid)
    case 3: bloomDownsample(encoder: encoder, src: bloomMidA, dst: bloomLoA, dstSize: Self.bloomSizeLo)
    default: break
    }
  }

  func bloomThresholdBlurH(encoder: GPUComputeEncoder,
                           dst: MTLTexture,
                           size: Int,
                           bass: Float,
                           mid: Float) {
    encoder.setComputePipelineState(pipelines.bloomThresholdBlurH)
    argumentTable.setTexture(dyeA, index: 0)
    argumentTable.setTexture(dst, index: 1)
    let threshold: Float = max(0.50, 1.21 - bass * 0.57 - mid * 0.21)
    argumentTable.setAddress(writeUniform(threshold), index: 0)
    dispatchGrid(encoder: encoder, width: size, height: size)
  }

  func blurBloomV(encoder: GPUComputeEncoder,
                  src: MTLTexture,
                  dst: MTLTexture,
                  size: Int) {
    encoder.setComputePipelineState(pipelines.blurV)
    argumentTable.setTexture(src, index: 0)
    argumentTable.setTexture(dst, index: 1)
    dispatchGrid(encoder: encoder, width: size, height: size)
  }

  func bloomDownsample(encoder: GPUComputeEncoder,
                       src: MTLTexture,
                       dst: MTLTexture,
                       dstSize: Int) {
    encoder.setComputePipelineState(pipelines.bloomDownsample)
    argumentTable.setTexture(src, index: 0)
    argumentTable.setTexture(dst, index: 1)
    dispatchGrid(encoder: encoder, width: dstSize, height: dstSize)
  }
}

#endif
