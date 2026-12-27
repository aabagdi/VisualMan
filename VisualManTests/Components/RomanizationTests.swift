//
//  RomanizationTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct RomanizationTests {
    private static let titles = [
      "周杰倫", "椎名林檎", "東京事変", "방탄소년단", "Молчат Дома", "तुम ही हो",
      "فيروز", "عبد الحليم حافظ", "الأطلال", "نصرت فتح علی خان", "ירושלים של זהב", "Freeze",
    ]

    private func matches(_ text: String) -> [String] {
      var search = FuzzySearch(index: FuzzySearchIndex(Self.titles.map { [$0] }))
      return search.search(text).map { Self.titles[$0] }
    }

    @Test(arguments: [
      ("zhou jielun", "周杰倫"),
      ("zhoujie", "周杰倫"),
      ("shiina ringo", "椎名林檎"),
      ("tokyo", "東京事変"),
      ("bangtan", "방탄소년단"),
      ("molchat doma", "Молчат Дома"),
      ("tum hi ho", "तुम ही हो"),
    ])
    func latinLettersFindTheTitle(query: String, title: String) {
      #expect(matches(query).first == title)
    }

    @Test(arguments: [
      ("fairuz", "فيروز"),
      ("fayrouz", "فيروز"),
      ("abdel halim hafez", "عبد الحليم حافظ"),
      ("atlal", "الأطلال"),
      ("nusrat fateh ali khan", "نصرت فتح علی خان"),
      ("yerushalayim", "ירושלים של זהב"),
    ])
    func consonantsFindTitlesWrittenWithoutVowels(query: String, title: String) {
      #expect(matches(query).contains(title))
    }

    @Test func consonantMatchesRankLast() {
      #expect(matches("freeze") == ["Freeze", "فيروز"])
    }

    @Test func latinTitlesNeedNoRomanization() {
      #expect(Romanization.spellings(of: "Björk – Jóga").isEmpty)
    }
  }
}
