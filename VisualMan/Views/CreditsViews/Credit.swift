//
//  Credit.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

import Foundation

struct Credit: Identifiable {
  let title: String
  let role: LocalizedStringResource
  let attribution: LocalizedStringResource
  let license: String?
  let url: URL?
  let note: LocalizedStringResource?

  var id: String { title }
}

extension Credit {
  static let abstractExpressionism = sortedByTitle(pigments + paintSurface + paintFlow + paintLayers)
  static let technicolorGas = sortedByTitle(gasSimulation + gasPlumes + filmEmulation + filmProjection)
  static let liquidLight = sortedByTitle(liquidLightPapers)
  static let gameOfLife = sortedByTitle(gameOfLifeRules + lcdRipple)
  static let libraries = sortedByTitle(swiftPackages)

  private static func sortedByTitle(_ credits: [Credit]) -> [Credit] {
    credits.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }
}

extension Credit {
  static let pigments: [Credit] = [
    Credit(
      title: "Mixbox",
      role: "Pigment mixing",
      attribution: "© 2022 Secret Weapons",
      license: "CC BY-NC 4.0",
      url: URL(string: "https://github.com/scrtwpns/mixbox"),
      note: """
        By Šárka Sochorová and Ondřej Jamriška. The Mixbox shader and \
        its lookup table are integrated into the rendering pipeline. \
        Provided as-is, \
        without warranty of any kind.
        """
    ),
  ]

  static let gasSimulation: [Credit] = [
    Credit(
      title: "Covector Fluids",
      role: "Fluid solver method",
      attribution: "Nabizadeh, Wang, Ramamoorthi & Chern, 2022",
      license: "CC BY 4.0",
      url: URL(string: "https://cseweb.ucsd.edu/~viscomp/projects/SIG22CovectorFluids/"),
      note: """
        Mohammad Sina Nabizadeh, Stephanie Wang, Ravi Ramamoorthi, and \
        Albert Chern. 2022. Covector fluids. ACM Transactions on \
        Graphics (TOG), 41, 4, 113:1–113:15.
        """
    ),
  ]

  static let filmEmulation: [Credit] = [
    Credit(
      title: "Stochastic Film Grain",
      role: "Film grain model",
      attribution: "Newson, Delon & Galerne, 2017",
      license: nil,
      url: URL(string: "https://sites.google.com/site/alasdairnewson/research/film_grain_rendering"),
      note: """
        A Newson, Julie Delon, B Galerne. A Stochastic Film Grain \
        Model for Resolution-Independent Rendering. Computer \
        Graphics Forum, 2017. ⟨hal-01520260⟩
        """
    ),
    Credit(
      title: "spectral_film_lut",
      role: "Technicolor No. IV dye spectra, digitized by Jan Lohse",
      attribution: "© 2026 Jan Lohse",
      license: "MIT",
      url: URL(string: "https://github.com/JanLohse/spectral_film_lut"),
      note: nil
    ),
    Credit(
      title: "Timeline of Historical Film Colors",
      role: "Technicolor No. IV dye measurements",
      attribution: "Barbara Flückiger",
      license: "CC BY-NC-ND 4.0",
      url: URL(string: "https://filmcolors.org/"),
      note: """
        Flueckiger, Barbara (2012 ff.): Timeline of Historical Film \
        Colors. (https://filmcolors.org/).

        Used with the written permission of Prof. Dr. Barbara \
        Flückiger for this non-commercial project. Resampled and \
        normalized for the rendering pipeline.
        """
    ),
  ]

  static let swiftPackages: [Credit] = [
    Credit(
      title: "Dependencies",
      role: "Dependency management library",
      attribution: "Special thanks to Point-Free",
      license: nil,
      url: URL(string: "https://github.com/pointfreeco/swift-dependencies"),
      note: nil
    ),
    Credit(
      title: "Sharing",
      role: "Persistent settings library",
      attribution: "Special thanks to Point-Free",
      license: nil,
      url: URL(string: "https://github.com/pointfreeco/swift-sharing"),
      note: nil
    ),
  ]
}
