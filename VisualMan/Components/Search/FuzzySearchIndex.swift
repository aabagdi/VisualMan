//
//  FuzzySearchIndex.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Foundation

nonisolated struct FuzzySearchIndex: Sendable {
  private struct Phrase {
    let original: String
    let bytes: [UInt8]
    let wordIDs: [Int]
  }

  private enum Score {
    static let exact = 1_000
    static let exactIgnoringSpaces = 950
    static let prefix = 900
    static let wordStart = 800
    static let wholeWordsIgnoringSpaces = 750
    static let allWords = 700
    static let substring = 600
    static let wordStartIgnoringSpaces = 550
    static let typos = 500
    static let phraseTypos = 490
    static let typoPenalty = 50
  }

  private static let space = UInt8(ascii: " ")

  private let phrases: [Phrase]
  private let entries: [[Int]]
  private let words: [[Unicode.Scalar]]
  private let compactPhrases: [[Unicode.Scalar]]

  init(_ fieldsByEntry: [[String]]) {
    var phrases = [Phrase]()
    var phraseIDs = [String: Int]()
    var words = [[Unicode.Scalar]]()
    var compactPhrases = [[Unicode.Scalar]]()
    var wordIDs = [[Unicode.Scalar]: Int]()

    entries = fieldsByEntry.map { fields in
      fields.map { field in
        if let phraseID = phraseIDs[field] { return phraseID }
        let folded = SearchFolding.fold(field)
        let fieldWordIDs = folded.split(separator: " ").map { word in
          let letters = Array(word.unicodeScalars.prefix(FuzzyPattern.maximumLength))
          if let wordID = wordIDs[letters] { return wordID }
          wordIDs[letters] = words.count
          words.append(letters)
          return words.count - 1
        }
        phraseIDs[field] = phrases.count
        phrases.append(Phrase(original: field, bytes: Array(folded.utf8), wordIDs: fieldWordIDs))
        compactPhrases.append(folded.unicodeScalars.filter { $0 != " " })
        return phrases.count - 1
      }
    }
    self.phrases = phrases
    self.words = words
    self.compactPhrases = compactPhrases
  }

  func vocabulary(for slot: FuzzySlot) -> [[Unicode.Scalar]] {
    slot == .phrase ? compactPhrases : words
  }

  func literalMatches(for text: String) -> [Int] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return Array(entries.indices) }
    let isMatch = phrases.map { $0.original.localizedStandardContains(trimmed) }
    return entries.indices.filter { entry in entries[entry].contains { isMatch[$0] } }
  }

  func rankedMatches(for query: FuzzyQuery, phraseDistances: [UInt8], wordDistances: [[UInt8]]) -> [Int] {
    let phraseScores = zip(phrases, phraseDistances).map { phrase, distance in
      let score = Self.phraseScore(phrase.bytes, query: query)
      guard score == 0, distance != FuzzySearch.noMatch else { return score }
      return Score.phraseTypos - Score.typoPenalty * Int(distance)
    }
    var matches = [(entry: Int, score: Int)]()
    for (entry, phraseIDs) in entries.enumerated() {
      var score = wordScore(phraseIDs, wordDistances: wordDistances)
      for (position, phraseID) in phraseIDs.enumerated() where phraseScores[phraseID] > 0 {
        score = max(score, phraseScores[phraseID] - position)
      }
      if score > 0 { matches.append((entry, score)) }
    }
    return matches
      .sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry < $1.entry }
      .map(\.entry)
  }

  private func wordScore(_ phraseIDs: [Int], wordDistances: [[UInt8]]) -> Int {
    var typos = 0
    for distances in wordDistances {
      var closest = FuzzySearch.noMatch
      for phraseID in phraseIDs {
        for wordID in phrases[phraseID].wordIDs {
          closest = min(closest, distances[wordID])
        }
      }
      guard closest != FuzzySearch.noMatch else { return 0 }
      typos += Int(closest)
    }
    return typos == 0 ? Score.allWords : max(1, Score.typos - Score.typoPenalty * typos)
  }

  private static func phraseScore(_ bytes: [UInt8], query: FuzzyQuery) -> Int {
    if bytes == query.phrase { return Score.exact }
    var best = 0
    for start in bytes.indices where bytes[start] != space {
      let isWordStart = start == 0 || bytes[start - 1] == space
      if isWordStart || best < Score.substring, matches(query.phrase, in: bytes, at: start) {
        if start == 0 { return Score.prefix }
        best = max(best, isWordStart ? Score.wordStart : Score.substring)
      }
      if isWordStart, best < Score.wordStart,
         let end = endIgnoringSpaces(of: query.compactPhrase, in: bytes, at: start) {
        if end == bytes.count {
          best = max(best, start == 0 ? Score.exactIgnoringSpaces : Score.wholeWordsIgnoringSpaces)
        } else {
          best = max(best, bytes[end] == space ? Score.wholeWordsIgnoringSpaces : Score.wordStartIgnoringSpaces)
        }
      }
    }
    return best
  }

  private static func matches(_ phrase: [UInt8], in bytes: [UInt8], at start: Int) -> Bool {
    guard bytes.count - start >= phrase.count else { return false }
    for offset in phrase.indices where bytes[start + offset] != phrase[offset] { return false }
    return true
  }

  private static func endIgnoringSpaces(of phrase: [UInt8], in bytes: [UInt8], at start: Int) -> Int? {
    var cursor = start
    for letter in phrase {
      while cursor < bytes.count, bytes[cursor] == space { cursor += 1 }
      guard cursor < bytes.count, bytes[cursor] == letter else { return nil }
      cursor += 1
    }
    return cursor
  }
}
