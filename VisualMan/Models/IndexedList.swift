//
//  IndexedList.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

nonisolated struct IndexedList<Element> {
  struct Section: Identifiable, Equatable {
    let title: String?
    let range: Range<Int>

    var id: Int { range.lowerBound }
  }

  let items: [Element]
  let sections: [Section]

  var isEmpty: Bool { items.isEmpty }
  var count: Int { items.count }

  init(_ items: [Element] = [], titles: [String?] = []) {
    var sections = [Section]()
    for index in items.indices {
      let title = titles.indices.contains(index) ? titles[index] : nil
      if let last = sections.last, last.title == title {
        sections[sections.count - 1] = Section(title: title, range: last.range.lowerBound..<(index + 1))
      } else {
        sections.append(Section(title: title, range: index..<(index + 1)))
      }
    }
    self.items = items
    self.sections = sections
  }
}
