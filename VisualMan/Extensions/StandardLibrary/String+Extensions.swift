//
//  String+Extensions.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

import Foundation

nonisolated extension String {
  var normalizedForSearch: String {
    let folded = folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    let replaced = folded.replacingOccurrences(of: "&", with: " and ")
    let scalars = replaced.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
    return String(scalars).split(separator: " ").joined(separator: " ")
  }

  var removingApostrophes: String {
    filter { !"'’‘ʼʻ`׳״".contains($0) }
  }
}
