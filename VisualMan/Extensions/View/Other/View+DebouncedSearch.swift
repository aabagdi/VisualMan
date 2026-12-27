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

  private let preparationBatchSize = 200
  private let searchingViewDelay = Duration.milliseconds(200)

  @State private var searcher: FuzzySearcher?
  @State private var indexedSource = [Element]()
  @State private var isSearchPresented = false
  @State private var isSearching = false
  @State private var isSearchSlow = false

  private var showsSearchingView: Bool {
    isSearching && isSearchSlow
  }

  private var showsSearchPrompt: Bool {
    isSearchPresented && (text.isEmpty || results == nil)
  }

  private var hidesContent: Bool {
    showsSearchingView || showsSearchPrompt || hasNoMatches
  }

  private var hasNoMatches: Bool {
    !text.isEmpty && !source.isEmpty && results?.isEmpty == true
  }

  func body(content: Content) -> some View {
    content
      .opacity(hidesContent ? 0 : 1)
      .accessibilityHidden(hidesContent)
      .background {
        if hidesContent {
          Color(.systemGroupedBackground)
            .ignoresSafeArea()
        }
      }
      .overlay {
        if showsSearchingView {
          SearchingView()
        } else if showsSearchPrompt {
          SearchPromptView()
        } else if hasNoMatches {
          NoSearchResultsView(searchText: text)
        }
      }
      .searchable(
        text: $text,
        isPresented: $isSearchPresented,
        placement: .navigationBarDrawer(displayMode: .always)
      )
      .task(id: source, priority: .utility) { await prepareSearcher() }
      .task(id: DebouncedSearchKey(text: text, source: source)) {
        @Dependency(\.continuousClock) var clock
        if text.isEmpty {
          results = nil
          isSearching = false
          await searcher?.endSearch()
          return
        }
        try? await clock.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        isSearching = true
        guard let matches = await currentSearcher()?.matches(for: text), !Task.isCancelled else { return }
        results = matches.map { source[$0] }
        isSearching = false
      }
      .task(id: isSearching) {
        @Dependency(\.continuousClock) var clock
        isSearchSlow = false
        guard isSearching else { return }
        try? await clock.sleep(for: searchingViewDelay)
        guard !Task.isCancelled else { return }
        isSearchSlow = true
      }
  }

  private func prepareSearcher() async {
    @Dependency(\.continuousClock) var clock
    try? await clock.sleep(for: .milliseconds(500))
    guard !Task.isCancelled else { return }
    await currentSearcher()?.prepare()
  }

  private var hasCurrentSearcher: Bool {
    searcher != nil && indexedSource == source
  }

  private func currentSearcher() async -> FuzzySearcher? {
    if let searcher, hasCurrentSearcher { return searcher }

    var fields = [[String]]()
    for element in source {
      if fields.count.isMultiple(of: preparationBatchSize) {
        await Task.yield()
        guard !Task.isCancelled else { return nil }
        if let searcher, hasCurrentSearcher { return searcher }
      }
      fields.append(searchFields(of: element))
    }
    return replaceSearcher(with: fields)
  }

  private func replaceSearcher(with fields: [[String]]) -> FuzzySearcher {
    let newSearcher = FuzzySearcher(fields)
    searcher = newSearcher
    indexedSource = source
    return newSearcher
  }

  private func searchFields(of element: Element) -> [String] {
    keyPaths(element).compactMap(\.self)
  }
}

private struct DebouncedSearchKey<Element: Equatable>: Equatable {
  let text: String
  let source: [Element]
}
