//
//  DisplayDensityTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Testing
import UIKit
@testable import VisualMan

extension BaseSuite {
  @Suite struct DisplayDensityTests {
    @Test func phoneAndPadPointDensities() {
      #expect(abs(DisplayDensity.pointsPerCentimetre(idiom: .phone, nativeScale: 3) - 60.37) < 0.01)
      #expect(abs(DisplayDensity.pointsPerCentimetre(idiom: .phone, nativeScale: 2) - 64.17) < 0.01)
      #expect(abs(DisplayDensity.pointsPerCentimetre(idiom: .pad, nativeScale: 2) - 51.97) < 0.01)
      #expect(DisplayDensity.pointsPerCentimetre(idiom: .phone, nativeScale: 0) == 0)
    }

    @Test func miniDevicesUseTheirDenserPanels() {
      let padMini = DisplayDensity.pointsPerCentimetre(idiom: .pad, nativeScale: 2,
                                                       nativeSize: CGSize(width: 1488, height: 2266))
      #expect(abs(padMini - 64.17) < 0.01)
      let padAir = DisplayDensity.pointsPerCentimetre(idiom: .pad, nativeScale: 2,
                                                      nativeSize: CGSize(width: 1640, height: 2360))
      #expect(abs(padAir - 51.97) < 0.01)
      let phoneMini = DisplayDensity.pointsPerCentimetre(idiom: .phone, nativeScale: 3,
                                                         nativeSize: CGSize(width: 1080, height: 2340))
      #expect(abs(phoneMini - 476 / 3 / 2.54) < 0.01)
      let phone = DisplayDensity.pointsPerCentimetre(idiom: .phone, nativeScale: 3,
                                                     nativeSize: CGSize(width: 1179, height: 2556))
      #expect(abs(phone - 60.37) < 0.01)
    }

    @Test func referenceSizedUnitKeepsTheScaleAtOne() {
      let scale = DisplayDensity.lengthScale(unitPixels: 56, pixelsPerCentimetre: 56 / 0.31,
                                             referenceCentimetres: 0.31, range: 0.4...1.4)
      #expect(abs(scale - 1) < 1e-5)
    }

    @Test func largerUnitsCoverFewerOfThemPerSecond() {
      let scale = DisplayDensity.lengthScale(unitPixels: 56, pixelsPerCentimetre: 100,
                                             referenceCentimetres: 0.31, range: 0.4...1.4)
      #expect(abs(scale - 0.31 / 0.56) < 1e-5)
    }

    @Test func scaleIsClampedAndFallsBackToOneWithoutADensity() {
      #expect(DisplayDensity.lengthScale(unitPixels: 400, pixelsPerCentimetre: 100,
                                         referenceCentimetres: 0.31, range: 0.4...1.4) == 0.4)
      #expect(DisplayDensity.lengthScale(unitPixels: 10, pixelsPerCentimetre: 100,
                                         referenceCentimetres: 0.31, range: 0.4...1.4) == 1.4)
      #expect(DisplayDensity.lengthScale(unitPixels: 56, pixelsPerCentimetre: 0,
                                         referenceCentimetres: 0.31, range: 0.4...1.4) == 1)
    }
  }
}
