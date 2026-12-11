//
//  GameOfLifeViewTableTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Testing
import UIKit
@testable import VisualMan

extension BaseSuite {
  @Suite struct GameOfLifeViewTableTests {
    private static let gaps = 49
    private static let directions = 17
    private static let tableBytes = gaps * directions * directions * 4

    @Test func assetHoldsTheOffAndOnTables() throws {
      let data = try #require(NSDataAsset(name: "stn_view_table", bundle: Bundle(for: AppDelegate.self))?.data)
      #expect(data.count == Self.tableBytes * 2)
    }

    @Test func headOnOffColourIsTheRestYellowGreen() throws {
      let data = try #require(NSDataAsset(name: "stn_view_table", bundle: Bundle(for: AppDelegate.self))?.data)
      let centre = Self.directions / 2
      let offset = ((centre * Self.directions + centre) * Self.gaps + 24) * 4
      let colour = (0..<3).map { Float(data[data.startIndex + offset + $0]) / 255 }
      #expect(abs(colour[0] - 0.974) < 0.02)
      #expect(abs(colour[1] - 0.964) < 0.02)
      #expect(abs(colour[2] - 0.366) < 0.02)
    }
  }
}
