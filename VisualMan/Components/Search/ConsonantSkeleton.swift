//
//  ConsonantSkeleton.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

nonisolated enum ConsonantSkeleton {
  static let minimumLength = 3
  static let typoSteps = [6, 8]

  private static let latinPairs: [String: String] = [
    "sh": "s", "ts": "s", "tz": "s", "kh": "k", "ck": "k", "gh": "g", "zh": "g",
    "th": "t", "dh": "d", "ch": "c", "ph": "f",
  ]

  private static let latinConsonants = consonants([
    ("bv", "b"), ("pf", "f"), ("t", "t"), ("d", "d"), ("s", "s"), ("z", "z"), ("gj", "g"), ("kqcx", "k"),
    ("l", "l"), ("m", "m"), ("n", "n"), ("r", "r"),
  ])

  private static let abjadConsonants = consonants([
    ("بڤב", "b"), ("فپפ", "f"), ("تطثٹטת", "t"), ("دضذڈד", "d"), ("سصشסשצ", "s"), ("زظז", "z"),
    ("جغگژג", "g"), ("كقخקכ", "k"), ("چ", "c"), ("لל", "l"), ("مמ", "m"), ("نנ", "n"), ("رڑר", "r"),
  ])

  static func ofTitle(_ folded: String) -> String {
    let words = folded.split(separator: " ").map { word in
      word.count > 3 && word.hasPrefix("ال") ? "ال " + word.dropFirst(2) : String(word)
    }
    return skeleton(of: words.joined(separator: " ")) { letters in
      (letters.first.flatMap { abjadConsonants[$0] } ?? "", 1)
    }
  }

  static func ofQuery(_ folded: String) -> String {
    guard folded.utf8.allSatisfy({ $0 < 0x80 }) else { return "" }
    return skeleton(of: folded) { letters in
      if let consonant = latinPairs[String(letters.prefix(2))] { return (consonant, 2) }
      return (letters.first.flatMap { latinConsonants[$0] } ?? "", 1)
    }
  }

  private static func skeleton(of text: String, reading: (Substring) -> (consonant: String, length: Int)) -> String {
    text.split(separator: " ").map { word in
      var rest = word
      var previous = ""
      var skeleton = ""
      while !rest.isEmpty {
        let (consonant, length) = reading(rest)
        if consonant != previous { skeleton += consonant }
        previous = consonant
        rest = rest.dropFirst(length)
      }
      return skeleton
    }
    .filter { !$0.isEmpty }
    .joined(separator: " ")
  }

  private static func consonants(_ groups: [(letters: String, consonant: String)]) -> [Character: String] {
    var consonants = [Character: String]()
    for (letters, consonant) in groups {
      for letter in letters { consonants[letter] = consonant }
    }
    return consonants
  }
}
