//
//  FuzzySearch.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

nonisolated struct FuzzySearch {
  private struct Table {
    var letters = [Unicode.Scalar]()
    var rows: [[UInt8]]
  }

  static let noMatch = UInt8.max

  private let index: FuzzySearchIndex
  private var tables = [FuzzySlot: Table]()
  private(set) var computedRowCount = 0

  init(index: FuzzySearchIndex) {
    self.index = index
  }

  mutating func search(_ text: String) -> [Int] {
    let query = FuzzyQuery(text)
    guard !query.wordPatterns.isEmpty else { return index.literalMatches(for: text) }

    var wordDistances = [[UInt8]]()
    for (position, pattern) in query.wordPatterns.enumerated() {
      wordDistances.append(distances(to: pattern, in: .word(position)))
    }
    return index.rankedMatches(for: query, distances: FuzzyDistances(
      phrase: distances(to: query.phrase.pattern, in: .phrase),
      words: wordDistances,
      skeleton: query.skeleton.map { distances(to: $0.pattern, in: .skeleton) }
    ))
  }

  mutating func distances(to pattern: FuzzyPattern, in slot: FuzzySlot) -> [UInt8] {
    let vocabulary = index.vocabulary(for: slot)
    var table = tables.removeValue(forKey: slot) ?? Table(rows: [Self.emptyRow(for: pattern, vocabulary: vocabulary)])

    let sharedCount = zip(table.letters, pattern.letters).prefix { $0 == $1 }.count
    table.letters.removeLast(table.letters.count - sharedCount)
    table.rows.removeLast(table.rows.count - sharedCount - 1)

    for letter in pattern.letters.dropFirst(sharedCount) {
      let row = Self.nextRow(typing: letter, in: table, vocabulary: vocabulary)
      table.letters.append(letter)
      table.rows.append(row)
      computedRowCount += 1
    }
    tables[slot] = table
    return Self.readDistances(from: table.rows[pattern.letters.count], for: pattern, vocabulary: vocabulary)
  }

  mutating func endSearch() {
    tables.removeAll()
  }

  private static func emptyRow(for pattern: FuzzyPattern, vocabulary: [[Unicode.Scalar]]) -> [UInt8] {
    vocabulary.flatMap { candidate in
      (0...candidate.count).map { pattern.alignment == .anywhere ? 0 : UInt8($0) }
    }
  }

  private static func nextRow(
    typing letter: Unicode.Scalar,
    in table: Table,
    vocabulary: [[Unicode.Scalar]]
  ) -> [UInt8] {
    let typedCount = table.letters.count
    let previousLetter = table.letters.last
    let previous = table.rows[typedCount]
    let beforePrevious = typedCount > 0 ? table.rows[typedCount - 1] : previous
    var current = previous
    let wildcard = SearchFolding.wildcard
    var start = 0

    for candidate in vocabulary {
      current[start] = UInt8(typedCount + 1)
      for column in candidate.indices {
        let cell = start + column + 1
        let isMatch = letter == candidate[column] || letter == wildcard || candidate[column] == wildcard
        let substitution = previous[cell - 1] + (isMatch ? 0 : 1)
        var best = min(substitution, previous[cell] + 1, current[cell - 1] + 1)
        if column > 0, letter == candidate[column - 1], previousLetter == candidate[column] {
          best = min(best, beforePrevious[cell - 2] + 1)
        }
        current[cell] = best
      }
      start += candidate.count + 1
    }
    return current
  }

  private static func readDistances(
    from row: [UInt8],
    for pattern: FuzzyPattern,
    vocabulary: [[Unicode.Scalar]]
  ) -> [UInt8] {
    var start = 0
    return vocabulary.map { candidate in
      let end = start + candidate.count
      var distance = row[end]
      if pattern.alignment != .whole {
        for cell in start..<end { distance = min(distance, row[cell]) }
      }
      start = end + 1
      return distance <= pattern.allowedTypos ? distance : noMatch
    }
  }
}
