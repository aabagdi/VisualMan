//
//  DisplayDensity.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import UIKit

enum DisplayDensity {
  nonisolated static let phonePixelsPerInch: Float = 460
  nonisolated static let phoneMiniPixelsPerInch: Float = 476
  nonisolated static let phoneStandardPixelsPerInch: Float = 326
  nonisolated static let padPixelsPerInch: Float = 264
  nonisolated static let padMiniPixelsPerInch: Float = 326
  nonisolated static let phoneMiniNativeSize = CGSize(width: 1080, height: 2340)
  nonisolated static let padMiniLargestShortSide: CGFloat = 1536
  nonisolated static let centimetresPerInch: Float = 2.54

  nonisolated static func pointsPerCentimetre(idiom: UIUserInterfaceIdiom, nativeScale: Float,
                                              nativeSize: CGSize = .zero) -> Float {
    guard nativeScale > 0 else { return 0 }
    let shortSide = min(nativeSize.width, nativeSize.height)
    let longSide = max(nativeSize.width, nativeSize.height)
    let pixelsPerInch: Float = switch idiom {
    case .pad: shortSide > 0 && shortSide <= padMiniLargestShortSide ? padMiniPixelsPerInch : padPixelsPerInch
    default:
      if shortSide == phoneMiniNativeSize.width && longSide == phoneMiniNativeSize.height {
        phoneMiniPixelsPerInch
      } else {
        nativeScale > 2.5 ? phonePixelsPerInch : phoneStandardPixelsPerInch
      }
    }
    return pixelsPerInch / nativeScale / centimetresPerInch
  }

  nonisolated static func lengthScale(unitPixels: Float,
                                      pixelsPerCentimetre: Float,
                                      referenceCentimetres: Float,
                                      range: ClosedRange<Float>) -> Float {
    guard unitPixels > 0, pixelsPerCentimetre > 0, referenceCentimetres > 0 else { return 1 }
    let unitCentimetres = unitPixels / pixelsPerCentimetre
    return min(max(referenceCentimetres / unitCentimetres, range.lowerBound), range.upperBound)
  }
}
