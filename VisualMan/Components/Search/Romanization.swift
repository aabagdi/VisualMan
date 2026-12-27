//
//  Romanization.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Foundation

nonisolated enum Romanization {
  private static let japanese = Locale(identifier: "ja")

  private static let cyrillicSounds: [Character: String] = [
    "ж": "zh", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ь": "",
    "й": "y", "ы": "y", "э": "e", "ю": "yu", "я": "ya", "ё": "yo", "є": "ye", "ї": "yi",
  ]

  static func spellings(of text: String) -> [String] {
    let scalars = text.unicodeScalars
    guard scalars.contains(where: { $0.properties.isAlphabetic && $0.value > 0x24F }) else { return [] }
    let hasIdeographs = scalars.contains(where: \.properties.isIdeographic)
    let hasKana = scalars.contains { (0x3041...0x30FF).contains($0.value) || (0xFF66...0xFF9F).contains($0.value) }

    var spellings = [String]()
    if hasIdeographs || hasKana {
      let reading = japaneseReading(of: text)
      spellings += [reading, shorteningLongVowels(reading)]
    }
    if !hasKana { spellings.append(latinLetters(for: text)) }

    var seen: Set = [""]
    return spellings.map(foldedLatin).filter { seen.insert($0).inserted }
  }

  private static func foldedLatin(_ text: String) -> String {
    let folded = SearchFolding.fold(String(text.unicodeScalars.filter { !(0x2B0...0x2FF).contains($0.value) }))
    return folded.utf8.allSatisfy { $0 < 0x80 } ? folded : ""
  }

  private static func latinLetters(for text: String) -> String {
    let sounded = text.lowercased().map { cyrillicSounds[$0] ?? String($0) }.joined()
    let latin = sounded.applyingTransform(.toLatin, reverse: false) ?? sounded
    return latin.precomposedStringWithCanonicalMapping
      .replacing("ś", with: "sh")
      .replacing("ṣ", with: "sh")
  }

  private static func japaneseReading(of text: String) -> String {
    let string = text as CFString
    let tokenizer = CFStringTokenizerCreate(
      nil,
      string,
      CFRange(location: 0, length: CFStringGetLength(string)),
      kCFStringTokenizerUnitWordBoundary,
      japanese as CFLocale
    )
    var words = [String]()
    while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
      let reading = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription)
      if let word = reading as? String { words.append(word) }
    }
    return words.joined(separator: " ")
  }

  private static func shorteningLongVowels(_ reading: String) -> String {
    reading.replacing("ou", with: "o").replacing("oo", with: "o").replacing("uu", with: "u")
  }
}
