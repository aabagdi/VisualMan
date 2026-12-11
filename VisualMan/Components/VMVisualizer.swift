//
//  Visualizer.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/31/26.
//

import Foundation
import Observation

@Observable @MainActor
final class VisualizerSelection {
  var current: VMVisualizer = .bars
  var technicolorGasSolver: TechnicolorGasSolver = .pressureMultigrid
  var nowPlayingRequested = false
}

enum VMVisualizer: String, CaseIterable {
  case bars = "Bars"
  case threeD = "3D Bars"
  case album = "Album Art Waves"
  case julia = "Julia Set"
  case fireworks = "Fireworks"
  case interference = "Interference Pattern"
  case voronoi = "Voronoi Diagram"
  case aurora = "Aurora Borealis"
  case oscilloscope = "CRT Oscilloscope"
  case plasma = "Plasma"
  case metaball = "Lava Lamp"
  case technicolorGas = "Technicolor Gas"
  case liquidLight = "'60s Liquid Light"
  case gameOfLife = "LCD Game of Life"
  case abstractExpressionism = "Abstract Expressionism"

  var displayName: LocalizedStringResource {
    switch self {
    case .bars: "Bars"
    case .threeD: "3D Bars"
    case .album: "Album Art Waves"
    case .julia: "Julia Set"
    case .fireworks: "Fireworks"
    case .interference: "Interference Pattern"
    case .voronoi: "Voronoi Diagram"
    case .aurora: "Aurora Borealis"
    case .oscilloscope: "CRT Oscilloscope"
    case .plasma: "Plasma"
    case .metaball: "Lava Lamp"
    case .technicolorGas: "Technicolor Gas"
    case .liquidLight: "'60s Liquid Light"
    case .gameOfLife: "LCD Game of Life"
    case .abstractExpressionism: "Abstract Expressionism"
    }
  }

  var toolbarName: LocalizedStringResource {
    switch self {
    case .abstractExpressionism: "AbEx"
    default: displayName
    }
  }
}
