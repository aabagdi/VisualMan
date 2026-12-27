//
//  WordBoundaries.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import Foundation

nonisolated enum WordBoundaries {
  private static let edgeSymbols: [Character: Character] = ["$": "s", "€": "e", "¥": "y", "¢": "c"]
  private static let innerSymbols: [Character: Character] = ["!": "i", "@": "a"]

  static func readingSymbolsAsLetters(_ text: String) -> String {
    guard text.contains(where: { edgeSymbols[$0] != nil || innerSymbols[$0] != nil }) else { return text }
    let characters = Array(text)
    return String(characters.indices.map { position in
      let symbol = characters[position]
      let before = position > 0 ? characters[position - 1] : " "
      let after = position + 1 < characters.count ? characters[position + 1] : " "
      if let letter = innerSymbols[symbol], before.isLetter, after.isLetter { return letter }
      if let letter = edgeSymbols[symbol], before.isLetter || after.isLetter, !before.isNumber, !after.isNumber {
        return letter
      }
      return symbol
    })
  }

  static func markingCensoredLetters(_ text: String) -> String {
    guard text.contains("*") else { return text }
    return text.split(separator: " ", omittingEmptySubsequences: false)
      .map(markingCensoredLetters(in:))
      .joined(separator: " ")
  }

  private static func markingCensoredLetters(in word: Substring) -> String {
    let parts = word.split(separator: "*", omittingEmptySubsequences: false)
    let isSpelledOut = parts.count > 2 && parts.allSatisfy { $0.count == 1 }
    guard !word.hasPrefix("*"), !isSpelledOut else { return String(word) }

    var marked = ""
    var rest = word
    while let start = rest.firstIndex(of: "*") {
      marked += rest[..<start]
      let stars = rest[start...].prefix { $0 == "*" }
      rest = rest[stars.endIndex...]
      let followsLetter = marked.last?.isLetter ?? false
      let hidesLetters = followsLetter && (stars.count > 1 || rest.first?.isLetter ?? false)
      let replacement = hidesLetters ? Character(SearchFolding.wildcardLetter) : "*"
      marked += String(repeating: replacement, count: stars.count)
    }
    return marked + rest
  }

  static func separatingUnspacedWords(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: isWrittenWithoutSpaces) else { return text }
    let string = text as CFString
    let tokenizer = CFStringTokenizerCreate(
      nil,
      string,
      CFRange(location: 0, length: CFStringGetLength(string)),
      kCFStringTokenizerUnitWordBoundary,
      nil
    )
    var separated = ""
    while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
      let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
      let token = (text as NSString).substring(with: NSRange(location: range.location, length: range.length))
      if let last = separated.unicodeScalars.last, let first = token.unicodeScalars.first,
         isWrittenWithoutSpaces(last), isWrittenWithoutSpaces(first) {
        separated += " "
      }
      separated += token
    }
    return separated
  }

  private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3041...0x30FF: true
    default: scalar.properties.isIdeographic
    }
  }
}
