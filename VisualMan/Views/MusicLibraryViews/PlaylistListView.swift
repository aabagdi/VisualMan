//
//  PlaylistListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/2/25.
//

import SwiftUI
import MediaPlayer

struct PlaylistListView: View {
  @State private var searchText: String = ""
  @State private var filteredPlaylists: [MPMediaItemCollection]?

  let playlists: IndexedList<MPMediaItemCollection>

  var body: some View {
    Group {
      if !playlists.isEmpty {
        List {
          IndexedRows(list: playlists, searchResults: filteredPlaylists, id: \.persistentID) { _, playlist in
            NavigationLink {
              PlaylistDetailView(playlist: playlist)
            } label: {
              Text(playlist.value(forProperty: MPMediaPlaylistPropertyName) as? String ?? String(localized: "Unknown"))
            }
          }
        }
        .debouncedSearchable(text: $searchText, results: $filteredPlaylists, source: playlists.items) {
          [$0.value(forProperty: MPMediaPlaylistPropertyName) as? String]
        }
      } else {
        ContentUnavailableView("No playlists yet!", systemImage: "list.number",
                               description: Text("Make a playlist in the Music app and it will show up here."))
          .groupedScreenBackground()
      }
    }
    .navigationTitle("Playlists")
    .modifier(SettingsToolbarButton())
  }
}
