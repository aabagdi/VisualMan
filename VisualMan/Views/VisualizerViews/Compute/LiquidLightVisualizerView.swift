//
//  LiquidLightVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/7/26.
//

#if !targetEnvironment(simulator)
import SwiftUI
import Metal

struct LiquidLightVisualizerView: View {
  @Environment(\.visualizerTouchesEnabled) private var touchesEnabled

  private var config: MetalViewConfig {
    MetalViewConfig(
      clearColor: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1),
      backgroundColor: .black,
      pacesFrameRate: true,
      startFramesPerSecond: 120,
      colorSpace: LiquidLightRenderer.outputColorSpace,
      pixelFormat: LiquidLightRenderer.outputPixelFormat,
      wantsExtendedDynamicRange: LiquidLightRenderer.outputExtendedRange,
      standardRangeColorSpace: LiquidLightRenderer.standardRangeColorSpace,
      standardRangePixelFormat: LiquidLightRenderer.standardRangePixelFormat,
      tracksTouches: touchesEnabled,
      tracksTilt: touchesEnabled)
  }

  var body: some View {
    MetalVisualizerContainerView(
      config: config,
      factory: { device in await LiquidLightRenderer.create(device: device) })
  }
}

#endif
