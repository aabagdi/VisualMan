//
//  ThreeDBarsVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 8/1/25.
//

import SwiftUI
import RealityKit

struct ThreeDBarsVisualizerView: View {
  @State private var model = ThreeDBarsVisualizerViewModel()

  var body: some View {
    RealityView { content in
      content.camera = .virtual
      content.environment = .default
      #if !targetEnvironment(simulator)
      content.renderingEffects.customPostProcessing = .effect(ThreeDBarsRecordingEffect(tap: model.recordingTap))
      #endif
      content.add(await model.makeScene())
    }
    .background(.black)
    .ignoresSafeArea()
    .accessibilityHidden(true)
    .gesture(orbitGesture)
    .gesture(zoomGesture)
    .onAppear {
      model.startSmoothing()
    }
    .onDisappear {
      model.stopSmoothing()
    }
  }

  private var orbitGesture: some Gesture {
    DragGesture()
      .onChanged { value in
        model.orbit(translation: value.translation)
      }
      .onEnded { _ in
        model.endOrbit()
      }
  }

  private var zoomGesture: some Gesture {
    MagnifyGesture()
      .onChanged { value in
        model.zoom(magnification: value.magnification)
      }
      .onEnded { _ in
        model.endZoom()
      }
  }
}
