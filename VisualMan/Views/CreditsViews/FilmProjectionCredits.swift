//
//  FilmProjectionCredits.swift
//  VisualMan
//
//  Created on 12/3/26.
//

import SwiftUI

struct FilmProjectionCredits: View {
  var body: some View {
    CreditRow(
      title: "Film Flutter in a Projector",
      role: "Focus breathing in the projector gate",
      attribution: "Morton, DuMont, Repich & Brewen, 2003",
      license: nil,
      url: URL(string: "https://patents.google.com/patent/US6588904B2/en"),
      note: """
        Roger A. Morton, Christopher L. DuMont, Kenneth J. Repich, and \
        Alan T. Brewen. System for compensating for film flutter in a \
        motion picture projector. U.S. Patent 6,588,904 B2, July 8, \
        2003. Eastman Kodak Company.
        """
    )

    CreditRow(
      title: "Film Buckle",
      role: "Focus breathing in the projector gate",
      attribution: "Kurtz, Cobb & Repich, 2002",
      license: nil,
      url: URL(string: "https://patents.google.com/patent/US6501530B2/en"),
      note: """
        Andrew F. Kurtz, Joshua M. Cobb, and Kenneth J. Repich. Motion \
        picture film projector illumination system for minimizing film \
        buckle. U.S. Patent 6,501,530 B2, December 31, 2002. Eastman \
        Kodak Company.
        """
    )

    CreditRow(
      title: "High-Intensity Arcs and 35-mm Projection",
      role: "Film position in the gate under heat",
      attribution: "Carver, Talbot & Loomis, 1943",
      license: nil,
      url: URL(string: "https://ieeexplore.ieee.org/document/7251056"),
      note: """
        E. K. Carver, R. H. Talbot, and H. A. Loomis. Effect of \
        High-Intensity Arcs upon 35-mm Film Projection. Journal of the \
        Society of Motion Picture Engineers, vol. 41, no. 1, pp. 69–87, \
        July 1943.
        """
    )

    CreditRow(
      title: "The Technicolor Process",
      role: "Softer cyan record",
      attribution: "J. A. Ball, 1935",
      license: nil,
      url: URL(
        string: "https://www.eastman.org/sites/default/files/technicolor/pdfs/"
          + "Three-ColorCamera_TheThreeColorProcess.pdf"
      ),
      note: """
        J. A. Ball. The Technicolor Process of Three Color \
        Cinematography. Academy of Motion Picture Arts and Sciences, \
        Technicians Branch, Technical Bulletin, May 31, 1935.
        """
    )
  }
}
