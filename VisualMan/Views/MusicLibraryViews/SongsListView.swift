//
//  SongsListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/30/25.
//

import SwiftUI
import Dependencies
import MediaPlayer

struct SongsListView: View {
  @State private var searchText: String = ""
  @State private var filteredSongs: [MPMediaItem]?

  @Dependency(AudioEngineManager.self) private var audioManager

  let songs: IndexedList<MPMediaItem>

  private var displayedSongs: [MPMediaItem] {
    filteredSongs ?? songs.items
  }

  var body: some View {
    Group {
      if !songs.isEmpty {
        List {
          IndexedRows(list: songs, searchResults: filteredSongs, id: \.persistentID) { index, song in
            let isCurrentSong = song.assetURL == audioManager.currentAudioSourceURL
            NavigationLink {
              MusicPlayerView(displayedSongs, startingIndex: index)
            } label: {
              SongRowView(song: song, isCurrentSong: isCurrentSong, isPlaying: audioManager.isPlaying)
            }
          }
        }
        .debouncedSearchable(text: $searchText, results: $filteredSongs, source: songs.items) {
          [$0.title, $0.artist]
        }
      } else {
        ContentUnavailableView("No songs yet!", systemImage: "music.note",
                               description: Text("Add some music to your library and it will show up here."))
          .groupedScreenBackground()
      }
    }
    .modifier(SettingsToolbarButton())
    .navigationTitle("Songs")
  }
}
