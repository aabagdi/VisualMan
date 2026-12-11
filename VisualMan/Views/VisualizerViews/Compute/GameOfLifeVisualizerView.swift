//
//  GameOfLifeVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/12/26.
//

#if !targetEnvironment(simulator)
import SwiftUI
import Metal

struct GameOfLifeVisualizerView: View {
  @Environment(\.visualizerTouchesEnabled) private var touchesEnabled

  private var config: MetalViewConfig {
    MetalViewConfig(
      clearColor: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1),
      backgroundColor: .black,
      tracksTouches: touchesEnabled,
      tracksTilt: touchesEnabled)
  }

  var body: some View {
    MetalVisualizerContainerView(
      config: config,
      factory: { device in await GameOfLifeRenderer.create(device: device) })
  }
}

#endif
