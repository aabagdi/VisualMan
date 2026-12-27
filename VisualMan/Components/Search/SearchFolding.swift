//
//  SearchFolding.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Foundation

nonisolated enum SearchFolding {
  private static let hangulInitials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ".unicodeScalars).map { [$0] }

  private static let hangulVowels = letterGroups(
    "ㅏ ㅐ ㅑ ㅒ ㅓ ㅔ ㅕ ㅖ ㅗ ㅗㅏ ㅗㅐ ㅗㅣ ㅛ ㅜ ㅜㅓ ㅜㅔ ㅜㅣ ㅠ ㅡ ㅡㅣ ㅣ"
  )

  private static let hangulFinals = letterGroups(
    "ㄱ ㄲ ㄱㅅ ㄴ ㄴㅈ ㄴㅎ ㄷ ㄹ ㄹㄱ ㄹㅁ ㄹㅂ ㄹㅅ ㄹㅌ ㄹㅍ ㄹㅎ ㅁ ㅂ ㅂㅅ ㅅ ㅆ ㅇ ㅈ ㅊ ㅋ ㅌ ㅍ ㅎ"
  )

  private static let replacements: [Unicode.Scalar: [Unicode.Scalar]] = [
    "أ": ["ا"], "إ": ["ا"], "آ": ["ا"], "ٱ": ["ا"],
    "ؤ": ["و"], "ئ": ["ي"], "ى": ["ي"], "ی": ["ي"], "ة": ["ه"], "ک": ["ك"], "ـ": [],
    "ø": ["o"], "ł": ["l"], "đ": ["d"], "ı": ["i"], "æ": ["a", "e"], "œ": ["o", "e"],
  ]

  static func fold(_ text: String) -> String {
    let compatible = text.precomposedStringWithCompatibilityMapping
    let normalized = compatible.removingApostrophes.normalizedForSearch.precomposedStringWithCanonicalMapping
    var folded = String.UnicodeScalarView()
    for scalar in simplifyingChinese(normalized).unicodeScalars {
      folded.append(contentsOf: letters(for: scalar))
    }
    return String(folded).split(separator: " ").joined(separator: " ")
  }

  private static func simplifyingChinese(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: \.properties.isIdeographic) else { return text }
    return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
  }

  private static func letters(for scalar: Unicode.Scalar) -> [Unicode.Scalar] {
    let value = scalar.value
    switch value {
    case ..<0x80:
      return [scalar]
    case 0x0591...0x05C7, 0x064B...0x065F, 0x0670, 0x06D6...0x06DC, 0x06DF...0x06E4, 0x06E7...0x06E8, 0x06EA...0x06ED:
      return []
    case 0x30A1...0x30F6:
      return [Unicode.Scalar(value - 0x60) ?? scalar]
    case 0xAC00...0xD7A3:
      let syllable = Int(value - 0xAC00)
      let final = syllable % 28
      return hangulInitials[syllable / 588]
        + hangulVowels[syllable % 588 / 28]
        + (final > 0 ? hangulFinals[final - 1] : [])
    case 0x1100...0x1112:
      return hangulInitials[Int(value - 0x1100)]
    case 0x1161...0x1175:
      return hangulVowels[Int(value - 0x1161)]
    case 0x11A8...0x11C2:
      return hangulFinals[Int(value - 0x11A8)]
    default:
      return replacements[scalar] ?? [scalar]
    }
  }

  private static func letterGroups(_ text: String) -> [[Unicode.Scalar]] {
    text.split(separator: " ").map { Array($0.unicodeScalars) }
  }
}
