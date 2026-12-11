//
//  TechnicolorGasVisualizerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/15/26.
//

#if !targetEnvironment(simulator)
import SwiftUI
import Metal

struct TechnicolorGasVisualizerView: View {
  @Environment(VisualizerSelection.self) private var visualizerSelection

  private static let config = MetalViewConfig(
    clearColor: MTLClearColor(red: 0, green: 0, blue: 0.0015, alpha: 1),
    pacesFrameRate: true,
    colorSpace: TechnicolorGasRenderer.outputColorSpace,
    pixelFormat: TechnicolorGasRenderer.outputPixelFormat,
    wantsExtendedDynamicRange: TechnicolorGasRenderer.outputExtendedRange,
    standardRangeColorSpace: TechnicolorGasRenderer.standardRangeColorSpace,
    standardRangePixelFormat: TechnicolorGasRenderer.standardRangePixelFormat)

  var body: some View {
    MetalVisualizerContainerView(
      config: Self.config,
      configuration: visualizerSelection.technicolorGasSolver,
      configure: { renderer, solver in renderer.solver = solver },
      factory: { device in await TechnicolorGasRenderer.create(device: device) })
  }
}

#endif
