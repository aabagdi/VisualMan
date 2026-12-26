//
//  GameOfLifeCredits.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/23/26.
//

import Foundation

extension Credit {
  static let gameOfLifeRules: [Credit] = [
    Credit(
      title: "Game of Life",
      role: "Rules of the cellular automaton",
      attribution: "John Horton Conway, 1970",
      license: nil,
      url: URL(string: "https://doi.org/10.1038/scientificamerican1070-120"),
      note: """
        First published in: Martin Gardner. Mathematical Games: The \
        fantastic combinations of John Conway's new solitaire game \
        “life”. Scientific American, vol. 223, no. 4, pp. 120–123, \
        October 1970.
        """
    ),
    Credit(
      title: "Glider Gun",
      role: "Pattern that fires a stream of gliders",
      attribution: "Bill Gosper, 1970",
      license: nil,
      url: URL(string: "https://doi.org/10.1038/scientificamerican0271-112"),
      note: """
        Described in: Martin Gardner. Mathematical Games: On cellular \
        automata, self-reproduction, the Garden of Eden and the game \
        “life”. Scientific American, vol. 224, no. 2, pp. 112–117, \
        February 1971.
        """
    ),
  ]
}
