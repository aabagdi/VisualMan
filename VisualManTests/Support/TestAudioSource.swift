//
//  TestAudioSource.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 11/27/26.
//

import UIKit
@testable import VisualMan

struct TestAudioSource: AudioSource {
  let title: String?
  let artist: String? = "Test Artist"
  let duration: TimeInterval? = 180
  let thumbnailImage: UIImage? = nil
  let albumArt: UIImage? = nil
  let url: URL

  init(_ title: String) {
    self.title = title
    url = URL(filePath: "/tmp/\(title).m4a")
  }

  func getPlaybackURL() -> URL? { url }
}

extension Array where Element == TestAudioSource {
  static func songs(_ titles: String...) -> Self {
    titles.map(TestAudioSource.init)
  }
}
