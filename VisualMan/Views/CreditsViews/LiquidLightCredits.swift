//
//  LiquidLightCredits.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/23/26.
//

import SwiftUI

struct LiquidLightCredits: View {
  var body: some View {
    CreditRow(
      title: "Cahn–Hilliard Equation",
      role: "Separation of the coloured liquids",
      attribution: "Cahn & Hilliard, 1958",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.1744102"),
      note: """
        John W. Cahn and John E. Hilliard. Free Energy of a Nonuniform \
        System. I. Interfacial Free Energy. The Journal of Chemical \
        Physics, vol. 28, no. 2, pp. 258–267, 1958.
        """
    )
  }
}
