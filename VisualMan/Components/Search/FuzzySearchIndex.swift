//
//  FuzzySearchIndex.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Foundation

nonisolated struct FuzzySearchIndex: Sendable {
  private struct Phrase {
    let bytes: [UInt8]
    let compactLetters: [Unicode.Scalar]
    let hasWildcards: Bool
    let wordIDs: [Int]

    init(_ text: String, wordIDs: [Int] = []) {
      bytes = Array(text.utf8)
      compactLetters = text.unicodeScalars.filter { $0 != " " }
      hasWildcards = bytes.contains(FuzzySearchIndex.wildcard)
      self.wordIDs = wordIDs
    }
  }

  private struct Field {
    let original: String
    let phraseIDs: [Int]
    let skeletonID: Int?
  }

  private struct Vocabulary {
    var words = [[Unicode.Scalar]]()
    var wordIDs = [[Unicode.Scalar]: Int]()

    mutating func wordIDs(in text: String) -> [Int] {
      text.split(separator: " ").map { word in
        let letters = Array(word.unicodeScalars.prefix(FuzzyPattern.maximumLength))
        if let wordID = wordIDs[letters] { return wordID }
        wordIDs[letters] = words.count
        words.append(letters)
        return words.count - 1
      }
    }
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
    static let romanizationPenalty = 5
    static let wildcardPenalty = 300
    static let skeleton = 20
    static let skeletonTypoPenalty = 5
  }

  private static let space = UInt8(ascii: " ")
  private static let wildcard = UInt8(ascii: "*")

  private let phrases: [Phrase]
  private let skeletons: [Phrase]
  private let fields: [Field]
  private let entries: [[Int]]
  private let vocabulary: [FuzzySlot: [[Unicode.Scalar]]]
  private let words: [[Unicode.Scalar]]

  init(_ fieldsByEntry: [[String]]) {
    var phrases = [Phrase]()
    var skeletons = [Phrase]()
    var fields = [Field]()
    var fieldIDs = [String: Int]()
    var vocabulary = Vocabulary()

    entries = fieldsByEntry.map { texts in
      texts.map { text in
        if let fieldID = fieldIDs[text] { return fieldID }
        let folded = SearchFolding.fold(text)
        let skeleton = ConsonantSkeleton.ofTitle(folded)
        let spellings = [folded] + (skeleton.isEmpty ? Romanization.spellings(of: text) : [])
        fieldIDs[text] = fields.count
        fields.append(Field(
          original: text,
          phraseIDs: Array(phrases.count..<phrases.count + spellings.count),
          skeletonID: skeleton.isEmpty ? nil : skeletons.count
        ))
        for spelling in spellings {
          phrases.append(Phrase(spelling, wordIDs: vocabulary.wordIDs(in: spelling)))
        }
        if !skeleton.isEmpty { skeletons.append(Phrase(skeleton)) }
        return fields.count - 1
      }
    }
    self.phrases = phrases
    self.skeletons = skeletons
    self.fields = fields
    words = vocabulary.words
    self.vocabulary = [.phrase: phrases.map(\.compactLetters), .skeleton: skeletons.map(\.compactLetters)]
  }

  func vocabulary(for slot: FuzzySlot) -> [[Unicode.Scalar]] {
    vocabulary[slot] ?? words
  }

  func literalMatches(for text: String) -> [Int] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return Array(entries.indices) }
    let isMatch = fields.map { $0.original.localizedStandardContains(trimmed) }
    return entries.indices.filter { entry in entries[entry].contains { isMatch[$0] } }
  }

  func rankedMatches(for query: FuzzyQuery, distances: FuzzyDistances) -> [Int] {
    let fieldScores = fieldScores(for: query, distances: distances)
    var matches = [(entry: Int, score: Int)]()
    for (entry, fieldIDs) in entries.enumerated() {
      var score = wordScore(fieldIDs, wordDistances: distances.words)
      for (position, fieldID) in fieldIDs.enumerated() where fieldScores[fieldID] > 0 {
        score = max(score, fieldScores[fieldID] - position)
      }
      if score > 0 { matches.append((entry, score)) }
    }
    return matches
      .sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry < $1.entry }
      .map(\.entry)
  }

  private func fieldScores(for query: FuzzyQuery, distances: FuzzyDistances) -> [Int] {
    fields.map { field in
      var best = 0
      for (position, phraseID) in field.phraseIDs.enumerated() {
        var score = Self.phraseScore(phrases[phraseID].bytes, query: query.phrase)
        if score == 0, phrases[phraseID].hasWildcards || query.phrase.hasWildcards {
          let wildcardScore = Self.phraseScore(phrases[phraseID].bytes, query: query.phrase, allowingWildcards: true)
          score = max(0, wildcardScore - Score.wildcardPenalty)
        }
        if score == 0, distances.phrase[phraseID] != FuzzySearch.noMatch {
          score = Score.phraseTypos - Score.typoPenalty * Int(distances.phrase[phraseID])
        }
        if score > 0 { best = max(best, position == 0 ? score : score - Score.romanizationPenalty) }
      }
      if best == 0, let skeletonID = field.skeletonID, let skeleton = query.skeleton,
         let distance = distances.skeleton?[skeletonID], distance != FuzzySearch.noMatch,
         isReliable(skeleton, in: skeletons[skeletonID]) {
        best = Score.skeleton - Score.skeletonTypoPenalty * Int(distance)
      }
      return best
    }
  }

  private func isReliable(_ skeleton: FuzzyQuery.Phrase, in title: Phrase) -> Bool {
    if skeleton.pattern.allowedTypos > 0 { return true }
    let score = Self.phraseScore(title.bytes, query: skeleton)
    return score > 0 && score != Score.substring
  }

  private func wordScore(_ fieldIDs: [Int], wordDistances: [[UInt8]]) -> Int {
    var typos = 0
    for distances in wordDistances {
      var closest = FuzzySearch.noMatch
      for fieldID in fieldIDs {
        for phraseID in fields[fieldID].phraseIDs {
          for wordID in phrases[phraseID].wordIDs { closest = min(closest, distances[wordID]) }
        }
      }
      guard closest != FuzzySearch.noMatch else { return 0 }
      typos += Int(closest)
    }
    return typos == 0 ? Score.allWords : max(1, Score.typos - Score.typoPenalty * typos)
  }

  private static func phraseScore(
    _ bytes: [UInt8],
    query: FuzzyQuery.Phrase,
    allowingWildcards: Bool = false
  ) -> Int {
    if bytes.count == query.bytes.count,
       matches(query.bytes, in: bytes, at: 0, allowingWildcards: allowingWildcards) {
      return Score.exact
    }
    var best = 0
    for start in bytes.indices where bytes[start] != space {
      let isWordStart = start == 0 || bytes[start - 1] == space
      if isWordStart || best < Score.substring,
         matches(query.bytes, in: bytes, at: start, allowingWildcards: allowingWildcards) {
        if start == 0 { return Score.prefix }
        best = max(best, isWordStart ? Score.wordStart : Score.substring)
      }
      if isWordStart, best < Score.wordStart,
         let end = endIgnoringSpaces(
           of: query.compactBytes, in: bytes, at: start, allowingWildcards: allowingWildcards
         ) {
        if end == bytes.count {
          best = max(best, start == 0 ? Score.exactIgnoringSpaces : Score.wholeWordsIgnoringSpaces)
        } else {
          best = max(best, bytes[end] == space ? Score.wholeWordsIgnoringSpaces : Score.wordStartIgnoringSpaces)
        }
      }
    }
    return best
  }

  private static func isSameLetter(_ first: UInt8, _ second: UInt8, allowingWildcards: Bool) -> Bool {
    if first == second { return true }
    return allowingWildcards && first != space && second != space && (first == wildcard || second == wildcard)
  }

  private static func matches(
    _ phrase: [UInt8],
    in bytes: [UInt8],
    at start: Int,
    allowingWildcards: Bool
  ) -> Bool {
    guard bytes.count - start >= phrase.count else { return false }
    for offset in phrase.indices {
      let isSame = isSameLetter(bytes[start + offset], phrase[offset], allowingWildcards: allowingWildcards)
      if !isSame { return false }
    }
    return true
  }

  private static func endIgnoringSpaces(
    of phrase: [UInt8],
    in bytes: [UInt8],
    at start: Int,
    allowingWildcards: Bool
  ) -> Int? {
    var cursor = start
    for letter in phrase {
      while cursor < bytes.count, bytes[cursor] == space { cursor += 1 }
      guard cursor < bytes.count,
            isSameLetter(bytes[cursor], letter, allowingWildcards: allowingWildcards) else { return nil }
      cursor += 1
    }
    return cursor
  }
}
