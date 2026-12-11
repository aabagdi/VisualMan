//
//  DisplayDensity.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import UIKit

enum DisplayDensity {
  nonisolated static let phonePixelsPerInch: Float = 460
  nonisolated static let phoneStandardPixelsPerInch: Float = 326
  nonisolated static let padPixelsPerInch: Float = 264
  nonisolated static let centimetresPerInch: Float = 2.54

  nonisolated static func pointsPerCentimetre(idiom: UIUserInterfaceIdiom, nativeScale: Float) -> Float {
    guard nativeScale > 0 else { return 0 }
    let pixelsPerInch: Float = switch idiom {
    case .pad: padPixelsPerInch
    default: nativeScale > 2.5 ? phonePixelsPerInch : phoneStandardPixelsPerInch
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
