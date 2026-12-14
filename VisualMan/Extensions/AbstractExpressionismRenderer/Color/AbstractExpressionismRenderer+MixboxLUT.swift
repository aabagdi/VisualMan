//
//  AbstractExpressionismRenderer+MixboxLUT.swift
//  VisualMan
//
//  Created on 11/2/26.
//

#if !targetEnvironment(simulator)
import Foundation
import Metal
import os
import UIKit

extension AbstractExpressionismRenderer {
  nonisolated static func makeMixboxLUTPixels() -> [UInt8]? {
    guard let png = NSDataAsset(name: "mixbox_lut")?.data else {
      logger.error("mixbox_lut data asset is missing from the asset catalog")
      return nil
    }
    guard var pixels = decodeMixboxPNG(png) else { return nil }
    orientMixboxLUT(&pixels)
    return pixels
  }

  static func makeMixboxLUT(device: MTLDevice, pixels: [UInt8]) -> MTLTexture? {
    let size = lutSize
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
    desc.usage = .shaderRead
    desc.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: desc) else {
      logger.error("Could not create the Mixbox LUT texture")
      return nil
    }
    pixels.withUnsafeBytes { buf in
      texture.replace(region: MTLRegionMake2D(0, 0, size, size),
                      mipmapLevel: 0,
                      withBytes: buf.baseAddress!,
                      bytesPerRow: size * 4)
    }
    return texture
  }

  nonisolated private static let lutSize = 512
  nonisolated private static let chunkIHDR: [UInt8] = Array("IHDR".utf8)
  nonisolated private static let chunkIDAT: [UInt8] = Array("IDAT".utf8)
  nonisolated private static let chunkIEND: [UInt8] = Array("IEND".utf8)

  nonisolated private static func decodeMixboxPNG(_ png: Data) -> [UInt8]? {
    let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    guard png.count > 8, Array(png.prefix(8)) == signature else {
      logger.error("Mixbox LUT is not a PNG")
      return nil
    }
    var idat = Data()
    var headerOK = false
    var offset = 8
    while offset + 8 <= png.count {
      let length = Int(readUInt32(png, offset))
      let type = Array(png[(offset + 4)..<(offset + 8)])
      let body = (offset + 8)..<(offset + 8 + length)
      guard body.upperBound <= png.count else { break }
      if type == chunkIHDR {
        let width = Int(readUInt32(png, body.lowerBound))
        let height = Int(readUInt32(png, body.lowerBound + 4))
        let bitDepth = png[body.lowerBound + 8]
        let colourType = png[body.lowerBound + 9]
        let interlace = png[body.lowerBound + 12]
        headerOK = (width == lutSize && height == lutSize && bitDepth == 8
                    && colourType == 6 && interlace == 0)
        if !headerOK {
          logger.error("""
            Mixbox LUT layout unexpected: \(width)x\(height) depth \(bitDepth) \
            type \(colourType) interlace \(interlace)
            """)
          return nil
        }
      } else if type == chunkIDAT {
        idat.append(png[body])
      } else if type == chunkIEND {
        break
      }
      offset = body.upperBound + 4
    }
    guard headerOK, idat.count > 6 else {
      logger.error("Mixbox LUT PNG has no usable image data")
      return nil
    }

    let deflate = idat.subdata(in: 2..<(idat.count - 4))
    guard let raw = try? (deflate as NSData).decompressed(using: .zlib) as Data else {
      logger.error("Could not inflate the Mixbox LUT")
      return nil
    }
    return unfilterPNGRows(raw)
  }

  nonisolated private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
    (UInt32(data[offset]) << 24) | (UInt32(data[offset + 1]) << 16)
      | (UInt32(data[offset + 2]) << 8) | UInt32(data[offset + 3])
  }

  nonisolated private static func unfilterPNGRows(_ raw: Data) -> [UInt8]? {
    let size = lutSize
    let stride = size * 4
    guard raw.count >= (stride + 1) * size else {
      logger.error("Mixbox LUT inflated to \(raw.count) bytes, expected \((stride + 1) * size)")
      return nil
    }
    var out = [UInt8](repeating: 0, count: stride * size)
    let src = [UInt8](raw)
    var pos = 0
    for row in 0..<size {
      let filter = src[pos]; pos += 1
      let rowStart = row * stride
      let prevStart = rowStart - stride
      for byteIndex in 0..<stride {
        let filteredByte = src[pos + byteIndex]
        let left = byteIndex >= 4 ? Int(out[rowStart + byteIndex - 4]) : 0
        let above = row > 0 ? Int(out[prevStart + byteIndex]) : 0
        let upperLeft = (byteIndex >= 4 && row > 0) ? Int(out[prevStart + byteIndex - 4]) : 0
        let predictor: Int
        switch filter {
        case 0: predictor = 0
        case 1: predictor = left
        case 2: predictor = above
        case 3: predictor = (left + above) / 2
        default:
          let paethEstimate = left + above - upperLeft
          let leftDistance = abs(paethEstimate - left)
          let aboveDistance = abs(paethEstimate - above)
          let upperLeftDistance = abs(paethEstimate - upperLeft)
          predictor = (leftDistance <= aboveDistance && leftDistance <= upperLeftDistance)
            ? left : (aboveDistance <= upperLeftDistance ? above : upperLeft)
        }
        out[rowStart + byteIndex] = UInt8((Int(filteredByte) + predictor) & 0xFF)
      }
      pos += stride
    }
    return out
  }

  nonisolated private static func orientMixboxLUT(_ pixels: inout [UInt8]) {
    let size = lutSize
    let bytesPerRow = size * 4
    let bottomLeftBlue = pixels[(size - 1) * bytesPerRow + 2]
    if pixels[2] < 26 && bottomLeftBlue >= 26 {
      var flipped = [UInt8](repeating: 0, count: pixels.count)
      for row in 0..<size {
        let sourceStart = (size - 1 - row) * bytesPerRow
        let destinationStart = row * bytesPerRow
        flipped.replaceSubrange(destinationStart..<(destinationStart + bytesPerRow),
                                with: pixels[sourceStart..<(sourceStart + bytesPerRow)])
      }
      pixels = flipped
      logger.info("Mixbox LUT rows were bottom-up; flipped to top-left origin")
    }
    let ultramarineOffset = 128 * bytesPerRow + 326 * 4
    let topLeft = "(\(pixels[0]),\(pixels[1]),\(pixels[2]))"
    let ultraRed = pixels[ultramarineOffset]
    let ultraGreen = pixels[ultramarineOffset + 1]
    let ultraBlue = pixels[ultramarineOffset + 2]
    let ultra = "(\(ultraRed),\(ultraGreen),\(ultraBlue))"
    logger.info("Mixbox LUT check: top-left=\(topLeft) ultramarine texel=\(ultra)")
  }
}

#endif
