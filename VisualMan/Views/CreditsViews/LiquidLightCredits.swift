//
//  LiquidLightCredits.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/23/26.
//

import Foundation

extension Credit {
  static let liquidLightPapers: [Credit] = [
    Credit(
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
    ),
    Credit(
      title: "Nonlocal Reaction–Diffusion Equations and Nucleation",
      role: "Blobs that round off without losing dye",
      attribution: "Rubinstein & Sternberg, 1992",
      license: nil,
      url: URL(string: "https://doi.org/10.1093/imamat/48.3.249"),
      note: """
        Jacob Rubinstein and Peter Sternberg. Nonlocal \
        reaction–diffusion equations and nucleation. IMA Journal of \
        Applied Mathematics, vol. 48, no. 3, pp. 249–264, 1992.
        """
    ),
    Credit(
      title: "Two-Layer Fluid Flows on Inclined Surfaces",
      role: "Layered liquids running down an open, tilted dish",
      attribution: "Shah, Pegler & Minchew, 2021",
      license: "CC BY 4.0",
      url: URL(string: "https://doi.org/10.1017/jfm.2021.273"),
      note: """
        Kasturi S. Shah, Samuel S. Pegler, and Brent M. Minchew. \
        Two-layer fluid flows on inclined surfaces. Journal of Fluid \
        Mechanics, vol. 917, A54, 2021.
        """
    ),
    Credit(
      title: "Pinchoff and Reconnection in a Hele-Shaw Cell",
      role: "Liquids of different weight pushing past each other",
      attribution: "Lee, Lowengrub & Goodman, 2002",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.1425843"),
      note: """
        Hyeong-Gi Lee, J. S. Lowengrub, and J. Goodman. Modeling \
        pinchoff and reconnection in a Hele-Shaw cell. I. The models \
        and their calibration. Physics of Fluids, vol. 14, no. 2, \
        pp. 492–513, 2002. II. Analysis and simulation in the \
        nonlinear regime. Physics of Fluids, vol. 14, no. 2, \
        pp. 514–545, 2002.
        """
    ),
    Credit(
      title: "Multigrid for the Cahn–Hilliard–Hele–Shaw System",
      role: "Pressure that keeps the liquid inside the walls",
      attribution: "Wise, 2010",
      license: nil,
      url: URL(string: "https://doi.org/10.1007/s10915-010-9363-4"),
      note: """
        S. M. Wise. Unconditionally Stable Finite Difference, \
        Nonlinear Multigrid Simulation of the \
        Cahn-Hilliard-Hele-Shaw System of Equations. Journal of \
        Scientific Computing, vol. 44, pp. 38–68, 2010.
        """
    ),
    Credit(
      title: "Mean Curvature Flow with Conservation of the Volume",
      role: "Keeping each dye's volume as the dish tilts",
      attribution: "Brassel & Bretin, 2011",
      license: nil,
      url: URL(string: "https://doi.org/10.1002/mma.1426"),
      note: """
        Morgan Brassel and Elie Bretin. A modified phase field \
        approximation for mean curvature flow with conservation of \
        the volume. Mathematical Methods in the Applied Sciences, \
        vol. 34, no. 10, pp. 1157–1180, 2011.
        """
    ),
    Credit(
      title: "Rapid, Stable Fluid Dynamics for Computer Graphics",
      role: "Ripples and waves that bounce off the walls",
      attribution: "Kass & Miller, 1990",
      license: nil,
      url: URL(string: "https://doi.org/10.1145/97879.97884"),
      note: """
        Michael Kass and Gavin Miller. 1990. Rapid, stable fluid \
        dynamics for computer graphics. In Proceedings of the 17th \
        annual conference on Computer graphics and interactive \
        techniques (SIGGRAPH '90), pp. 49–57.
        """
    ),
    Credit(
      title: "Shallow-Water Sloshing in a Moving Vessel",
      role: "Inertia of the liquid as the dish tilts and spins",
      attribution: "Alemi Ardakani & Bridges, 2011",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/S0022112010004477"),
      note: """
        H. Alemi Ardakani and T. J. Bridges. Shallow-water sloshing in \
        vessels undergoing prescribed rigid-body motion in three \
        dimensions. Journal of Fluid Mechanics, vol. 667, \
        pp. 474–519, 2011.
        """
    ),
    Credit(
      title: "A Staggered Scheme for Shallow Water Flows",
      role: "Momentum carried along by the moving liquid",
      attribution: "Stelling & Duinmeijer, 2003",
      license: nil,
      url: URL(string: "https://doi.org/10.1002/fld.537"),
      note: """
        G. S. Stelling and S. P. A. Duinmeijer. A staggered \
        conservative scheme for every Froude number in rapidly varied \
        shallow water flows. International Journal for Numerical \
        Methods in Fluids, vol. 43, no. 12, pp. 1329–1354, 2003.
        """
    ),
    Credit(
      title: "Real-Time Simulation of Large Bodies of Water",
      role: "Depth and speed limits that keep the waves stable",
      attribution: "Chentanez & Müller, 2010",
      license: nil,
      url: URL(string: "https://doi.org/10.2312/SCA/SCA10/197-206"),
      note: """
        Nuttapong Chentanez and Matthias Müller. Real-time Simulation \
        of Large Bodies of Water with Small Scale Details. In \
        Eurographics/ACM SIGGRAPH Symposium on Computer Animation, \
        pp. 197–206, 2010.
        """
    ),
    Credit(
      title: "Lubrication in a Corner",
      role: "Liquid gathering against the low wall",
      attribution: "Stocker & Hosoi, 2005",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/S0022112005006725"),
      note: """
        Roman Stocker and A. E. Hosoi. Lubrication in a corner. \
        Journal of Fluid Mechanics, vol. 544, pp. 353–377, 2005.
        """
    ),
    Credit(
      title: "Interfacial Gravity Waves in a Two-Fluid System",
      role: "Damped sloshing after a tilt",
      attribution: "La Rocca, Sciortino & Boniforti, 2002",
      license: nil,
      url: URL(string: "https://doi.org/10.1016/S0169-5983(01)00039-9"),
      note: """
        M. La Rocca, G. Sciortino, and M. A. Boniforti. Interfacial \
        gravity waves in a two-fluid system. Fluid Dynamics Research, \
        vol. 30, pp. 31–66, 2002.
        """
    ),
    Credit(
      title: "Mixwell: Sharp 2D Fluid Brushes",
      role: "Stirring the liquid with a finger",
      attribution: "James & James, 2026",
      license: "CC BY 4.0",
      url: URL(string: "https://dougjam.github.io/mixwell-2026/"),
      note: """
        Doug L. James and Ethan James. 2026. Mixwell: Sharp 2D Fluid \
        Brushes for Progressive Physics-Based Mixing. ACM Trans. \
        Graph. 45, 4, Article 79 (July 2026), 18 pages.
        """
    ),
    Credit(
      title: "Pattern Formation in Rayleigh–Bénard Convection",
      role: "Convection cells that form as the dish warms",
      attribution: "Xi, Gunton & Viñals, 1993",
      license: nil,
      url: URL(string: "https://doi.org/10.48550/arXiv.patt-sol/9305001"),
      note: """
        Hao-wen Xi, J. D. Gunton, and Jorge Viñals. Pattern formation \
        during Rayleigh–Bénard convection in non-Boussinesq fluids. \
        arXiv:patt-sol/9305001, 1993.
        """
    ),
    Credit(
      title: "Bénard–Marangoni Convection",
      role: "Warm liquid rising in the middle of each cell",
      attribution: "Bragard & Velarde, 1998",
      license: nil,
      url: URL(string: "https://doi.org/10.1017/S0022112098001669"),
      note: """
        J. Bragard and M. G. Velarde. Bénard–Marangoni convection: \
        planforms and related theoretical predictions. Journal of \
        Fluid Mechanics, vol. 368, pp. 165–194, 1998.
        """
    ),
    Credit(
      title: "Foam Mechanics at the Bubble Scale",
      role: "Bubbles that crowd together without merging",
      attribution: "Durian, 1995",
      license: nil,
      url: URL(string: "https://doi.org/10.1103/PhysRevLett.75.4780"),
      note: """
        D. J. Durian. Foam Mechanics at the Bubble Scale. Physical \
        Review Letters, vol. 75, no. 26, pp. 4780–4783, 1995.
        """
    ),
    Credit(
      title: "The Cheerios Effect",
      role: "Bubbles that drift together into rafts",
      attribution: "Vella & Mahadevan, 2005",
      license: nil,
      url: URL(string: "https://doi.org/10.1119/1.1898523"),
      note: """
        Dominic Vella and L. Mahadevan. The “Cheerios effect”. \
        American Journal of Physics, vol. 73, no. 9, pp. 817–825, 2005.
        """
    ),
    Credit(
      title: "Simulation of Three-Phase Flows",
      role: "Bubbles caught where two liquids meet",
      attribution: "Boyer et al., 2010",
      license: nil,
      url: URL(string: "https://doi.org/10.1007/s11242-009-9408-z"),
      note: """
        F. Boyer, C. Lapuerta, S. Minjeaud, B. Piar, and M. Quintard. \
        Cahn–Hilliard/Navier–Stokes Model for the Simulation of \
        Three-Phase Flows. Transport in Porous Media, vol. 82, no. 3, \
        pp. 463–483, 2010.
        """
    ),
    Credit(
      title: "Modeling of Three-Phase Interactions",
      role: "Droplets that swallow smaller droplets",
      attribution: "Park & Anderson, 2016",
      license: nil,
      url: URL(string: "https://doi.org/10.1063/1.4949477"),
      note: """
        Jang Min Park and Patrick D. Anderson. Diffuse-interface \
        modeling of three-phase interactions. Applied Physics \
        Letters, vol. 108, 191604, 2016.
        """
    ),
    Credit(
      title: "An Inexpensive BRDF Model",
      role: "Light lost at the edges of the glass dish",
      attribution: "Schlick, 1994",
      license: nil,
      url: URL(string: "https://doi.org/10.1111/1467-8659.1330233"),
      note: """
        Christophe Schlick. An Inexpensive BRDF Model for \
        Physically-based Rendering. Computer Graphics Forum, vol. 13, \
        no. 3, pp. 233–246, 1994.
        """
    ),
  ]
}
