//
//  FuzzyQuery.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

nonisolated struct FuzzyQuery {
  let phrase: [UInt8]
  let compactPhrase: [UInt8]
  let phrasePattern: FuzzyPattern
  let wordPatterns: [FuzzyPattern]

  init(_ text: String) {
    let folded = SearchFolding.fold(text)
    let words = folded.split(separator: " ")
    phrase = Array(folded.utf8)
    compactPhrase = phrase.filter { $0 != UInt8(ascii: " ") }
    phrasePattern = FuzzyPattern(folded.unicodeScalars.filter { $0 != " " }, alignment: .anywhere)
    wordPatterns = words.enumerated().map { position, word in
      FuzzyPattern(word.unicodeScalars, alignment: position == words.count - 1 ? .prefix : .whole)
    }
  }
}
