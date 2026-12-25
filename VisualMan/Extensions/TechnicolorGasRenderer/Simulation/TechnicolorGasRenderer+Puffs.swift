//
//  TechnicolorGasRenderer+Puffs.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#if !targetEnvironment(simulator)
import Foundation
import simd

struct Puff {
  private(set) var age: Float = .infinity
  private(set) var strength: Float = 0
  private(set) var sustain: Float = 0
  private var peakLevel: Float = 0

  mutating func advance(by frameDt: Float, hit: Float, level: Float) {
    age += frameDt
    let force = simd_clamp(hit / TechnicolorGasRenderer.puffFullHit, 0, 1)
    if hit > TechnicolorGasRenderer.puffTrigger, age > TechnicolorGasRenderer.puffInterval {
      age = 0
      strength = force
      peakLevel = level
    } else if age < TechnicolorGasRenderer.puffAttack {
      strength = max(strength, force)
    }
    if age < TechnicolorGasRenderer.puffAirTime { peakLevel = max(peakLevel, level) }
    let share = level / max(peakLevel, 1e-3)
    sustain = simd_smoothstep(TechnicolorGasRenderer.puffSustainStart, TechnicolorGasRenderer.puffSustainFull, share)
  }

  func held(_ level: Float) -> Float {
    age < 2 * TechnicolorGasRenderer.puffAirTime ? max(level, peakLevel * max(pressure, air)) : level
  }

  var pressure: Float {
    guard age.isFinite else { return 0 }
    let rise = min((age + 0.01) / TechnicolorGasRenderer.puffAttack, 1)
    return strength * rise * exp(-max(age - TechnicolorGasRenderer.puffHold, 0) / TechnicolorGasRenderer.puffDecay)
  }

  var stream: Float {
    guard age.isFinite else { return TechnicolorGasRenderer.puffStream }
    let rest = (age - TechnicolorGasRenderer.puffRest) / TechnicolorGasRenderer.puffRest
    return TechnicolorGasRenderer.puffStream * max(simd_clamp(rest, 0, 1), sustain)
  }

  var gate: Float { max(pressure, stream) }

  var air: Float {
    let offset = (age - TechnicolorGasRenderer.puffAirTime) / (0.4 * TechnicolorGasRenderer.puffAirTime)
    return offset < 3 ? (1 - sustain) * exp(-offset * offset) : 0
  }

  func clearing(over frameDt: Float) -> Float {
    air * (1 - exp(-frameDt / TechnicolorGasRenderer.puffClearTime))
  }

  var swell: Float {
    pressure + TechnicolorGasRenderer.puffAir * strength * air
  }
}

struct BandDynamics {
  var envelope: Float = 0
  var fast: Float = 0
  var burst: Float = 0
  var puff = Puff()
}

extension TechnicolorGasRenderer {
  static func insideShare(_ position: Float, radius: Float, length: Float) -> Float {
    0.5 * (erf((length - position) / radius) + erf(position / radius))
  }

  func freshUniforms() -> [SIMD4<Float>] {
    var values = [SIMD4<Float>](repeating: .zero, count: Self.jetCount + 1)
    let sources = freshSources.prefix(Self.jetCount)
    values[0].x = Float(sources.count)
    for (index, source) in sources.enumerated() {
      values[index + 1] = SIMD4<Float>(source.x, source.y, 1 / (source.z * source.z), source.w)
    }
    return values
  }

  func expansionUniforms(active: Bool) -> [SIMD4<Float>] {
    var values = [SIMD4<Float>](repeating: .zero, count: Self.jetCount + 1)
    guard active else { return values }
    let width = Float(gridWidth), height = Float(gridHeight)
    var inflow: Float = 0
    for (index, source) in expansionSources.prefix(Self.jetCount).enumerated() {
      values[index + 1] = SIMD4<Float>(source.x, source.y, 1 / (source.z * source.z), source.w)
      inflow += source.w * .pi * source.z * source.z
        * Self.insideShare(source.x, radius: source.z, length: width)
        * Self.insideShare(source.y, radius: source.z, length: height)
    }
    values[0] = SIMD4<Float>(Float(min(expansionSources.count, Self.jetCount)), inflow / (width * height), 0, 0)
    return values
  }
}

#endif
