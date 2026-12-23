//
//  GameOfLifeRenderer+Patterns.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/13/26.
//

#if !targetEnvironment(simulator)
import Foundation

struct GameOfLifePattern {
  static let maxWidth = 32
  static let maxHeight = 40
  static let clearFlag: UInt32 = 8
  static let exactFlag: UInt32 = 16

  let width: Int
  let height: Int
  let rows: InlineArray<40, UInt32>
  let clearsSurroundings: Bool

  init(_ lines: [String], clearsSurroundings: Bool = true) {
    var rows = InlineArray<40, UInt32>(repeating: 0)
    for (rowIndex, line) in lines.prefix(Self.maxHeight).enumerated() {
      var mask: UInt32 = 0
      for (column, character) in line.prefix(Self.maxWidth).enumerated() where character == "O" {
        mask |= 1 << UInt32(column)
      }
      rows[rowIndex] = mask
    }
    self.rows = rows
    self.width = min(lines.map(\.count).max() ?? 0, Self.maxWidth)
    self.height = min(lines.count, Self.maxHeight)
    self.clearsSurroundings = clearsSurroundings
  }

  static let glider = GameOfLifePattern([
    ".O.",
    "..O",
    "OOO",
  ], clearsSurroundings: false)

  static let lightweightSpaceship = GameOfLifePattern([
    ".O..O",
    "O....",
    "O...O",
    "OOOO.",
  ])

  static let middleweightSpaceship = GameOfLifePattern([
    "...O..",
    ".O...O",
    "O.....",
    "O....O",
    "OOOOO.",
  ])

  static let heavyweightSpaceship = GameOfLifePattern([
    "...OO..",
    ".O....O",
    "O......",
    "O.....O",
    "OOOOOO.",
  ])

  static let rPentomino = GameOfLifePattern([
    ".OO",
    "OO.",
    ".O.",
  ])

  static let pulsar = GameOfLifePattern([
    "..OOO...OOO..",
    ".............",
    "O....O.O....O",
    "O....O.O....O",
    "O....O.O....O",
    "..OOO...OOO..",
    ".............",
    "..OOO...OOO..",
    "O....O.O....O",
    "O....O.O....O",
    "O....O.O....O",
    ".............",
    "..OOO...OOO..",
  ])

  static let pentadecathlon = GameOfLifePattern([
    "..O....O..",
    "OO.OOOO.OO",
    "..O....O..",
  ])

  static let toad = GameOfLifePattern([
    ".OOO",
    "OOO.",
  ])

  static let beacon = GameOfLifePattern([
    "OO..",
    "OO..",
    "..OO",
    "..OO",
  ])

  static let bassThreshold: Float = 0.15
  static let bassChanceGain: Float = 0.6
  static let bassChanceLimit: Float = 0.5
  static let spaceshipShare: Float = 0.2
  static let rPentominoBass: Float = 0.6
  static let rPentominoShare: Float = 0.04
  static let midThreshold: Float = 0.3
  static let midChanceGain: Float = 0.03
  static let highThreshold: Float = 0.15
  static let highChanceGain: Float = 0.12

  static func pick(bass: Float, mid: Float, high: Float,
                   roll: () -> Float = { Float.random(in: 0..<1) }) -> GameOfLifePattern? {
    if roll() < min(bassChanceLimit, max(0, (bass - bassThreshold) * bassChanceGain)) {
      let kind = roll()
      if bass > rPentominoBass && kind < rPentominoShare { return rPentomino }
      guard kind > 1 - spaceshipShare else { return glider }
      let size = roll()
      if size < 0.5 { return lightweightSpaceship }
      return size < 0.8 ? middleweightSpaceship : heavyweightSpaceship
    }
    if roll() < max(0, (mid - midThreshold) * midChanceGain) {
      return roll() < 0.5 ? pulsar : pentadecathlon
    }
    if roll() < max(0, (high - highThreshold) * highChanceGain) {
      return roll() < 0.5 ? toad : beacon
    }
    return nil
  }
}

extension GameOfLifeRenderer {
  func randomCell() -> SIMD2<Int> {
    SIMD2(Int.random(in: 0..<max(simWidth, 1)), Int.random(in: 0..<max(simHeight, 1)))
  }

  func placedStamp(width: Int, height: Int, clearsRing: Bool, at cell: SIMD2<Int>,
                   orientation: UInt32) -> GameOfLifeStamp? {
    let footprintPadding = clearsRing ? 2 : 0
    func fits(transposed: Bool) -> Bool {
      let boxWidth = transposed ? height : width
      let boxHeight = transposed ? width : height
      return boxWidth + footprintPadding <= simWidth && boxHeight + footprintPadding <= simHeight
    }
    var transform = orientation & 7
    if !fits(transposed: transform & 4 != 0) { transform ^= 4 }
    guard width > 0, height > 0, fits(transposed: transform & 4 != 0) else { return nil }

    var placed = GameOfLifeStamp()
    placed.width = UInt32(width)
    placed.height = UInt32(height)
    placed.originX = UInt32(max(0, min(cell.x, simWidth - 1)))
    placed.originY = UInt32(max(0, min(cell.y, simHeight - 1)))
    placed.transform = transform
    return placed
  }

  func stamp(_ pattern: GameOfLifePattern, at cell: SIMD2<Int>, orientation: UInt32,
             into params: inout GameOfLifeParams) {
    guard var placed = placedStamp(width: pattern.width, height: pattern.height,
                                   clearsRing: pattern.clearsSurroundings,
                                   at: cell, orientation: orientation) else { return }
    if pattern.clearsSurroundings { placed.transform |= GameOfLifePattern.clearFlag }
    placed.rows = pattern.rows
    params.stamp = placed
  }

  @discardableResult
  func startGun(at cell: SIMD2<Int>, orientation: UInt32) -> Bool {
    guard var placed = placedStamp(width: GameOfLifeGun.windowWidth, height: GameOfLifeGun.windowHeight,
                                   clearsRing: false, at: cell, orientation: orientation) else { return false }
    placed.transform |= GameOfLifePattern.exactFlag
    gun.run = GameOfLifeGunRun(stamp: placed, step: 0)
    return true
  }

  func advanceGun(mid: Float, into params: inout GameOfLifeParams,
                  roll: () -> Float = { Float.random(in: 0..<1) }) {
    if gun.run == nil {
      if gun.cooldownSteps > 0 {
        gun.cooldownSteps -= 1
        return
      }
      guard GameOfLifeGun.shouldStart(mid: mid, roll: roll),
            startGun(at: randomCell(), orientation: UInt32.random(in: 0..<8)) else { return }
    }
    guard var run = gun.run else { return }
    run.stamp.rows = GameOfLifeGun.frame(step: run.step)
    params.gunStamp = run.stamp
    run.step += 1
    if run.step >= GameOfLifeGun.lifetimeSteps {
      gun.run = nil
      gun.cooldownSteps = GameOfLifeGun.cooldownSteps
    } else {
      gun.run = run
    }
  }
}

struct GameOfLifeGunRun {
  var stamp: GameOfLifeStamp
  var step: Int
}

struct GameOfLifeGunState {
  var run: GameOfLifeGunRun?
  var cooldownSteps = 0
}

nonisolated enum GameOfLifeGun {
  static let seed = [
    "........................O...........",
    "......................O.O...........",
    "............OO......OO............OO",
    "...........O...O....OO............OO",
    "OO........O.....O...OO..............",
    "OO........O...O.OO....O.O...........",
    "..........O.....O.......O...........",
    "...........O...O....................",
    "............OO......................",
  ]
  static let windowMargin = 2
  static let windowWidth = seed.count + 2 * windowMargin
  static let windowHeight = (seed.first?.count ?? 0) + 2 * windowMargin
  static let leadInSteps = 6
  static let period = 30
  static let lifetimeSteps = 300
  static let cooldownSteps = 400
  static let midThreshold: Float = 0.3
  static let startChanceGain: Float = 0.004

  static let frames = record()

  static func frame(step: Int) -> InlineArray<40, UInt32> {
    frames[step < leadInSteps ? step : leadInSteps + (step - leadInSteps) % period]
  }

  static func shouldStart(mid: Float, roll: () -> Float = { Float.random(in: 0..<1) }) -> Bool {
    roll() < max(0, (mid - midThreshold) * startChanceGain)
  }

  static func record() -> [InlineArray<40, UInt32>] {
    let fieldWidth = 96
    let fieldHeight = 72
    let origin = 12
    var field = [Bool](repeating: false, count: fieldWidth * fieldHeight)
    for (seedRow, line) in seed.enumerated() {
      for (seedColumn, character) in line.enumerated() where character == "O" {
        field[(origin + seedRow) * fieldWidth + origin + seedColumn] = true
      }
    }

    var recorded = [InlineArray<40, UInt32>]()
    for _ in 0..<(leadInSteps + period) {
      var rows = InlineArray<40, UInt32>(repeating: 0)
      for windowRow in 0..<windowHeight {
        for windowColumn in 0..<windowWidth
        where field[(origin - windowMargin + windowColumn) * fieldWidth + origin - windowMargin + windowRow] {
          rows[windowRow] |= 1 << UInt32(windowColumn)
        }
      }
      recorded.append(rows)

      var next = [Bool](repeating: false, count: field.count)
      for fieldY in 1..<(fieldHeight - 1) {
        for fieldX in 1..<(fieldWidth - 1) {
          let index = fieldY * fieldWidth + fieldX
          var neighbours = 0
          for offsetY in -1...1 {
            for offsetX in -1...1 where offsetX != 0 || offsetY != 0 {
              neighbours += field[index + offsetY * fieldWidth + offsetX] ? 1 : 0
            }
          }
          next[index] = neighbours == 3 || (field[index] && neighbours == 2)
        }
      }
      field = next
    }
    return recorded
  }
}

#endif
