//
//  MusicLibraryAccessManager.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/13/25.
//

import AppIntents
import MediaPlayer

@MainActor
@Observable
final class MusicLibraryAccessManager {
  nonisolated struct LibrarySnapshot {
    var songs: IndexedList<MPMediaItem>
    var playlists: IndexedList<MPMediaItemCollection>
    var albums: IndexedList<MPMediaItemCollection>
    var artists: IndexedList<MPMediaItemCollection>
    var compilations: IndexedList<MPMediaItemCollection>
    var genres: IndexedList<MPMediaItemCollection>
  }

  var authorizationStatus: MPMediaLibraryAuthorizationStatus
  private(set) var isLoading: Bool = false
  private(set) var songs = IndexedList<MPMediaItem>()
  private(set) var playlists = IndexedList<MPMediaItemCollection>()
  private(set) var albums = IndexedList<MPMediaItemCollection>()
  private(set) var artists = IndexedList<MPMediaItemCollection>()
  private(set) var compilations = IndexedList<MPMediaItemCollection>()
  private(set) var genres = IndexedList<MPMediaItemCollection>()

  @ObservationIgnored private var libraryObserver: (any NSObjectProtocol)?
  @ObservationIgnored private var loadTask: Task<Void, Never>?

  init() {
    authorizationStatus = MPMediaLibrary.authorizationStatus()

    libraryObserver = NotificationCenter.default.addObserver(
      forName: .MPMediaLibraryDidChange,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.refreshLibrary()
      }
    }
    MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()
    refreshLibrary()
  }

  isolated deinit {
    loadTask?.cancel()
    MPMediaLibrary.default().endGeneratingLibraryChangeNotifications()
    if let libraryObserver {
      NotificationCenter.default.removeObserver(libraryObserver)
    }
  }

  func requestMusicLibraryAccess() async {
    authorizationStatus = await MPMediaLibrary.requestAuthorization()
    refreshLibrary()
  }

  private func refreshLibrary() {
    loadTask?.cancel()
    isLoading = true
    loadTask = Task { [weak self] in
      let snapshot = await Self.loadLibrary()
      guard !Task.isCancelled, let self else { return }
      songs = snapshot.songs
      playlists = snapshot.playlists
      albums = snapshot.albums
      artists = snapshot.artists
      compilations = snapshot.compilations
      genres = snapshot.genres
      isLoading = false
      VisualManShortcuts.updateAppShortcutParameters()
    }
  }

  @concurrent
  nonisolated private static func loadLibrary() async -> sending LibrarySnapshot {
    let artists = MPMediaQuery.albumArtists().indexedCollections
    return LibrarySnapshot(
      songs: MPMediaQuery.songs().indexedItems,
      playlists: MPMediaQuery.playlists().indexedCollections,
      albums: albums(inOrderOf: artists),
      artists: artists,
      compilations: MPMediaQuery.compilations().indexedCollections,
      genres: MPMediaQuery.genres().indexedCollections
    )
  }

  nonisolated private static func albums(
    inOrderOf artists: IndexedList<MPMediaItemCollection>
  ) -> IndexedList<MPMediaItemCollection> {
    let artistRank = Dictionary(
      artists.items.enumerated().compactMap { index, collection in
        collection.representativeItem.map { ($0.albumArtistPersistentID, index) }
      },
      uniquingKeysWith: { first, _ in first }
    )
    let artistTitles = artists.sections.flatMap { section in section.range.map { _ in section.title } }

    let rankedAlbums = (MPMediaQuery.albums().collections ?? [])
      .filter { !($0.representativeItem?.isCompilation ?? false) }
      .enumerated()
      .map { index, album in
        let rank = album.representativeItem.flatMap { artistRank[$0.albumArtistPersistentID] } ?? .max
        return (rank: rank, index: index, album: album)
      }
      .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }

    return IndexedList(
      rankedAlbums.map(\.album),
      titles: rankedAlbums.map { artistTitles.indices.contains($0.rank) ? artistTitles[$0.rank] : nil }
    )
  }
}
