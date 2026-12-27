//
//  CompilationListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/2/25.
//

import SwiftUI
import MediaPlayer

struct CompilationListView: View {
  @State private var searchText: String = ""
  @State private var filteredCompilations: [MPMediaItemCollection]?

  let compilations: IndexedList<MPMediaItemCollection>

  var body: some View {
    Group {
      if !compilations.isEmpty {
        List {
          IndexedRows(list: compilations, searchResults: filteredCompilations, id: \.persistentID) { _, compilation in
            NavigationLink {
              AlbumDetailView(album: compilation)
            } label: {
              AlbumRowView(album: compilation)
            }
          }
        }
        .debouncedSearchable(text: $searchText, results: $filteredCompilations, source: compilations.items) {
          [$0.representativeItem?.albumTitle]
        }
      } else {
        ContentUnavailableView("No compilations yet!", systemImage: "person.2.crop.square.stack.fill",
                               description: Text("Add a compilation to your library and it will show up here."))
          .groupedScreenBackground()
      }
    }
    .modifier(SettingsToolbarButton())
    .navigationTitle("Compilations")
  }
}
