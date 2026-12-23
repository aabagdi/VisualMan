//
//  GameOfLifeRenderer+Lobes.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/19/26.
//

#if !targetEnvironment(simulator)
import simd

extension GameOfLifeRenderer {
  static let lobeAxisAtRest = SIMD2<Float>(0.8, -0.6)
  static let lobeAxisMinimumSpeed: Float = 3
  static let lobeAxisSmoothingSeconds: Float = 0.15

  func updateLobeAxis(ripple: GameOfLifeRippleParams) -> SIMD2<Float> {
    var sweep = SIMD2<Float>.zero
    var heaviestLoad: Float = 0
    for index in 0..<Int(ripple.touchCount) where ripple.touches[index].w > heaviestLoad {
      let touch = ripple.touches[index]
      heaviestLoad = touch.w
      sweep = SIMD2(touch.x, touch.y) - ripple.origins[index]
    }
    let speed = simd_length(sweep) / max(frameDt, 1e-4)
    guard speed >= Self.lobeAxisMinimumSpeed else { return lobeAxis }
    let heading = sweep / simd_length(sweep)
    let eased = lobeAxis + (heading - lobeAxis) * (1 - exp(-frameDt / Self.lobeAxisSmoothingSeconds))
    let length = simd_length(eased)
    lobeAxis = length > 1e-3 ? eased / length : heading
    return lobeAxis
  }
}
#endif
