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
      title: "Supertwisted Nematic (STN) Liquid Crystal Displays",
      role: "Reference panel design behind the press and tilt colours",
      attribution: "Scheffer & Nehring, 1997",
      license: nil,
      url: URL(string: "https://doi.org/10.1146/annurev.matsci.27.1.555"),
      note: """
        T. Scheffer and J. Nehring. Supertwisted nematic (STN) liquid \
        crystal displays. Annual Review of Materials Science, vol. 27, \
        pp. 555–583, 1997.
        """
    )

    CreditRow(
      title: "Extended Jones Matrix Method",
      role: "Light through the twisted layer when the display is pressed or tilted",
      attribution: "Yeh, 1982; Gu & Yeh, 1993",
      license: nil,
      url: URL(string: "https://doi.org/10.1364/JOSAA.10.000966"),
      note: """
        Pochi Yeh. Extended Jones matrix method. Journal of the Optical \
        Society of America, vol. 72, no. 4, pp. 507–513, 1982. \
        https://doi.org/10.1364/JOSA.72.000507

        Claire Gu and Pochi Yeh. Extended Jones matrix method. II. \
        Journal of the Optical Society of America A, vol. 10, no. 5, \
        pp. 966–973, 1993.
        """
    )

    CreditRow(
      title: "Extended Jones Matrix at Oblique Incidence",
      role: "Light through the twisted layer when the display is pressed or tilted",
      attribution: "Lien, 1990",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.103781"),
      note: """
        A. Lien. Extended Jones matrix representation for the twisted \
        nematic liquid-crystal display at oblique incidence. Applied \
        Physics Letters, vol. 57, no. 26, pp. 2767–2769, 1990.
        """
    )

    CreditRow(
      title: "Optics in Stratified and Anisotropic Media",
      role: "Independent check of the press and tilt colours",
      attribution: "Berreman, 1972",
      license: nil,
      url: URL(string: "https://doi.org/10.1364/JOSA.62.000502"),
      note: """
        Dwight W. Berreman. Optics in stratified and anisotropic media: \
        4×4-matrix formulation. Journal of the Optical Society of \
        America, vol. 62, no. 4, pp. 502–510, 1972.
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

    CreditRow(
      title: "Scanning Limitations of Liquid-Crystal Displays",
      role: "Line-at-a-time drive behind the streaks along rows and columns",
      attribution: "Alt & Pleshko, 1974",
      license: nil,
      url: URL(string: "https://doi.org/10.1109/T-ED.1974.17884"),
      note: """
        Paul M. Alt and Peter Pleshko. Scanning limitations of \
        liquid-crystal displays. IEEE Transactions on Electron Devices, \
        vol. 21, no. 2, pp. 146–155, 1974.
        """
    )

    CreditRow(
      title: "Addressing Techniques of Liquid Crystal Displays",
      role: "Crosstalk that depends on the picture shown",
      attribution: "Ruckmongathan, 2014",
      license: nil,
      url: URL(string: "https://doi.org/10.1002/9781118706398"),
      note: """
        Temkar N. Ruckmongathan. Addressing Techniques of Liquid \
        Crystal Displays. Wiley, 2014.
        """
    )
  }
}
