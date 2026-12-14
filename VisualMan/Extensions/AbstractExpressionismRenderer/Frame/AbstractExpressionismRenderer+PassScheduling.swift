//
//  AbstractExpressionismRenderer+PassScheduling.swift
//  VisualMan
//
//  Created on 11/3/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd

extension AbstractExpressionismRenderer {
  func runPendingResample(encoder: GPUComputeEncoder, tex: PingPongTextures) {
    guard pendingResample,
          let cSrc = resampleColorSrc, let hwSrc = resampleHeightWetSrc,
          let dSrc = resampleDryColorSrc, let sSrc = resampleSubstrateSrc else { return }
    renderResample(encoder: encoder,
                   colorSrc: cSrc, colorDst: tex.colorIn,
                   hwSrc: hwSrc, hwDst: tex.hwIn,
                   drySrc: dSrc, dryDst: tex.dryColorIn,
                   subSrc: sSrc, subDst: tex.substrateIn,
                   velDst: tex.velocityIn, baseDst: tex.base)
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)

    for sourceTexture in [cSrc, hwSrc, dSrc, sSrc] {
      pendingTextureReleases.append((frame: frameNumber, texture: sourceTexture))
    }
    resampleColorSrc = nil; resampleHeightWetSrc = nil
    resampleDryColorSrc = nil; resampleSubstrateSrc = nil
    pendingResample = false
    fullCanvasFramesRemaining = 2
  }

  func shouldSkipPaint(split strokesThisFrame: SplitStrokes,
                       fullCanvas: Bool, isClearing: Bool) -> Bool {
    guard !lastFrameSkippedPaint,
          !fullCanvas, !isClearing, !isFirstFrame, !pendingResample,
          strokesThisFrame.isEmpty,
          animatingStrokes.isEmpty,
          framesSinceSmear > 12 else { return false }
    return frameDt + skippedPaintDt < 0.05
  }

  func encodeComposeOnly(encoder: GPUComputeEncoder,
                         tex: PingPongTextures, params: AbExParams) {
    skippedPaintDt += frameDt
    framesSinceSmear += 1
    recordSmearBounds([])
    gpuTiming?.markSkippedPaint()
    gpuMark(encoder, .frameStart)
    renderCompose(encoder: encoder,
                  color: tex.colorIn, heightWet: tex.hwIn,
                  dryColor: tex.dryColorIn, substrate: tex.substrateIn,
                  output: tex.display, params: params)
    gpuMark(encoder, .afterCompose)
  }

  static let smearDirtyFrames = 14
  static let smearRegionPad: Float = 0.04
  static let smearReadMargin: Float = 0.05

  func recordSmearBounds(_ strokes: [AbExStroke]) {
    let bounds = strokes.map(strokeAabb).reduce(SIMD4<Float>(1, 0, 1, 0)) { acc, strokeBounds in
      SIMD4(min(acc.x, strokeBounds.x), max(acc.y, strokeBounds.y),
            min(acc.z, strokeBounds.z), max(acc.w, strokeBounds.w))
    }
    smearDirtyHistory.append(bounds)
    if smearDirtyHistory.count > Self.smearDirtyFrames {
      smearDirtyHistory.removeFirst(smearDirtyHistory.count - Self.smearDirtyFrames)
    }
  }

  private func smearBoundsUV() -> SIMD4<Float>? {
    var uvBounds = SIMD4<Float>(1, 0, 1, 0)
    for frameBounds in smearDirtyHistory where frameBounds.x < frameBounds.y {
      uvBounds = SIMD4(min(uvBounds.x, frameBounds.x), max(uvBounds.y, frameBounds.y),
                       min(uvBounds.z, frameBounds.z), max(uvBounds.w, frameBounds.w))
    }
    return (uvBounds.x < uvBounds.y && uvBounds.z < uvBounds.w) ? uvBounds : nil
  }

  private func pixelRegion(_ uvBounds: SIMD4<Float>, pad: Float,
                           clip: CanvasRegion) -> CanvasRegion? {
    let size = Float(canvasSize)
    var minX = Int(((uvBounds.x - pad) * size).rounded(.down))
    var maxX = Int(((uvBounds.y + pad) * size).rounded(.up))
    var minY = Int(((uvBounds.z - pad) * size).rounded(.down))
    var maxY = Int(((uvBounds.w + pad) * size).rounded(.up))
    minX = max(clip.originX, minX - (minX & 1)); minY = max(clip.originY, minY - (minY & 1))
    maxX = min(clip.originX + clip.width, maxX + (maxX & 1))
    maxY = min(clip.originY + clip.height, maxY + (maxY & 1))
    guard maxX > minX, maxY > minY else { return nil }
    return CanvasRegion(originX: minX, originY: minY, width: maxX - minX, height: maxY - minY)
  }

  func smearPassRegion(within region: CanvasRegion) -> CanvasRegion? {
    guard let uvBounds = smearBoundsUV() else { return nil }
    return pixelRegion(uvBounds, pad: Self.smearRegionPad, clip: region)
  }

  func copyForSmearPass(encoder: GPUComputeEncoder, tex: PingPongTextures) {
    guard let uvBounds = smearBoundsUV() else { return }
    let whole = CanvasRegion(originX: 0, originY: 0, width: canvasSize, height: canvasSize)
    guard let copy = pixelRegion(uvBounds, pad: Self.smearRegionPad + Self.smearReadMargin,
                                 clip: whole) else { return }
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .blit)
    func copyRect(_ src: MTLTexture, _ dst: MTLTexture, _ region: CanvasRegion) {
      let copyWidth = min(region.width, src.width - region.originX)
      let copyHeight = min(region.height, src.height - region.originY)
      guard copyWidth > 0, copyHeight > 0 else { return }
      let origin = MTLOrigin(x: region.originX, y: region.originY, z: 0)
      encoder.copy(sourceTexture: src, sourceSlice: 0, sourceLevel: 0,
                   sourceOrigin: origin,
                   sourceSize: MTLSize(width: copyWidth, height: copyHeight, depth: 1),
                   destinationTexture: dst, destinationSlice: 0, destinationLevel: 0,
                   destinationOrigin: origin)
    }
    copyRect(tex.colorOut, tex.colorMid, copy)
    copyRect(tex.hwOut, tex.hwMid, copy.halved)
    copyRect(tex.dryColorOut, tex.dryColorMid, copy.halved)
    copyRect(tex.substrateOut, tex.substrateMid, copy.halved)
    encoder.barrier(afterEncoderStages: .blit, beforeEncoderStages: .dispatch)
  }
}

#endif
