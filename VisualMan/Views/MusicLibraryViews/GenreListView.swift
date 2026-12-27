//
//  GenreListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/2/25.
//

import SwiftUI
import MediaPlayer

struct GenreListView: View {
  @State private var searchText: String = ""
  @State private var filteredGenres: [MPMediaItemCollection]?

  let genres: IndexedList<MPMediaItemCollection>
  let albums: [MPMediaItemCollection]

  var body: some View {
    Group {
      if !genres.isEmpty {
        List {
          IndexedRows(list: genres, searchResults: filteredGenres, id: \.representativeItem?.persistentID) { _, genre in
            let genreName = genre.representativeItem?.genre ?? String(localized: "Unknown")
            NavigationLink {
              GenreDetailView(genre: genreName, albums: albums(for: genre))
            } label: {
              Text(genreName)
            }
          }
        }
        .debouncedSearchable(text: $searchText, results: $filteredGenres, source: genres.items) {
          [$0.representativeItem?.genre]
        }
      } else {
        ContentUnavailableView("No genres yet!", systemImage: "guitars.fill",
                               description: Text("Add some music to your library and your genres will show up here."))
          .groupedScreenBackground()
      }
    }
    .modifier(SettingsToolbarButton())
    .navigationTitle("Genres")
  }

  private func albums(for genre: MPMediaItemCollection) -> [MPMediaItemCollection] {
    let genreName = genre.representativeItem?.genre
    return albums.filter { $0.representativeItem?.genre == genreName }
  }
}
