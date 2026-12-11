//
//  RecordingNoticeTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Clocks
import Dependencies
import Foundation
import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct RecordingNoticeTests {
    @Test func newerToastOutlivesTheOlderToastsExpiry() async {
      let clock = TestClock()
      await withDependencies {
        $0.continuousClock = clock
      } operation: {
        let notice = RecordingNotice()

        let first = Task { await notice.show(.failed) }
        #expect(await waitUntil { notice.toast == .failed })
        await clock.advance(by: .seconds(1))

        let second = Task { await notice.show(.saved) }
        #expect(await waitUntil { notice.toast == .saved })

        await clock.advance(by: .seconds(1))
        await first.value
        #expect(notice.toast == .saved)

        await clock.advance(by: .seconds(1))
        await second.value
        #expect(notice.toast == nil)
      }
    }

    @Test func lateFinishThatFailsKeepsTheFileForRecovery() async throws {
      let url = FileManager.default.temporaryDirectory.appending(path: "late-finish-\(UUID().uuidString).mov")
      try Data([0]).write(to: url)
      defer { try? FileManager.default.removeItem(at: url) }
      await VisualizerRecorder.saveLateFinish(of: Task { false }, url: url)
      #expect(FileManager.default.fileExists(atPath: url.path))
    }
  }
}
