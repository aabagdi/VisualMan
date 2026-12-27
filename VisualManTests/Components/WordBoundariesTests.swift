//
//  WordBoundariesTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct WordBoundariesTests {
    private func finds(_ title: String, typing text: String) -> Bool {
      var search = FuzzySearch(index: FuzzySearchIndex([["Unrelated"], [title]]))
      return search.search(text) == [1]
    }

    @Test(arguments: [
      ("A$AP Rocky", "asap"),
      ("A$AP Rocky", "a$ap"),
      ("A$AP Rocky", "rocky asap"),
      ("Ke$ha", "kes"),
      ("$uicideboy$", "suicide"),
      ("Ty Dolla $ign", "sign"),
      ("P!nk", "pink"),
    ])
    func symbolsInsideWordsReadAsLetters(title: String, query: String) {
      #expect(finds(title, typing: query))
    }

    @Test(arguments: [
      ("F**k the Police", "fuck"),
      ("F**k the Police", "fuck the police"),
      ("F**k the Police", "f**k"),
      ("Sh*t", "shit"),
      ("Motherf***er", "motherfucker"),
      ("B***h Better Have My Money", "bitch better"),
      ("B****", "bitch"),
      ("Fuck You", "f**k you"),
      ("Б**ть", "блять"),
    ])
    func asterisksStandForAnyLetter(title: String, query: String) {
      #expect(finds(title, typing: query))
    }

    @Test func realLettersRankAboveAsterisks() {
      var search = FuzzySearch(index: FuzzySearchIndex([["F**k"], ["Fuck"], ["Fun"]]))
      #expect(search.search("fuck").prefix(2) == [1, 0])
      #expect(search.search("fu") == [1, 2, 0])
      #expect(!search.search("fork the").contains(0))
    }

    @Test(arguments: [("N*E*R*D", "nerd"), ("*NSYNC", "nsync"), ("**Bonus**", "bonus"), ("Remix*", "remix")])
    func decorativeAsterisksStayPunctuation(title: String, query: String) {
      #expect(finds(title, typing: query))
      #expect(!SearchFolding.fold(title).contains("*"))
    }

    @Test(arguments: [("Panic! At the Disco", "panic at the disco"), ("$100 Bill", "100 bill"), ("Help!", "help")])
    func otherSymbolsStayPunctuation(title: String, plain: String) {
      #expect(SearchFolding.fold(title) == plain)
    }

    @Test(arguments: [
      ("月亮代表我的心", "我的心 月亮"),
      ("東京の夜", "夜 東京"),
      ("รักเธอตลอดไป", "ตลอดไป รัก"),
    ])
    func unspacedTitlesMatchWordByWord(title: String, query: String) {
      #expect(finds(title, typing: query))
    }

    @Test func everyBeginningOfAnUnspacedTitleFindsIt() {
      for title in ["月亮代表我的心", "夜に駆ける", "รักเธอตลอดไป", "ラーメン食べたい"] {
        for length in 1...title.count {
          #expect(finds(title, typing: String(title.prefix(length))))
          #expect(finds(title, typing: String(title.suffix(length))))
        }
      }
    }
  }
}
