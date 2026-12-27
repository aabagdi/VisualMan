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

  func matches(for text: String) -> [Int] {
    search.search(text)
  }

  func endSearch() {
    search.endSearch()
  }
}
