//
//  LCDRippleCredits.swift
//  VisualMan
//
//  Created on 12/10/26.
//

import SwiftUI

struct LCDRippleCredits: View {
  var body: some View {
    CreditRow(
      title: "Ripple Phenomenon of Displays",
      role: "Ripple travelling out from a press",
      attribution: "Lee, Liu & Lee, 2013",
      license: nil,
      url: URL(string: "https://doi.org/10.1002/jsid.168"),
      note: """
        Yu-Jung Lee, Tzong-Shi Liu, and Yu-Ching Lee. Ripple phenomenon \
        of displays with nematic liquid crystal. Journal of the Society \
        for Information Display, vol. 21, no. 4, pp. 173–179, 2013.
        """
    )

    CreditRow(
      title: "Cell Gap Under Touch Force",
      role: "Dent in the cell gap under a finger",
      attribution: "Vepakomma, Pandey, Ishikawa & Koona, 2013",
      license: nil,
      url: URL(string: "https://doi.org/10.1002/sdtp.23"),
      note: """
        K. Hemanth Vepakomma, Manoj Pandey, Tomohiro Ishikawa, and R. \
        Koona. Paper No P41: Predicting Change in Cell Gap in LCD Panels \
        Subjected to Touch Force. SID Symposium Digest of Technical \
        Papers, vol. 44, no. S1, pp. 144–147, 2013.
        """
    )

    CreditRow(
      title: "Supertwisted Birefringence Effect",
      role: "Yellow-green and dark states of the display",
      attribution: "Scheffer & Nehring, 1984",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.95048"),
      note: """
        T. J. Scheffer and J. Nehring. A new, highly multiplexable \
        liquid crystal display. Applied Physics Letters, vol. 45, no. \
        10, pp. 1021–1023, 1984.
        """
    )

    CreditRow(
      title: "Liquid Crystals for Electro-Optic Applications",
      role: "Twist and retardation of the display",
      attribution: "Kelly & O'Neill, 2001",
      license: nil,
      url: URL(string: "https://booksite.elsevier.com/9780125137454/pdf/nal0701.pdf"),
      note: """
        S. M. Kelly and M. O'Neill. Liquid Crystals for Electro-Optic \
        Applications. In H. S. Nalwa, editor, Handbook of Advanced \
        Electronic and Photonic Materials and Devices, vol. 7, chapter \
        1. Academic Press, 2001.
        """
    )

    CreditRow(
      title: "Analytic CIE Color Matching Functions",
      role: "Spectrum to colour for the pressed display",
      attribution: "Wyman, Sloan & Shirley, 2013",
      license: nil,
      url: URL(string: "https://jcgt.org/published/0002/02/01/"),
      note: """
        Chris Wyman, Peter-Pike Sloan, and Peter Shirley. Simple \
        Analytic Approximations to the CIE XYZ Color Matching \
        Functions. Journal of Computer Graphics Techniques (JCGT), \
        vol. 2, no. 2, pp. 1–11, 2013.
        """
    )
  }
}
