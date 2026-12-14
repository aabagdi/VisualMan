//
//  AbstractExpressionismRenderer+Film.swift
//  VisualMan
//
//  Created on 11/25/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd

extension AbstractExpressionismRenderer {
  func renderFilm(encoder: GPUComputeEncoder,
                  heightWet: MTLTexture, flux: MTLTexture, base: MTLTexture,
                  params: AbExParams, region: CanvasRegion) {
    let cells = region.halved
    guard cells.width > 0, cells.height > 0 else { return }
    let haloMinX = max(cells.originX - 1, 0)
    let haloMinY = max(cells.originY - 1, 0)
    let cellsMaxX = cells.originX + cells.width
    let cellsMaxY = cells.originY + cells.height
    let bounds = SIMD4<UInt32>(UInt32(cells.originX), UInt32(cells.originY), UInt32(cellsMaxX), UInt32(cellsMaxY))

    encoder.setComputePipelineState(filmPipeline)
    argumentTable.setTexture(heightWet, index: 0)
    argumentTable.setTexture(flux, index: 1)
    argumentTable.setTexture(base, index: 2)
    argumentTable.setAddress(writeUniform(params), index: 0)
    argumentTable.setAddress(writeUniform(SIMD2<UInt32>(UInt32(haloMinX), UInt32(haloMinY))), index: 1)
    argumentTable.setAddress(writeUniform(bounds), index: 2)
    dispatch(encoder: encoder, pipeline: filmPipeline, width: cellsMaxX - haloMinX, height: cellsMaxY - haloMinY)
  }
}

#endif
