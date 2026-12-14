//
//  VisualizerQualityTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/30/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct VisualizerQualityTests {
    private static let gigabyte: UInt64 = 1_073_741_824

    @Test(arguments: [
      ("iPhone12,1", VisualizerQuality.light),
      ("iPhone12,8", .light),
      ("iPhone13,2", .light),
      ("iPhone14,5", .balanced),
      ("iPhone15,4", .balanced),
      ("iPhone16,1", .full),
      ("iPhone18,1", .full),
    ])
    func iPhonesFollowTheirGeneration(identifier: String, expected: VisualizerQuality) {
      let low = VisualizerQuality.recommended(modelIdentifier: identifier, physicalMemory: 4 * Self.gigabyte)
      let high = VisualizerQuality.recommended(modelIdentifier: identifier, physicalMemory: 12 * Self.gigabyte)
      #expect(low == expected)
      #expect(high == expected)
    }

    @Test(arguments: [
      ("iPad13,18", 4, VisualizerQuality.light),
      ("iPad14,1", 6, .balanced),
      ("iPad16,3", 8, .full),
      ("arm64", 16, .full),
      ("", 3, .light),
    ])
    func otherDevicesFollowTheirMemory(identifier: String, gigabytes: UInt64, expected: VisualizerQuality) {
      let level = VisualizerQuality.recommended(
        modelIdentifier: identifier,
        physicalMemory: gigabytes * Self.gigabyte - 200_000_000)
      #expect(level == expected)
    }

    @Test func lowerLevelsNeverCostMore() {
      let levels: [VisualizerQuality] = [.full, .balanced, .light]
      for (higher, lower) in zip(levels, levels.dropFirst()) {
        #expect(lower.resolutionScale < higher.resolutionScale)
        #expect(lower.simulationDetail < higher.simulationDetail)
        #expect(lower.maxFramesPerSecond <= higher.maxFramesPerSecond)
      }
      #expect(VisualizerQuality.full.resolutionScale == 1)
      #expect(VisualizerQuality.full.simulationDetail == 1)
    }

    @Test func selectionOverridesTheRecommendedLevel() {
      let manager = VisualizerQualityManager()
      #expect(manager.selection == nil)
      #expect(manager.level == manager.recommended)

      for quality in VisualizerQuality.allCases {
        manager.selection = quality
        #expect(manager.level == quality)
      }

      manager.selection = nil
      #expect(manager.level == manager.recommended)
    }

    @Test func selectionIsSharedBetweenManagers() {
      let first = VisualizerQualityManager()
      let second = VisualizerQualityManager()
      first.selection = .light
      #expect(second.selection == .light)
      #expect(second.level == .light)
    }
  }
}
