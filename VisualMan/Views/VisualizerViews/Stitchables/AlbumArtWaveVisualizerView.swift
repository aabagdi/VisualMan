//
//  AlbumArtWaveVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/31/25.
//

import SwiftUI
import Dependencies

struct AlbumArtWaveVisualizerView: View {
  @State private var audio = SmoothedAudio()

  @Dependency(AudioEngineManager.self) private var audioManager

  let albumArt: UIImage?
  private static let placeholder = UIImage(resource: .artPlaceholder)

  var body: some View {
    GeometryReader { geometry in
      TimelineView(.animation) { timeline in
        Image(uiImage: albumArt ?? Self.placeholder)
          .resizable()
          .scaledToFill()
          .scaleEffect(1.2)
          .frame(width: geometry.size.width, height: geometry.size.height)
          .albumArtWaveShader(time: audio.time,
                              smoothedBass: audio.bass,
                              smoothedMid: audio.mid,
                              smoothedHigh: audio.high)
          .onChange(of: timeline.date) { oldValue, newValue in
            let frameDt = min(Float(newValue.timeIntervalSince(oldValue)), 1.0 / 30.0)
            audio.update(from: audioManager.audioLevels, frameDt: frameDt)
          }
          .ignoresSafeArea()
      }
    }
    .accessibilityHidden(true)
  }
}
