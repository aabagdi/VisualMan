//
//  LiquidLightRenderer+Uniforms.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/5/26.
//

#if !targetEnvironment(simulator)
import simd

struct LiquidLightDrops {
  var slot0: SIMD4<Float> = .zero
  var slot1: SIMD4<Float> = .zero
  var slot2: SIMD4<Float> = .zero
  var slot3: SIMD4<Float> = .zero
}

struct LiquidLightDropState {
  var state0: SIMD4<Float>
  var state1: SIMD4<Float>
  var state2: SIMD4<Float>
  var state3: SIMD4<Float>
}

struct LiquidLightPlate {
  var dyeA: SIMD4<Float>
  var dyeB: SIMD4<Float>
  var dyeC: SIMD4<Float>
  var dyeD: SIMD4<Float>
  var water: SIMD4<Float>
  var lamp: SIMD4<Float>
}

struct LiquidLightParams {
  var time: Float
  var bass: Float
  var mid: Float
  var high: Float
  var simSize: SIMD2<Float>
  var eps: Float
  var apertureRadius: Float
  var whiteLevel: Float
  var pad: Float = 0
  var slosh: SIMD2<Float>
  var plate: LiquidLightPlate
}

struct LiquidSeedParams {
  var simSize: SIMD2<Float>
  var eps: Float
}

struct LiquidAdvectParams {
  var simSize: SIMD2<Float>
  var tilt: SIMD2<Float>
  var frames: Float
  var time: Float
  var swirl: Float
  var press: Float
  var eps: Float
  var dishRadius: Float
  var pad1: Float = 0
  var pad2: Float = 0
  var drops: LiquidLightDrops
  var dropState: LiquidLightDropState
}

struct LiquidRelaxParams {
  var relaxDt: Float
  var mobility: Float
  var eps2: Float
  var acMobility: Float
  var roundingSeed: UInt32
}

struct LiquidFlowParams {
  var simSize: SIMD2<Float>
  var cell: SIMD2<Float>
  var pullX: SIMD4<Float>
  var pullY: SIMD4<Float>
  var dishRadius: Float
  var startScale: Float
  var frames: Float
  var softening: Float
  var cohesion: Float
  var cohesionRadius: Float
  var swirl: Float
  var restore: Float
  var carryRadius: Float
  var glassReach: Float
}

struct LiquidWaveParams {
  var extent: SIMD2<Float>
  var cell: SIMD2<Float>
  var push: SIMD2<Float>
  var dishRadius: Float
  var stepDt: Float
  var frameDt: Float
  var speedSquared: Float
  var damping: Float
  var smoothing: Float
  var depthCap: Float
  var speedCap: Float
  var startsFlat: UInt32
  var pad: Float = 0
  var spin: SIMD4<Float>
  var impacts: LiquidLightDrops
  var wakes: LiquidLightDrops
}

struct LiquidStirParams {
  var extent: SIMD2<Float>
  var tineRadius: Float
  var dishRadius: Float
  var strokeCount: UInt32
  var padA: UInt32 = 0
  var padB: UInt32 = 0
  var padC: UInt32 = 0
  var strokes: LiquidLightDrops
}

struct LiquidProbeParams {
  var simSize: SIMD2<Float>
  var center: SIMD2<Float>
  var offset: SIMD2<Float>
  var pad: SIMD2<Float> = .zero
}

struct LiquidReduceParams {
  var tileCount: UInt32
  var invCellCount: Float
}

struct BlurParams {
  var innerRadius: Float
  var outerRadius: Float
  var maxBlurRadius: Float
  var bass: Float
  var mid: Float
  var bloomRadius: Float
  var bloomStrength: Float
  var whiteLevel: Float
  var apertureRadius: Float
}

struct FeedbackParams {
  var frameDt: Float
  var time: Float
  var bass: Float
  var historyValid: UInt32
}

#endif
