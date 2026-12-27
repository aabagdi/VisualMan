//
//  IndexedListTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct IndexedListTests {
    @Test func neighboursWithTheSameTitleShareASection() {
      let list = IndexedList(["Acid Bath", "Actress", "Boris", "wowaka"], titles: ["A", "A", "B", "W"])
      #expect(list.sections.map(\.title) == ["A", "B", "W"])
      #expect(list.sections.map(\.range) == [0..<2, 2..<3, 3..<4])
    }

    @Test func itemsWithoutTitlesStayInOneUntitledSection() {
      let list = IndexedList(["Acid Bath", "Boris"])
      #expect(list.sections.map(\.title) == [nil])
      #expect(list.sections.map(\.range) == [0..<2])
    }

    @Test func missingTitlesKeepEveryItem() {
      let list = IndexedList(["Acid Bath", "Boris", "wowaka"], titles: ["A"])
      #expect(list.sections.map(\.range) == [0..<1, 1..<3])
    }

    @Test func emptyListHasNoSections() {
      #expect(IndexedList<String>().sections.isEmpty)
    }
  }
}
