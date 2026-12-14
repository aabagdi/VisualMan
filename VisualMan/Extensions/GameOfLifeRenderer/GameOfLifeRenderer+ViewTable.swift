//
//  GameOfLifeRenderer+ViewTable.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import Metal
import os
import UIKit

struct GameOfLifeViewTables {
  let offTable: MTLTexture
  let onTable: MTLTexture
  let isLoaded: Bool
}

extension GameOfLifeRenderer {
  static let viewTableGaps = Int(GAME_OF_LIFE_VIEW_GAPS)
  static let viewTableDirections = Int(GAME_OF_LIFE_VIEW_DIRECTIONS)

  static func makeViewTables(device: MTLDevice) -> GameOfLifeViewTables? {
    let tables = makeViewTables(device: device, data: NSDataAsset(name: "stn_view_table")?.data)
    if tables?.isLoaded == false {
      assertionFailure("stn_view_table data asset is missing or has the wrong size")
      gameOfLifeLogger.error("stn_view_table data asset is missing or has the wrong size; tilt shift is off")
    }
    return tables
  }

  static func makeViewTables(device: MTLDevice, data asset: Data?) -> GameOfLifeViewTables? {
    let tableBytes = viewTableGaps * viewTableDirections * viewTableDirections * 4
    let data = asset?.count == tableBytes * 2 ? asset : nil

    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba8Unorm
    desc.width = data == nil ? 1 : viewTableGaps
    desc.height = data == nil ? 1 : viewTableDirections
    desc.depth = data == nil ? 1 : viewTableDirections
    desc.usage = .shaderRead
    desc.storageMode = .shared
    guard let offTable = device.makeTexture(descriptor: desc),
          let onTable = device.makeTexture(descriptor: desc) else {
      return nil
    }

    let length = desc.width * desc.height * desc.depth * 4
    let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                           size: MTLSize(width: desc.width, height: desc.height, depth: desc.depth))
    (data ?? Data(count: length * 2)).withUnsafeBytes { buffer in
      guard let base = buffer.baseAddress else { return }
      for (index, texture) in [offTable, onTable].enumerated() {
        texture.replace(region: region, mipmapLevel: 0, slice: 0,
                        withBytes: base + index * length,
                        bytesPerRow: desc.width * 4, bytesPerImage: desc.width * desc.height * 4)
      }
    }
    return GameOfLifeViewTables(offTable: offTable, onTable: onTable, isLoaded: data != nil)
  }
}

#endif
