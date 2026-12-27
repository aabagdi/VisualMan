//
//  FuzzySearcher.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

actor FuzzySearcher {
  private let fieldsByEntry: [[String]]
  private lazy var search = FuzzySearch(index: FuzzySearchIndex(fieldsByEntry))

  init(_ fieldsByEntry: [[String]]) {
    self.fieldsByEntry = fieldsByEntry
  }

  func prepare() {
    _ = search
  }

  func matches(for text: String) -> [Int] {
    guard !Task.isCancelled else { return [] }
    return search.search(text)
  }

  func endSearch() {
    search.endSearch()
  }
}
