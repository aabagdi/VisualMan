//
//  ArtistListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/2/25.
//

import SwiftUI
import MediaPlayer

struct ArtistListView: View {
  @State private var searchText: String = ""
  @State private var filteredArtists: [MPMediaItemCollection]?

  let artists: IndexedList<MPMediaItemCollection>
  let albums: [MPMediaItemCollection]

  var body: some View {
    Group {
      if !artists.isEmpty {
        List {
          IndexedRows(
            list: artists,
            searchResults: filteredArtists,
            id: \.representativeItem?.persistentID
          ) { _, artist in
            let artistName = name(of: artist) ?? String(localized: "Unknown")
            NavigationLink {
              ArtistDetailView(artistName: artistName, albums: albums(for: artist))
            } label: {
              Text(artistName)
            }
          }
        }
        .debouncedSearchable(text: $searchText, results: $filteredArtists, source: artists.items) {
          [name(of: $0)]
        }
      } else {
        ContentUnavailableView("No artists yet!", systemImage: "music.microphone",
                               description: Text("Add some music to your library and your artists will show up here."))
          .groupedScreenBackground()
      }
    }
    .modifier(SettingsToolbarButton())
    .navigationTitle("Artists")
  }

  private func name(of artist: MPMediaItemCollection) -> String? {
    artist.representativeItem?.albumArtist ?? artist.representativeItem?.artist
  }

  private func albums(for artist: MPMediaItemCollection) -> [MPMediaItemCollection] {
    let albumIDs = Set(artist.items.map(\.albumPersistentID))
    return albums.filter { album in
      guard let albumID = album.representativeItem?.albumPersistentID else { return false }
      return albumIDs.contains(albumID)
    }
  }
}
