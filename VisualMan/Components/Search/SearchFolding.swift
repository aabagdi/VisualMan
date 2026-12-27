//
//  SearchFolding.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Foundation

nonisolated enum SearchFolding {
  static let wildcard: Unicode.Scalar = "*"
  static let wildcardLetter: Unicode.Scalar = "\u{A66E}"

  private static let hangulInitials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ".unicodeScalars).map { [$0] }

  private static let hangulVowels = letterGroups(
    "ㅏ ㅐ ㅑ ㅒ ㅓ ㅔ ㅕ ㅖ ㅗ ㅗㅏ ㅗㅐ ㅗㅣ ㅛ ㅜ ㅜㅓ ㅜㅔ ㅜㅣ ㅠ ㅡ ㅡㅣ ㅣ"
  )

  private static let hangulFinals = letterGroups(
    "ㄱ ㄲ ㄱㅅ ㄴ ㄴㅈ ㄴㅎ ㄷ ㄹ ㄹㄱ ㄹㅁ ㄹㅂ ㄹㅅ ㄹㅌ ㄹㅍ ㄹㅎ ㅁ ㅂ ㅂㅅ ㅅ ㅆ ㅇ ㅈ ㅊ ㅋ ㅌ ㅍ ㅎ"
  )

  private static let replacements: [Unicode.Scalar: [Unicode.Scalar]] = {
    let groups: [(variants: String, replacement: String)] = [
      ("ٱ", "ا"), ("ۆۇۈۋ", "و"), ("ىیےېۍێ", "ي"), ("ةہھەۃ", "ه"),
      ("کڪ", "ك"), ("ں", "ن"), ("ڕ", "ر"), ("ڵ", "ل"), ("ـ", ""),
      ("ך", "כ"), ("ם", "מ"), ("ן", "נ"), ("ף", "פ"), ("ץ", "צ"),
      ("ς", "σ"), ("ൺ", "ണ"), ("ൻ", "ന"), ("ർ", "ര"), ("ൽ", "ല"), ("ൾ", "ള"), ("ൿ", "ക"),
      ("øɔ", "o"), ("ł", "l"), ("đðɗɖ", "d"), ("ı", "i"), ("ħ", "h"), ("ŋ", "n"), ("ŧ", "t"),
      ("əɛǝ", "e"), ("ɓ", "b"), ("ƙ", "k"), ("ƴ", "y"), ("æ", "ae"), ("œ", "oe"), ("þ", "th"),
    ]
    var replacements = [wildcardLetter: [wildcard]]
    for (variants, replacement) in groups {
      for variant in variants.unicodeScalars { replacements[variant] = Array(replacement.unicodeScalars) }
    }
    return replacements
  }()

  private static let vowelCombiningClasses: Set<UInt8> = [84, 91, 103, 118, 129, 130, 132]
  private static let kanaVoicingClass: UInt8 = 8

  private static let ethiopicHomophones: [UInt32: UInt32] = [
    0x1210: 0x1200, 0x1280: 0x1200, 0x1220: 0x1230, 0x12D0: 0x12A0, 0x1340: 0x1338,
  ]

  static func fold(_ text: String) -> String {
    let visible = text.precomposedStringWithCompatibilityMapping.unicodeScalars.filter {
      !$0.properties.isDefaultIgnorableCodePoint
    }
    let lettered = WordBoundaries.markingCensoredLetters(WordBoundaries.readingSymbolsAsLetters(String(visible)))
    let separated = WordBoundaries.separatingUnspacedWords(lettered)
    let normalized = separated.removingApostrophes.normalizedForSearch
    var folded = String.UnicodeScalarView()
    for scalar in simplifyingChinese(normalized).decomposedStringWithCanonicalMapping.unicodeScalars {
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
    let properties = scalar.properties
    if value < 0x80 { return [scalar] }
    if isOptionalMark(properties.canonicalCombiningClass.rawValue) { return [] }
    if properties.numericType == .decimal, let digit = properties.numericValue {
      return Array(String(Int(digit)).unicodeScalars)
    }
    switch value {
    case 0x0900...0x0DFF: return indicLetters(for: scalar)
    case 0x1100...0x1112: return hangulInitials[Int(value - 0x1100)]
    case 0x1161...0x1175: return hangulVowels[Int(value - 0x1161)]
    case 0x11A8...0x11C2: return hangulFinals[Int(value - 0x11A8)]
    case 0x1200...0x135A: return ethiopicLetters(for: scalar)
    case 0x30A1...0x30F6: return [Unicode.Scalar(value - 0x60) ?? scalar]
    default: return replacements[scalar] ?? [scalar]
    }
  }

  private static func isOptionalMark(_ combiningClass: UInt8) -> Bool {
    combiningClass != 0 && combiningClass != kanaVoicingClass && !vowelCombiningClasses.contains(combiningClass)
  }

  private static func indicLetters(for scalar: Unicode.Scalar) -> [Unicode.Scalar] {
    switch scalar {
    case "\u{0A71}": return []
    case "\u{0901}", "\u{0902}": return ["न"]
    case "\u{0A70}": return ["\u{0A02}"]
    default: break
    }
    let isCandrabindu = scalar.value & 0x7F == 1
    if isCandrabindu, let anusvara = Unicode.Scalar(scalar.value + 1) { return [anusvara] }
    return replacements[scalar] ?? [scalar]
  }

  private static func ethiopicLetters(for scalar: Unicode.Scalar) -> [Unicode.Scalar] {
    let row = scalar.value & ~7
    let consonant = ethiopicHomophones[row] ?? row
    let vowel = scalar.value & 7
    let soundsLikeFirstVowel = vowel == 3 && [0x1200, 0x12A0].contains(consonant)
    let letters = [Unicode.Scalar(consonant) ?? scalar]
    guard vowel > 0, !soundsLikeFirstVowel, let mark = Unicode.Scalar(0xE000 + vowel) else { return letters }
    return letters + [mark]
  }

  private static func letterGroups(_ text: String) -> [[Unicode.Scalar]] {
    text.split(separator: " ").map { Array($0.unicodeScalars) }
  }
}
