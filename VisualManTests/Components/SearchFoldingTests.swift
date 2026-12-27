//
//  SearchFoldingTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct SearchFoldingTests {
    @Test(arguments: [
      ("Þórður Ñandú", "thordur nandu"),
      ("שָׁלוֹם", "שלומ"),
      ("ज़िन्दगी", "जिंदगी"),
      ("น้ำ", "นำ"),
      ("می\u{200C}خواهم", "میخواهم"),
      ("ہم", "هم"),
      ("ፀሐይ", "ጸሀይ"),
      ("ΟΔΟΣ", "οδος"),
      ("١٩٨٩ ۱۹۸۹ १९८९", "1989 1989 1989"),
    ])
    func spellingVariantsFoldTogether(text: String, variant: String) {
      #expect(SearchFolding.fold(text) == SearchFolding.fold(variant))
    }

    @Test(arguments: [
      ("¿Dónde está?", "donde esta"),
      ("「夜」、に。", "夜 に"),
      ("ሰላም፡ለኪ", "ሰላም ለኪ"),
      ("قلبي، يا قلبي؟", "قلبي يا قلبي"),
      ("М’ята", "мята"),
      ("צה״ל", "צהל"),
      ("Hawaiʻi", "hawaii"),
    ])
    func punctuationSeparatesWordsAndApostrophesJoinThem(text: String, plain: String) {
      #expect(SearchFolding.fold(text) == SearchFolding.fold(plain))
    }

    @Test(arguments: [("ሰላም", "ሰለ"), ("கொலைவெறி", "கெ"), ("שלומי", "שלום")])
    func halfTypedLettersFindTheTitle(title: String, typed: String) {
      var search = FuzzySearch(index: FuzzySearchIndex([["Unrelated"], [title]]))
      #expect(search.search(typed) == [1])
    }

    @Test func emojiFindOnlyTitlesContainingThem() {
      var search = FuzzySearch(index: FuzzySearchIndex([["Love ❤️"], ["Sun ☀️"], ["Plain"]]))
      #expect(search.search("❤️") == [0])
      #expect(search.search("☀️") == [1])
    }
  }
}
