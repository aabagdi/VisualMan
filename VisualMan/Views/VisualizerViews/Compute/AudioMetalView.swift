//
//  AudioMetalView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/9/26.
//

#if !targetEnvironment(simulator)
import SwiftUI

struct AudioMetalView<R: MetalVisualizerRenderer>: View {
  let renderer: R
  var config: MetalViewConfig = MetalViewConfig()

  var body: some View {
    AudioCAMetalLayerView(renderer: renderer, config: config)
  }
}

#endif
