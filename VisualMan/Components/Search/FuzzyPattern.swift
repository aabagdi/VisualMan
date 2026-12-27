//
//  FuzzyPattern.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

nonisolated enum FuzzyAlignment {
  case whole
  case prefix
  case anywhere
}

nonisolated enum FuzzySlot: Hashable {
  case phrase
  case word(Int)
  case skeleton
}

nonisolated struct FuzzyPattern {
  private enum Script {
    case alphabetic
    case hangul
    case ideographic
  }

  static let maximumLength = 64

  let letters: [Unicode.Scalar]
  let alignment: FuzzyAlignment
  let allowedTypos: Int

  init(_ letters: some Sequence<Unicode.Scalar>, alignment: FuzzyAlignment, typoSteps: [Int]? = nil) {
    let letters = Array(letters.prefix(Self.maximumLength))
    self.letters = letters
    self.alignment = alignment
    let steps = typoSteps ?? Self.typoSteps(for: Self.script(of: letters), alignment: alignment)
    allowedTypos = steps.prefix { $0 <= letters.count }.count
  }

  private static func typoSteps(for script: Script, alignment: FuzzyAlignment) -> [Int] {
    switch (script, alignment) {
    case (.alphabetic, .whole): [3, 6, 9]
    case (.alphabetic, .prefix): [4, 6, 9]
    case (.alphabetic, .anywhere): [6, 8, 10, 14]
    case (.hangul, .anywhere): [8, 14, 20]
    case (.hangul, _): [5, 10, 15]
    case (.ideographic, .anywhere): [4, 8, 12]
    case (.ideographic, _): [3, 6]
    }
  }

  private static func script(of letters: [Unicode.Scalar]) -> Script {
    let hangulCount = letters.count { (0x3131...0x318E).contains($0.value) }
    let ideographicCount = letters.count { $0.properties.isIdeographic || (0x3041...0x30FF).contains($0.value) }
    if ideographicCount * 2 > letters.count { return .ideographic }
    return hangulCount * 2 > letters.count ? .hangul : .alphabetic
  }
}
