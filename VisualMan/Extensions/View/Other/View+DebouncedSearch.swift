//
//  View+DebouncedSearch.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/22/26.
//

import SwiftUI
import Dependencies

extension View {
  func debouncedSearchable<T: Equatable>(
    text: Binding<String>,
    results: Binding<[T]?>,
    source: [T],
    keyPaths: @escaping (T) -> [String?]
  ) -> some View {
    modifier(DebouncedSearch(text: text, results: results, source: source, keyPaths: keyPaths))
  }
}

private struct DebouncedSearch<Element: Equatable>: ViewModifier {
  @Binding var text: String
  @Binding var results: [Element]?

  let source: [Element]
  let keyPaths: (Element) -> [String?]

  @State private var searcher: FuzzySearcher?
  @State private var indexedSource = [Element]()

  func body(content: Content) -> some View {
    content
      .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
      .task(id: DebouncedSearchKey(text: text, source: source)) {
        @Dependency(\.continuousClock) var clock
        if text.isEmpty {
          results = nil
          await searcher?.endSearch()
          return
        }
        try? await clock.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let matches = await currentSearcher().matches(for: text)
        guard !Task.isCancelled else { return }
        results = matches.map { source[$0] }
      }
  }

  private func currentSearcher() -> FuzzySearcher {
    if let searcher, indexedSource == source { return searcher }
    let newSearcher = FuzzySearcher(source.map { keyPaths($0).compactMap(\.self) })
    searcher = newSearcher
    indexedSource = source
    return newSearcher
  }
}

private struct DebouncedSearchKey<Element: Equatable>: Equatable {
  let text: String
  let source: [Element]
}
