//
//  FuzzySearchTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct FuzzySearchTests {
    private static let songs = [
      ["Come As You Are", "Nirvana"],
      ["Wingwalker", "Shellac"],
      ["Back In Black", "AC/DC"],
      ["Don't Stop", "Fleetwood Mac"],
      ["Jóga", "Björk"],
      ["Nirvana", "Sam Smith"],
      ["Me and Giuliani", "!!!"],
      ["Losing My Religion", "R.E.M."],
      ["夜に駆ける", "YOASOBI"],
      ["One Armed Scissor", "At The Drive-In"],
      ["月亮代表我的心", "鄧麗君"],
      ["稻香", "周杰倫"],
      ["ラーメン食べたい", "矢野顕子"],
      ["봄날", "방탄소년단"],
      ["좋은 날", "아이유"],
      ["نسم علينا الهوى", "فيروز"],
      ["أهواك", "عبد الحليم حافظ"],
      ["Группа крови", "Кино"],
      ["Звезда по имени Солнце", "Кино"],
      ["Всё идёт по плану", "Гражданская оборона"],
      ["तुम ही हो", "अरिजीत सिंह"],
      ["Ζορμπάς", "Μίκης Θεοδωράκης"],
    ]

    private func titles(_ text: String) -> [String] {
      var search = FuzzySearch(index: FuzzySearchIndex(Self.songs))
      return search.search(text).map { Self.songs[$0][0] }
    }

    private func distance(_ query: String, to candidate: String, alignment: FuzzyAlignment) -> UInt8? {
      var search = FuzzySearch(index: FuzzySearchIndex([[candidate]]))
      let pattern = FuzzyPattern(query.unicodeScalars, alignment: alignment)
      let distance = search.distances(to: pattern, in: alignment == .anywhere ? .phrase : .word(0)).first
      return distance == FuzzySearch.noMatch ? nil : distance
    }

    @Test(arguments: [
      ("nirvana", "nirvana", 0),
      ("nirvnaa", "nirvana", 1),
      ("nrvana", "nirvana", 1),
      ("nirvanna", "nirvana", 1),
      ("nirbada", "nirvana", 2),
      ("metalicca", "metallica", 2),
    ])
    func measuresEditDistance(query: String, candidate: String, expected: UInt8) {
      #expect(distance(query, to: candidate, alignment: .whole) == expected)
    }

    @Test func tooManyTyposAreNoMatch() {
      #expect(distance("kitten", to: "sitting", alignment: .whole) == nil)
    }

    @Test func alignmentDecidesWhatMayBeLeftOver() {
      #expect(distance("nirv", to: "nirvana", alignment: .prefix) == 0)
      #expect(distance("nrva", to: "nirvana", alignment: .prefix) == 1)
      #expect(distance("nirv", to: "nirvana", alignment: .whole) == nil)
      #expect(distance("rvana", to: "nirvana", alignment: .anywhere) == 0)
      #expect(distance("rvana", to: "nirvana", alignment: .whole) == nil)
    }

    @Test(arguments: [
      ("nir", "Come As You Are"),
      ("nirvnaa", "Come As You Are"),
      ("nirvana come", "Come As You Are"),
      ("wing walker", "Wingwalker"),
      ("acdc", "Back In Black"),
      ("dont stop", "Don't Stop"),
      ("don’t stop", "Don't Stop"),
      ("bjork", "Jóga"),
      ("rem", "Losing My Religion"),
      ("!!!", "Me and Giuliani"),
      ("駆け", "夜に駆ける"),
      ("walker", "Wingwalker"),
    ])
    func findsSong(query: String, title: String) {
      #expect(titles(query).contains(title))
    }

    @Test(arguments: [
      "at the drivr in", "at the drivr", "at teh drive in", "at the drvier in", "at the drivrin",
      "atthe drivr in", "at a drive in", "at the dirvr in", "the drive in", "drivein",
    ])
    func forgivesTyposAcrossAName(query: String) {
      #expect(titles(query).first == "One Armed Scissor")
    }

    @Test(arguments: [
      ("邓丽君", "月亮代表我的心"),
      ("鄧麗君", "月亮代表我的心"),
      ("代表我", "月亮代表我的心"),
      ("代表你的心", "月亮代表我的心"),
      ("周杰伦", "稻香"),
      ("周杰", "稻香"),
      ("夜に駆けろ", "夜に駆ける"),
      ("らーめん", "ラーメン食べたい"),
      ("ﾗｰﾒﾝ", "ラーメン食べたい"),
      ("食べたい", "ラーメン食べたい"),
      ("방타", "봄날"),
      ("방탄ㅅ", "봄날"),
      ("방턴소년단", "봄날"),
      ("소년단", "봄날"),
      ("좋은날", "좋은 날"),
      ("فيرز", "نسم علينا الهوى"),
      ("الهوي", "نسم علينا الهوى"),
      ("اهواك", "أهواك"),
      ("أَهْوَاكَ", "أهواك"),
      ("حليم", "أهواك"),
      ("група крови", "Группа крови"),
      ("все идет", "Всё идёт по плану"),
      ("звизда по имени", "Звезда по имени Солнце"),
      ("तुम ही", "तुम ही हो"),
      ("ζορμπας", "Ζορμπάς"),
    ])
    func findsSongInOtherScripts(query: String, title: String) {
      #expect(titles(query).first == title)
    }

    @Test(arguments: [
      ("ガ", "か\u{3099}"),
      ("ｶﾞ", "か\u{3099}"),
      ("か\u{3099}", "か\u{3099}"),
      ("값", "ㄱㅏㅂㅅ"),
      ("\u{1100}\u{1161}\u{11B9}", "ㄱㅏㅂㅅ"),
      ("來", "来"),
      ("ليـــلة", "ليله"),
      ("Ørsted", "orsted"),
      ("हिन्दी", "हिनदी"),
    ])
    func foldsToTheSameLetters(text: String, expected: String) {
      #expect(Array(SearchFolding.fold(text).unicodeScalars) == Array(expected.unicodeScalars))
    }

    @Test func shortWordsAllowNoTypos() {
      #expect(titles("nrv").isEmpty)
      #expect(titles("nrva").contains("Nirvana"))
    }

    @Test func ranksTitlesFirstAndTyposLast() {
      #expect(titles("nirvana") == ["Nirvana", "Come As You Are"])
      var search = FuzzySearch(index: FuzzySearchIndex([["Lave"], ["My Love"], ["Glove"], ["Love"], ["Lovers"]]))
      #expect(search.search("love") == [3, 4, 1, 2, 0])
    }

    @Test func keptRowsMatchAFreshSearchThroughRandomEditing() {
      var generator = SeededGenerator(state: 7)
      let letters = Array("abcde 방탄月亮")
      func randomText(_ lengths: ClosedRange<Int>) -> String {
        String((0..<Int.random(in: lengths, using: &generator)).map { _ in
          letters.randomElement(using: &generator) ?? "a"
        })
      }
      let index = FuzzySearchIndex((0..<150).map { _ in [randomText(1...14), randomText(0...10)] })
      var search = FuzzySearch(index: index)
      var text = ""

      for _ in 0..<400 {
        let position = text.index(text.startIndex, offsetBy: Int.random(in: 0...text.count, using: &generator))
        switch Int.random(in: 0..<10, using: &generator) {
        case 0..<5 where text.count < 18: text += randomText(1...1)
        case 5..<7: text = String(text.dropLast())
        case 7: text.insert(contentsOf: randomText(1...3), at: position)
        case 8: text = String(text[..<position])
        default: text = randomText(0...12)
        }
        var freshSearch = FuzzySearch(index: index)
        #expect(search.search(text) == freshSearch.search(text), "\(text)")
      }
    }

    @Test func typingReusesRows() {
      var search = FuzzySearch(index: FuzzySearchIndex(Self.songs))
      _ = search.search("nirv")
      #expect(search.computedRowCount == 11)
      _ = search.search("nirva")
      #expect(search.computedRowCount == 13)
      _ = search.search("nir")
      #expect(search.computedRowCount == 13)
      _ = search.search("nor")
      #expect(search.computedRowCount == 17)
      search.endSearch()
      _ = search.search("nor")
      #expect(search.computedRowCount == 23)
    }

    @Test func searcherKeepsWorkingAfterTheSearchEnds() async {
      let searcher = FuzzySearcher(Self.songs)
      #expect(await searcher.matches(for: "wingwlaker") == [1])
      await searcher.endSearch()
      #expect(await searcher.matches(for: "wingwlaker") == [1])
    }
  }
}

private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
