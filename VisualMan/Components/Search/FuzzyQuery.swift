//
//  FuzzyQuery.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

nonisolated struct FuzzyQuery {
  struct Phrase {
    let bytes: [UInt8]
    let compactBytes: [UInt8]
    let pattern: FuzzyPattern
    let hasWildcards: Bool

    init(_ text: String, typoSteps: [Int]? = nil) {
      bytes = Array(text.utf8)
      hasWildcards = bytes.contains(UInt8(ascii: "*"))
      compactBytes = bytes.filter { $0 != UInt8(ascii: " ") }
      let letters = text.unicodeScalars.filter { $0 != " " }
      pattern = FuzzyPattern(letters, alignment: .anywhere, typoSteps: typoSteps)
    }
  }

  let phrase: Phrase
  let skeleton: Phrase?
  let wordPatterns: [FuzzyPattern]

  init(_ text: String) {
    let folded = SearchFolding.fold(text)
    let words = folded.split(separator: " ")
    phrase = Phrase(folded)
    wordPatterns = words.enumerated().map { position, word in
      FuzzyPattern(word.unicodeScalars, alignment: position == words.count - 1 ? .prefix : .whole)
    }
    let consonants = Phrase(ConsonantSkeleton.ofQuery(folded), typoSteps: ConsonantSkeleton.typoSteps)
    skeleton = consonants.compactBytes.count >= ConsonantSkeleton.minimumLength ? consonants : nil
  }
}

nonisolated struct FuzzyDistances {
  let phrase: [UInt8]
  let words: [[UInt8]]
  let skeleton: [UInt8]?
}
