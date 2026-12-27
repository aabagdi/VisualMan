//
//  IndexedRows.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import SwiftUI

struct IndexedRows<Element, ID: Hashable, Row: View>: View {
  let list: IndexedList<Element>
  let searchResults: [Element]?
  let id: KeyPath<Element, ID>
  @ViewBuilder let row: (Int, Element) -> Row

  var body: some View {
    if let searchResults {
      rows(searchResults[...])
    } else {
      ForEach(list.sections) { section in
        Section {
          rows(list.items[section.range])
        } header: {
          if let title = section.title {
            Text(title)
          }
        }
        .sectionIndexLabel(section.title)
      }
    }
  }

  private func rows(_ elements: ArraySlice<Element>) -> some View {
    ForEach(elements.enumerated(), id: (\EnumeratedSequence<ArraySlice<Element>>.Element.element).appending(path: id)) {
      row(elements.startIndex + $0.offset, $0.element)
    }
  }
}
