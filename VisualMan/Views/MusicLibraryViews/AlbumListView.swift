//
//  AlbumListView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/28/25.
//

import SwiftUI
import Dependencies
import MediaPlayer

struct AlbumListView: View {
  @State private var searchText: String = ""
  @State private var filteredAlbums: [MPMediaItemCollection]?

  @Dependency(MusicLibraryAccessManager.self) private var library

  let albums: IndexedList<MPMediaItemCollection>

  var body: some View {
    switch library.authorizationStatus {
    case .authorized, .restricted:
      Group {
        if library.isLoading && library.albums.isEmpty {
          LibraryLoadingView()
            .groupedScreenBackground()
        } else if !library.albums.isEmpty {
          List {
            if searchText.isEmpty {
              Section {
                NavigationLink {
                  SongsListView(songs: library.songs)
                } label: {
                  LibraryCategoryRow(title: "Songs", systemImage: "music.note", count: library.songs.count)
                }

                NavigationLink {
                  ArtistListView(artists: library.artists, albums: library.albums.items + library.compilations.items)
                } label: {
                  LibraryCategoryRow(title: "Artists", systemImage: "music.microphone", count: library.artists.count)
                }

                NavigationLink {
                  GenreListView(genres: library.genres, albums: library.albums.items)
                } label: {
                  LibraryCategoryRow(title: "Genres", systemImage: "guitars.fill", count: library.genres.count)
                }

                NavigationLink {
                  PlaylistListView(playlists: library.playlists)
                } label: {
                  LibraryCategoryRow(title: "Playlists", systemImage: "list.number", count: library.playlists.count)
                }

                NavigationLink {
                  CompilationListView(compilations: library.compilations)
                } label: {
                  LibraryCategoryRow(title: "Compilations",
                                     systemImage: "person.2.crop.square.stack.fill",
                                     count: library.compilations.count)
                }
              }
            }

            IndexedRows(list: albums, searchResults: filteredAlbums, id: \.persistentID) { _, album in
              NavigationLink {
                AlbumDetailView(album: album)
              } label: {
                AlbumRowView(album: album)
              }
            }
          }
        } else {
          ContentUnavailableView("No albums yet!", systemImage: "music.note.list",
                                 description: Text("Add some music to your library and it will show up here."))
            .groupedScreenBackground()
        }
      }
      .listStyle(.insetGrouped)
      .debouncedSearchable(text: $searchText, results: $filteredAlbums, source: albums.items) {
        [$0.representativeItem?.albumTitle, $0.representativeItem?.albumArtist, $0.representativeItem?.artist]
      }
      .navigationTitle("Library")
    case .denied, .notDetermined:
      ContentUnavailableView {
        Label("VisualMan can’t see your music!", systemImage: "music.note.list")
      } description: {
        Text("Turn on music library access for VisualMan in Settings to get started.")
      }
      .groupedScreenBackground()
    @unknown default:
      ContentUnavailableView {
        Label("Something went wrong!", systemImage: "music.note.list")
      } description: {
        Text("We couldn’t open your music library. Please try again.")
      }
      .groupedScreenBackground()
    }
  }
}

private struct LibraryCategoryRow: View {
  let title: LocalizedStringKey
  let systemImage: String
  let count: Int

  @ScaledMetric(relativeTo: .title3) private var iconSize: CGFloat = 30

  var body: some View {
    HStack {
      Image(systemName: systemImage)
        .font(.title3)
        .frame(width: iconSize, height: iconSize)
        .padding(.trailing, 8)
        .accessibilityHidden(true)

      Text(title)

      Spacer()

      Text("\(count)")
        .foregroundStyle(.secondary)
        .font(.subheadline)
    }
    .padding(.vertical, 4)
  }
}
