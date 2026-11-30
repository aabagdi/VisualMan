//
//  AudioPlaylistManagerTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @MainActor
  @Suite struct AudioPlaylistManagerTests {
    let playlist = AudioPlaylistManager()

    @Test func emptyPlaylistHasNoCurrentSong() {
      #expect(playlist.currentAudioSource == nil)
      #expect(!playlist.hasNext)
      #expect(!playlist.hasPrevious)
    }

    @Test func movesWithinBounds() {
      playlist.setPlaylist(.songs("A", "B", "C"), startingIndex: 0)

      playlist.moveToPrevious()
      #expect(playlist.currentIndex == 0)

      playlist.moveToNext()
      playlist.moveToNext()
      playlist.moveToNext()
      #expect(playlist.currentIndex == 2)
      #expect(playlist.currentAudioSource?.title == "C")
      #expect(!playlist.hasNext)
      #expect(playlist.hasPrevious)
    }

    @Test func moveToIndexIgnoresOutOfRangeIndices() {
      playlist.setPlaylist(.songs("A", "B"), startingIndex: 1)

      playlist.moveToIndex(5)
      #expect(playlist.currentIndex == 1)

      playlist.moveToIndex(-1)
      #expect(playlist.currentIndex == 1)

      playlist.moveToIndex(0)
      #expect(playlist.currentAudioSource?.title == "A")
    }
  }
}
