//
//  MPMediaQuery+IndexedList.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import MediaPlayer

nonisolated extension MPMediaQuery {
  static func albumArtists() -> MPMediaQuery {
    let query = MPMediaQuery.artists()
    query.groupingType = .albumArtist
    return query
  }

  var indexedItems: IndexedList<MPMediaItem> {
    let items = items ?? []
    return IndexedList(items, titles: Self.titles(of: itemSections, count: items.count))
  }

  var indexedCollections: IndexedList<MPMediaItemCollection> {
    let collections = collections ?? []
    return IndexedList(collections, titles: Self.titles(of: collectionSections, count: collections.count))
  }

  private static func titles(of sections: [MPMediaQuerySection]?, count: Int) -> [String?] {
    var titles = [String?](repeating: nil, count: count)
    for section in sections ?? [] {
      guard let range = Range(section.range) else { continue }
      for index in range.clamped(to: 0..<count) { titles[index] = section.title }
    }
    return titles
  }
}
