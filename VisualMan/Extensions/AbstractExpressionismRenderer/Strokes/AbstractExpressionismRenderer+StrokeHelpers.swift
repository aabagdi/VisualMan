//
//  AbstractExpressionismRenderer+StrokeHelpers.swift
//  VisualMan
//
//  Created by on 4/25/26.
//

#if !targetEnvironment(simulator)
import Metal
import simd

extension AbstractExpressionismRenderer {
  static let compositionAnchors: [SIMD2<Float>] = [
    SIMD2(-0.22, 0.24),
    SIMD2( 0.28, -0.20),
    SIMD2( 0.08, 0.30),
    SIMD2(-0.24, -0.12),
  ]

  func nextSeed() -> Float {
    strokeSeed &+= 1
    var hashState = strokeSeed &* 2654435769
    hashState ^= hashState >> 16
    hashState &*= 0x85EBCA6B
    hashState ^= hashState >> 13
    hashState &*= 0xC2B2AE35
    hashState ^= hashState >> 16
    return Float(hashState >> 8) * (1.0 / 16_777_216.0)
  }

  private static let permanentDurabilityBase: Float = 0.80
  private static let permanentDurabilityJitter: Float = 0.15
  private static let stickyDurabilityBase: Float = 0.35
  private static let stickyDurabilityJitter: Float = 0.30

  func pickDurability(permanentChance: Float, stickyChance: Float) -> Float {
    assert(permanentChance + stickyChance <= 1,
           "permanentChance + stickyChance must be <= 1; got \(permanentChance + stickyChance)")
    let roll = nextSeed()
    if roll < permanentChance {
      return Self.permanentDurabilityBase + nextSeed() * Self.permanentDurabilityJitter
    } else if roll < permanentChance + stickyChance {
      return Self.stickyDurabilityBase + nextSeed() * Self.stickyDurabilityJitter
    } else {
      return 0
    }
  }

  func packColorW(shape: Float, durability: Float) -> Float {
    return shape + durability
  }

  func pickCurvature(zeroChance: Float, midThreshold: Float,
                     ampBase: Float, ampJitter: Float) -> Float {
    let curveRoll = nextSeed()
    if curveRoll < zeroChance { return 0 }
    let amp = ampBase + nextSeed() * ampJitter
    let dir: Float = nextSeed() < 0.5 ? 1 : -1
    if curveRoll < midThreshold { return amp * dir }
    return (1.0 + amp) * dir
  }

  func compositionFocus() -> SIMD2<Float> {
    let anchorClock = time * 0.06 + songSeed * 7.3
    let anchors = Self.compositionAnchors
    let cycle = Float(anchors.count)
    let phase = anchorClock.truncatingRemainder(dividingBy: cycle)
    let fromIndex = Int(phase) % anchors.count
    let toIndex = (fromIndex + 1) % anchors.count
    let fraction = phase - Float(fromIndex)
    let blend = fraction * fraction * (3 - 2 * fraction)

    let fromAnchor = anchors[fromIndex]
    let toAnchor = anchors[toIndex]
    let lerped = fromAnchor * (1 - blend) + toAnchor * blend

    let jitterX = sin(anchorClock * 3.7 + songSeed * 1.7) * 0.04
    let jitterY = cos(anchorClock * 4.1 + songSeed * 2.3) * 0.04

    return lerped + SIMD2(jitterX, jitterY)
  }

  func sampleGesturedStroke(suggestedPos: SIMD2<Float>,
                            suggestedAngle: Float,
                            continueProb: Float = 0.70)
  -> (pos: SIMD2<Float>, angle: Float) {
    let timedOut = (wallClock - currentGestureStarted)
    > Self.gestureTimeoutSeconds
    let active = currentGestureRemaining > 0 && !timedOut

    if active && nextSeed() < continueProb {
      currentGestureRemaining -= 1
      let along = (nextSeed() - 0.5) * 2.0 * currentGestureSpan
      let perp  = (nextSeed() - 0.5) * 0.08
      let cosine = cos(currentGestureAngle)
      let sine = sin(currentGestureAngle)
      let offset = SIMD2(along * cosine - perp * sine,
                         along * sine + perp * cosine)
      let pos = currentGestureCenter + offset
      let jitter = (nextSeed() - 0.5) * (10.0 * .pi / 180.0)
      return (pos: pos, angle: currentGestureAngle + jitter)
    }

    currentGestureRemaining = 1 + Int(nextSeed() * 4.0)
    currentGestureAngle = suggestedAngle
    currentGestureCenter = suggestedPos
    currentGestureStarted = wallClock
    currentGestureSpan = 0.18 + nextSeed() * 0.20
    return (pos: suggestedPos, angle: suggestedAngle)
  }

  private func flowIndex(at point: SIMD2<Float>) -> Int {
    let gridSize = Float(Self.flowGridSize)
    let normalizedX = max(0, min(0.999, point.x + 0.5))
    let normalizedY = max(0, min(0.999, point.y + 0.5))
    let cellX = Int(normalizedX * gridSize)
    let cellY = Int(normalizedY * gridSize)
    return cellY * Self.flowGridSize + cellX
  }

  func depositFlow(at point: SIMD2<Float>, angle: Float, weight: Float = 1.0) {
    let gridSize = Self.flowGridSize
    let gridExtent = Float(gridSize)
    let gridCoordX = (point.x + 0.5) * gridExtent
    let gridCoordY = (point.y + 0.5) * gridExtent
    let dir = SIMD2<Float>(cos(angle), sin(angle))
    let scaledWeight = weight * Self.flowDepositWeight
    let footprintCx = Int(gridCoordX)
    let footprintCy = Int(gridCoordY)
    for cellDy in -1...1 {
      for cellDx in -1...1 {
        let cellX = footprintCx + cellDx
        let cellY = footprintCy + cellDy
        guard cellX >= 0, cellX < gridSize, cellY >= 0, cellY < gridSize else { continue }
        let dist2 = Float(cellDx * cellDx + cellDy * cellDy)
        let falloff = exp(-dist2 * 0.7)
        flowField[cellY * gridSize + cellX] += dir * (scaledWeight * falloff)
      }
    }
  }

  var frameScale: Float { frameDt * 60 }

  func perFrameChance(_ chanceAt60Hz: Float) -> Float {
    1 - pow(1 - chanceAt60Hz, frameScale)
  }

  func decayFlow() {
    let decay = pow(Self.flowDecayPerFrame, frameScale)
    for cellIndex in 0..<flowField.count {
      flowField[cellIndex] *= decay
    }
  }

  private func densityIndex(at point: SIMD2<Float>) -> Int {
    let gridSize = Float(Self.densityGridSize)
    let normalizedX = max(0, min(0.999, point.x + 0.5))
    let normalizedY = max(0, min(0.999, point.y + 0.5))
    let cellX = Int(normalizedX * gridSize)
    let cellY = Int(normalizedY * gridSize)
    return cellY * Self.densityGridSize + cellX
  }

  func depositDensity(at point: SIMD2<Float>, weight: Float = 1.0) {
    let gridSize = Self.densityGridSize
    let gridExtent = Float(gridSize)
    let gridCoordX = (point.x + 0.5) * gridExtent
    let gridCoordY = (point.y + 0.5) * gridExtent
    let scaledWeight = weight * Self.densityDepositWeight
    let footprintCx = Int(gridCoordX)
    let footprintCy = Int(gridCoordY)
    for cellDy in -1...1 {
      for cellDx in -1...1 {
        let cellX = footprintCx + cellDx
        let cellY = footprintCy + cellDy
        guard cellX >= 0, cellX < gridSize, cellY >= 0, cellY < gridSize else { continue }
        let dist2 = Float(cellDx * cellDx + cellDy * cellDy)
        let falloff = exp(-dist2 * 0.7)
        densityGrid[cellY * gridSize + cellX] += scaledWeight * falloff
        let idx = cellY * gridSize + cellX
        paintedGrid[idx] = min(1, paintedGrid[idx] + weight * 0.6 * falloff)
      }
    }
  }

  static let paintedThreshold: Float = 0.35
  static let mostlyPaintedFraction: Float = 0.55

  func isPainted(at point: SIMD2<Float>) -> Bool {
    paintedGrid[densityIndex(at: point)] >= Self.paintedThreshold
  }

  var paintedFraction: Float {
    let painted = paintedGrid.reduce(0) { $0 + ($1 >= Self.paintedThreshold ? 1 : 0) }
    return Float(painted) / Float(paintedGrid.count)
  }

  func whiteAllowed(at point: SIMD2<Float>) -> Bool {
    isPainted(at: point) || paintedFraction >= Self.mostlyPaintedFraction
  }

  func consumeDensity(at point: SIMD2<Float>, amount: Float = 0.6) {
    let gridSize = Self.densityGridSize
    let gridExtent = Float(gridSize)
    let gridCoordX = (point.x + 0.5) * gridExtent
    let gridCoordY = (point.y + 0.5) * gridExtent
    let footprintCx = Int(gridCoordX)
    let footprintCy = Int(gridCoordY)
    for cellDy in -2...2 {
      for cellDx in -2...2 {
        let cellX = footprintCx + cellDx
        let cellY = footprintCy + cellDy
        guard cellX >= 0, cellX < gridSize, cellY >= 0, cellY < gridSize else { continue }
        let dist2 = Float(cellDx * cellDx + cellDy * cellDy)
        let falloff = exp(-dist2 * 0.5)
        let idx = cellY * gridSize + cellX
        densityGrid[idx] = max(0, densityGrid[idx] - amount * falloff)
      }
    }
  }

  func decayDensity() {
    let decay = pow(Self.densityDecayPerFrame, frameScale)
    for cellIndex in 0..<densityGrid.count {
      densityGrid[cellIndex] *= decay
    }
  }

  func sampleDensity(at point: SIMD2<Float>) -> Float {
    return densityGrid[densityIndex(at: point)]
  }

  func attentionStrength(at point: SIMD2<Float>) -> Float {
    let noiseClock = wallClock * 0.012
    let coarsePoint = SIMD2(point.x * 1.5 + noiseClock,
                   point.y * 1.5 + noiseClock * 0.7)
    let finePoint = SIMD2(point.x * 3.2 - noiseClock * 0.4,
                   point.y * 3.2 + noiseClock * 0.3)
    let coarseNoise = simplexLike(coarsePoint)
    let fineNoise = simplexLike(finePoint) * 0.4
    let combined = coarseNoise + fineNoise
    return min(1.0, max(0.0, combined * 0.5 + 0.55))
  }

  private func simplexLike(_ point: SIMD2<Float>) -> Float {
    let cell = SIMD2(floor(point.x), floor(point.y))
    let fraction = point - cell
    let smoothed = fraction * fraction * (SIMD2<Float>(repeating: 3.0) - 2.0 * fraction)
    let h00 = hashCell(cell + SIMD2(0, 0))
    let h10 = hashCell(cell + SIMD2(1, 0))
    let h01 = hashCell(cell + SIMD2(0, 1))
    let h11 = hashCell(cell + SIMD2(1, 1))
    let mix0 = h00 + (h10 - h00) * smoothed.x
    let mix1 = h01 + (h11 - h01) * smoothed.x
    return (mix0 + (mix1 - mix0) * smoothed.y) * 2.0 - 1.0
  }

  private func hashCell(_ cell: SIMD2<Float>) -> Float {
    var hash = cell.x * 12.9898 + cell.y * 78.233
    hash = sin(hash) * 43758.5453
    return hash - floor(hash)
  }

  func applyDensityBias(at suggested: SIMD2<Float>,
                        dispersion: Float = 0.30) -> SIMD2<Float> {
    let dHere = sampleDensity(at: suggested)
    if dHere < 0.4 { return suggested }

    var best = suggested
    var bestD = dHere
    for _ in 0..<4 {
      let positionDx = (nextSeed() * 2 - 1) * dispersion
      let positionDy = (nextSeed() * 2 - 1) * dispersion
      let candidate = SIMD2(
        max(-0.50, min(0.50, suggested.x + positionDx)),
        max(-0.55, min(0.55, suggested.y + positionDy)))
      let candidateDensity = sampleDensity(at: candidate)
      if candidateDensity < bestD {
        best = candidate
        bestD = candidateDensity
      }
    }

    let biasStrength = min(Self.densityMaxBias,
                           (dHere - 0.4) / 2.0)
    return suggested + (best - suggested) * biasStrength
  }

  func findStrongestTarget(minDensity: Float = 0.50)
  -> (pos: SIMD2<Float>, density: Float)? {
    let gridSize = Self.densityGridSize
    let gridExtent = Float(gridSize)
    var bestIdx = -1
    var bestD: Float = minDensity
    for cellIndex in 0..<densityGrid.count where densityGrid[cellIndex] > bestD {
      bestD = densityGrid[cellIndex]
      bestIdx = cellIndex
    }
    guard bestIdx >= 0 else { return nil }
    let cellRow = bestIdx / gridSize
    let cellColumn = bestIdx % gridSize
    let targetCx = (Float(cellColumn) + 0.5) / gridExtent - 0.5
    let targetCy = (Float(cellRow) + 0.5) / gridExtent - 0.5
    let jitterScale = 0.5 / gridExtent
    let jitterX = (nextSeed() - 0.5) * jitterScale
    let jitterY = (nextSeed() - 0.5) * jitterScale
    return (SIMD2(targetCx + jitterX, targetCy + jitterY), bestD)
  }

  func sampleFlow(at point: SIMD2<Float>) -> SIMD2<Float> {
    return flowField[flowIndex(at: point)]
  }

  func localStrokeAngle(at point: SIMD2<Float>) -> Float {
    let scale: Float = 1.6
    let phase = songSeed * 3.7
    let analyticX = sin(point.x * scale + phase)
    + 0.5 * cos(point.y * scale * 1.3 + phase * 1.7)
    let analyticY = cos(point.x * scale * 1.1 + phase * 0.9)
    + 0.5 * sin(point.y * scale + phase * 1.3)
    let analytic = SIMD2<Float>(analyticX, analyticY)

    let flow = sampleFlow(at: point)
    let flowMag = simd_length(flow)

    if flowMag < 0.05 {
      return atan2(analytic.y, analytic.x)
    }

    let blend = min(flowMag / 2.0, Self.flowMaxBlend)
    let analyticDir = simd_normalize(analytic)
    let flowDir = flow / flowMag
    let blended = analyticDir * (1 - blend) + flowDir * blend
    return atan2(blended.y, blended.x)
  }

  func splatterFocus() -> SIMD2<Float> {
    let focusClock = time + songSeed * 11.9
    let focusX = sin(focusClock * 0.45 + songSeed * 3.1) * 0.32
    + cos(focusClock * 1.10 + songSeed * 5.7) * 0.14
    let focusY = cos(focusClock * 0.38 + songSeed * 2.3) * 0.38
    + sin(focusClock * 0.95 + songSeed * 4.1) * 0.15
    return SIMD2(focusX, focusY)
  }

  func trailHash(_ first: UInt32, _ second: UInt32) -> Float {
    var hashState = first &+ second &* 1664525
    hashState ^= hashState &>> 16
    hashState = hashState &* 2246822507
    hashState ^= hashState &>> 13
    hashState = hashState &* 3266489917
    hashState ^= hashState &>> 16
    return Float(hashState) / Float(UInt32.max)
  }
}

#endif
