//
//  BarsVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/29/25.
//

import SwiftUI
import Dependencies

struct BarsVisualizerView: View {
  @Dependency(AudioEngineManager.self) private var audioManager
  @Dependency(VisualizerRecorder.self) private var recorder

  @State private var smoothedBars: [32 of Float] = .init(repeating: 0.0)

  var barCount: Int { smoothedBars.count }
  let barSpacing: CGFloat = 2
  let minBarHeight: CGFloat = 4

  private let attackTime: Float = 0.04
  private let releaseTime: Float = 0.12

  var body: some View {
    TimelineView(.animation) { timeline in
      GeometryReader { geometry in
        let totalSpacing = barSpacing * CGFloat(barCount - 1)
        let barWidth = (geometry.size.width - 32 - totalSpacing) / CGFloat(barCount)
        let cornerRadius = barWidth * 0.2077922078
        HStack(spacing: barSpacing) {
          ForEach(0..<barCount, id: \.self) { index in
            BarView(
              level: smoothedBars[index],
              index: index,
              totalBars: barCount,
              maxHeight: geometry.size.height,
              minHeight: minBarHeight,
              cornerRadius: cornerRadius
            )
          }
        }
        .padding(.horizontal)
      }
      .onChange(of: timeline.date) { oldValue, newValue in
        let frameDt = min(Float(newValue.timeIntervalSince(oldValue)), 0.1)
        updateSmoothedBars(frameDt: frameDt)
      }
    }
    .background(Color.black)
    .accessibilityHidden(true)
  }

  private func updateSmoothedBars(frameDt: Float) {
    let attackFactor = 1 - exp(-frameDt / attackTime)
    let releaseFactor = 1 - exp(-frameDt / releaseTime)
    var bars = smoothedBars
    let targets = audioManager.visualizerBars
    for barIndex in 0..<barCount {
      let target = targets[barIndex]
      let factor = target > bars[barIndex] ? attackFactor : releaseFactor
      bars[barIndex] += (target - bars[barIndex]) * factor
    }
    smoothedBars = bars
    if recorder.isRecording {
      recorder.recordBarsFrame(levels: bars)
    }
  }
}
