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

  static let headOnOffTable: [UInt8] = [
    73, 40, 2, 255, 68, 35, 0, 255, 64, 31, 0, 255, 58, 27, 0, 255, 53, 22, 0, 255,
    47, 17, 0, 255, 41, 12, 0, 255, 35, 8, 0, 255, 30, 5, 0, 255, 24, 3, 0, 255,
    19, 1, 0, 255, 15, 1, 0, 255, 11, 0, 0, 255, 8, 0, 0, 255, 6, 0, 1, 255,
    4, 0, 1, 255, 3, 0, 3, 255, 2, 0, 7, 255, 1, 0, 21, 255, 0, 5, 50, 255,
    0, 49, 97, 255, 33, 119, 142, 255, 120, 184, 151, 255, 191, 226, 130, 255, 247, 248, 94, 255,
    255, 255, 35, 255, 255, 255, 0, 255, 255, 250, 0, 255, 255, 239, 0, 255, 255, 225, 0, 255,
    255, 207, 0, 255, 255, 186, 0, 255, 255, 164, 0, 255, 255, 140, 0, 255, 255, 114, 0, 255,
    255, 86, 40, 255, 255, 55, 72, 255, 255, 0, 94, 255, 255, 0, 111, 255, 237, 0, 124, 255,
    209, 0, 134, 255, 180, 0, 141, 255, 149, 0, 144, 255, 115, 49, 145, 255, 71, 76, 142, 255,
    0, 98, 137, 255, 0, 119, 128, 255, 0, 139, 118, 255, 0, 158, 105, 255,
  ]
  static let headOnOnTable: [UInt8] = [
    76, 43, 4, 255, 72, 39, 1, 255, 68, 35, 0, 255, 63, 30, 0, 255, 58, 26, 0, 255,
    53, 22, 0, 255, 47, 17, 0, 255, 42, 13, 0, 255, 36, 9, 0, 255, 31, 5, 0, 255,
    26, 3, 0, 255, 21, 2, 0, 255, 16, 1, 0, 255, 12, 0, 0, 255, 8, 0, 0, 255,
    5, 0, 1, 255, 3, 0, 2, 255, 2, 0, 3, 255, 2, 0, 4, 255, 1, 0, 6, 255,
    1, 0, 10, 255, 1, 0, 15, 255, 1, 0, 22, 255, 0, 1, 32, 255, 0, 6, 47, 255,
    0, 23, 68, 255, 0, 51, 96, 255, 0, 91, 127, 255, 69, 146, 149, 255, 151, 204, 145, 255,
    243, 246, 97, 255, 255, 255, 0, 255, 255, 238, 0, 255, 255, 206, 0, 255, 255, 170, 0, 255,
    255, 134, 0, 255, 255, 98, 16, 255, 255, 59, 69, 255, 255, 0, 95, 255, 255, 0, 114, 255,
    228, 0, 128, 255, 197, 0, 138, 255, 165, 0, 143, 255, 130, 34, 145, 255, 90, 66, 143, 255,
    5, 91, 139, 255, 0, 113, 131, 255, 0, 134, 121, 255, 0, 153, 108, 255,
  ]

  static func makeViewTables(device: MTLDevice) -> GameOfLifeViewTables? {
    let tables = makeViewTables(device: device, data: NSDataAsset(name: "stn_view_table")?.data)
    if tables?.isLoaded == false {
      assertionFailure("stn_view_table data asset is missing or has the wrong size")
      gameOfLifeLogger.error("stn_view_table asset missing or wrong size; using the head-on slice, tilt is off")
    }
    return tables
  }

  static func makeViewTables(device: MTLDevice, data asset: Data?) -> GameOfLifeViewTables? {
    let tableBytes = viewTableGaps * viewTableDirections * viewTableDirections * 4
    let data = asset?.count == tableBytes * 2 ? asset : nil

    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba8Unorm
    desc.width = viewTableGaps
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
    (data ?? Data(headOnOffTable + headOnOnTable)).withUnsafeBytes { buffer in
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
