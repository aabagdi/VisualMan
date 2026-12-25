//
//  GasPlumeCredits.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

import SwiftUI

struct GasPlumeCredits: View {
  var body: some View {
    CreditRow(
      title: "Animating Suspended Particle Explosions",
      role: "Gas that swells as it leaves the nozzle",
      attribution: "Feldman, O'Brien & Arikan, 2003",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/882262.882336"),
      note: """
        Bryan E. Feldman, James F. O'Brien, and Okan Arikan. 2003. \
        Animating suspended particle explosions. ACM Transactions on \
        Graphics, vol. 22, no. 3, pp. 708–715.
        """
    )

    CreditRow(
      title: "Condensing Steam Jets and Plumes",
      role: "Size and shape of the steam puffs",
      attribution: "Fourcade et al., 2026",
      license: nil,
      url: URL(string: "https://arxiv.org/abs/2609.14787"),
      note: """
        N. Fourcade, F. Poydenot, P. Langlois, F. Barbe, N. \
        Sinnathamby, P. Claudin, and B. Andreotti. Size and Shape of \
        Condensing Steam Jets and Plumes. arXiv:2609.14787, 2026.
        """
    )

    CreditRow(
      title: "Quasi-2D Starting Jets and Puffs",
      role: "Plumes that slow down as they travel",
      attribution: "Lee, Lohse & Huisman, 2023",
      license: nil,
      url: URL(string: "https://doi.org/10.1016/j.ijmultiphaseflow.2023.104556"),
      note: """
        You-An Lee, Detlef Lohse, and Sander G. Huisman. Scalar \
        transport and nucleation in quasi-two-dimensional starting \
        jets and puffs. International Journal of Multiphase Flow, vol. \
        168, 104556, 2023.
        """
    )

    CreditRow(
      title: "Violent Expiratory Events",
      role: "Plumes that slow down as they travel",
      attribution: "Bourouiba, Dehandschoewercker & Bush, 2014",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/jfm.2014.88"),
      note: """
        Lydia Bourouiba, Eline Dehandschoewercker, and John W. M. \
        Bush. Violent expiratory events: on coughing and sneezing. \
        Journal of Fluid Mechanics, vol. 745, pp. 537–563, 2014.
        """
    )

    CreditRow(
      title: "Convective Cloud Formation and Evolution",
      role: "Rolling lobes on fresh gas",
      attribution: "Neyret, 1997",
      license: nil,
      url: URL(string: "https://doi.org/10.1007/978-3-7091-6874-5_8"),
      note: """
        Fabrice Neyret. Qualitative Simulation of Convective Cloud \
        Formation and Evolution. Computer Animation and Simulation \
        '97, pp. 113–124, 1997.
        """
    )

    CreditRow(
      title: "Plume and Pyroclastic Volcanic Ejections",
      role: "Rolling lobes on fresh gas",
      attribution: "Lastic et al., 2022",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/3522609"),
      note: """
        Maud Lastic, Damien Rohmer, Guillaume Cordonnier, Claude \
        Jaupart, Fabrice Neyret, and Marie-Paule Cani. Interactive \
        simulation of plume and pyroclastic volcanic ejections. \
        Proceedings of the ACM on Computer Graphics and Interactive \
        Techniques, vol. 5, no. 1, pp. 1–15, 2022.
        """
    )

    CreditRow(
      title: "Laboratory Cumulus Clouds",
      role: "Cauliflower shape of fresh gas",
      attribution: "Narasimha et al., 2011",
      license: nil,
      url: URL(string: "https://doi.org/10.1073/pnas.1112281108"),
      note: """
        Roddam Narasimha, Sourabh Suhas Diwan, Subrahmanyam Duvvuri, \
        K. R. Sreenivas, and G. S. Bhat. Laboratory simulations show \
        diabatic heating drives cumulus-cloud evolution and \
        entrainment. Proceedings of the National Academy of Sciences, \
        vol. 108, no. 39, pp. 16164–16169, 2011.
        """
    )

    CreditRow(
      title: "Fast Animation of Turbulence",
      role: "Turbulence carried along by the gas",
      attribution: "Narain, Sewall, Carlson & Lin, 2008",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/1409060.1409119"),
      note: """
        Rahul Narain, Jason Sewall, Mark Carlson, and Ming C. Lin. \
        2008. Fast animation of turbulence using energy transport and \
        procedural synthesis. ACM Transactions on Graphics, vol. 27, \
        no. 5, pp. 1–8.
        """
    )

    CreditRow(
      title: "Vortex Particle Method",
      role: "Drifting particles that spin the gas",
      attribution: "Selle, Rasmussen & Fedkiw, 2005",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/1073204.1073282"),
      note: """
        Andrew Selle, Nick Rasmussen, and Ronald Fedkiw. 2005. A \
        vortex particle method for smoke, water and explosions. ACM \
        Transactions on Graphics, vol. 24, no. 3, pp. 910–914.
        """
    )

    CreditRow(
      title: "Strained Spiral Vortex Model",
      role: "Open spiral shape of the vortices",
      attribution: "Lundgren, 1982",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.863957"),
      note: """
        T. S. Lundgren. Strained spiral vortex model for turbulent \
        fine structure. The Physics of Fluids, vol. 25, no. 12, pp. \
        2193–2203, 1982.
        """
    )

    CreditRow(
      title: "Vortices in the Inverse Energy Cascade",
      role: "Mix of vortex sizes",
      attribution: "Burgess & Scott, 2017",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/jfm.2016.756"),
      note: """
        B. H. Burgess and R. K. Scott. Scaling theory for vortices in \
        the two-dimensional inverse energy cascade. Journal of Fluid \
        Mechanics, vol. 811, pp. 742–756, 2017.
        """
    )

    CreditRow(
      title: "Scalar Mixing in the Mixing Layer",
      role: "Vortices at the edges of a puff that pair up and merge",
      attribution: "Hug, McMullan, Mifsud & Garrett, 2025",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/5.0267824"),
      note: """
        S. N. Hug, W. A. McMullan, J. Mifsud, and S. J. Garrett. \
        Resolved scalar mixing in large eddy simulations of the \
        laboratory mixing layer. Physics of Fluids, vol. 37, no. 4, \
        045148, 2025.
        """
    )

    CreditRow(
      title: "Eddy Viscosity for 2D Turbulence",
      role: "Small curls in old gas that calm down",
      attribution: "Guan & Hassanzadeh, 2026",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/jfm.2026.12056"),
      note: """
        Yifei Guan and Pedram Hassanzadeh. Semi-analytical \
        eddy-viscosity and backscattering closures for 2-D geophysical \
        turbulence. Journal of Fluid Mechanics, vol. 1043, R5, 2026.
        """
    )

    CreditRow(
      title: "Depicting Fire and Other Gaseous Phenomena",
      role: "Old gas that softens as it spreads",
      attribution: "Stam & Fiume, 1995",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/218380.218430"),
      note: """
        Jos Stam and Eugene Fiume. Depicting fire and other gaseous \
        phenomena using diffusion processes. Proceedings of SIGGRAPH \
        '95, pp. 129–136, 1995.
        """
    )
  }
}
