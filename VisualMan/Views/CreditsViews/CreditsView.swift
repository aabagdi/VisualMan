//
//  CreditsView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 3/14/26.
//

import SwiftUI

struct CreditsView: View {
  var body: some View {
    List {
      Section {
        CreditRow(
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
        )

        PaintSurfaceCredits()
        PaintFlowCredits()
        PaintLayerCredits()
      } header: {
        Text("Abstract Expressionism")
      } footer: {
        Text("""
          The paint surface papers listed here informed simplified, \
          real-time approximations written for this app. No source \
          code or data from their authors is included.
          """)
      }

      Section {
        CreditRow(
          title: "Covector Fluids",
          role: "Fluid solver method",
          attribution: "Nabizadeh, Wang, Ramamoorthi & Chern, 2022",
          license: nil,
          url: URL(string: "https://doi.org/10.1145/3528223.3530120"),
          note: """
            Mohammad Sina Nabizadeh, Stephanie Wang, Ravi Ramamoorthi, and \
            Albert Chern. 2022. Covector fluids. ACM Transactions on \
            Graphics (TOG), 41, 4, 113:1–113:15.
            """
        )

        GasPlumeCredits()

        CreditRow(
          title: "Stochastic Film Grain",
          role: "Film grain model",
          attribution: "Newson, Delon & Galerne, 2017",
          license: nil,
          url: URL(string: "https://hal.science/hal-01520260"),
          note: """
            A Newson, Julie Delon, B Galerne. A Stochastic Film Grain \
            Model for Resolution-Independent Rendering. Computer \
            Graphics Forum, 2017. ⟨hal-01520260⟩
            """
        )

        FilmProjectionCredits()

        CreditRow(
          title: "spectral_film_lut",
          role: "Technicolor No. IV dye spectra, digitized by Jan Lohse",
          attribution: "© 2026 Jan Lohse",
          license: "MIT",
          url: URL(string: "https://github.com/JanLohse/spectral_film_lut"),
          note: nil
        )

        CreditRow(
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
        )
      } header: {
        Text("Technicolor Gas")
      } footer: {
        Text("""
          The gas and plume papers listed here informed simplified, \
          real-time approximations written for this app. No source \
          code or data from their authors is included.
          """)
      }

      Section {
        LiquidLightCredits()
      } header: {
        Text("'60s Liquid Light")
      } footer: {
        Text("""
          Inspired by the liquid light shows of the 1960s, including \
          the Joshua Light Show. Not affiliated with or endorsed by \
          the Joshua Light Show.

          The papers listed here informed simplified, real-time \
          approximations written for this app. No source code or \
          data from their authors is included.
          """)
      }

      Section {
        GameOfLifeCredits()
        LCDRippleCredits()
      } header: {
        Text("LCD Game of Life")
      } footer: {
        Text("""
          The pressure ripples were modeled on the screen of an \
          original DMG-01 Game Boy. The display papers listed here \
          informed a simplified, \
          real-time approximation of a pressed LCD written for this \
          app. No source code or data from their authors is included.
          """)
      }

      Section("Libraries") {
        CreditRow(
          title: "Dependencies",
          role: "Dependency management library",
          attribution: "Special thanks to Point-Free",
          license: nil,
          url: URL(string: "https://github.com/pointfreeco/swift-dependencies"),
          note: nil
        )

        CreditRow(
          title: "Sharing",
          role: "Persistent settings library",
          attribution: "Special thanks to Point-Free",
          license: nil,
          url: URL(string: "https://github.com/pointfreeco/swift-sharing"),
          note: nil
        )
      }

      Section {
        LicenseLink(title: "VisualMan", license: "MIT License", text: LicenseText.visualMan)
        LicenseLink(title: "spectral_film_lut", license: "MIT License", text: LicenseText.spectralFilmLUT)
        LicenseLink(title: "Dependencies", license: "MIT License", text: LicenseText.dependencies)
        LicenseLink(title: "Sharing", license: "MIT License", text: LicenseText.sharing)
        LicenseLink(
          title: "Supporting Libraries",
          license: "MIT, Apache 2.0",
          text: LicenseText.supportingLibraries
        )
        LicenseLink(title: "Mixbox", license: "CC BY-NC 4.0", text: LicenseText.mixbox)
        LicenseLink(
          title: "Timeline of Historical Film Colors",
          license: "CC BY-NC-ND 4.0",
          text: LicenseText.filmColors
        )
      } header: {
        Text("Licenses")
      } footer: {
        Text("""
          VisualMan, except where otherwise noted, is licensed under the \
          MIT License. The Mixbox component is separately licensed under \
          CC BY-NC 4.0. The Technicolor dye spectra come from \
          spectral_film_lut (MIT) and the Timeline of Historical Film \
          Colors (CC BY-NC-ND 4.0), used with the written permission \
          of Prof. Dr. Barbara Flückiger for this non-commercial \
          project. The Dependencies and Sharing libraries by Point-Free, \
          and the Point-Free libraries they build on, are used under the \
          MIT License; Swift Collections is used under the Apache License \
          2.0 with the Runtime Library Exception.
          """)
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Credits")
  }
}

struct CreditRow: View {
  let title: String
  let role: LocalizedStringResource
  let attribution: LocalizedStringResource
  let license: String?
  let url: URL?
  let note: LocalizedStringResource?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(title)
          .font(.headline)

        Spacer()

        if let url {
          Link(destination: url) {
            Image(systemName: "arrow.up.right.square")
              .imageScale(.medium)
          }
          .buttonStyle(.borderless)
          .accessibilityLabel("Open \(title) website")
        }
      }

      Text(role)
        .font(.subheadline)

      HStack(spacing: 6) {
        Text(attribution)
        if let license {
          Text(license)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: .capsule)
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)

      if let note {
        Text(note)
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.top, 2)
      }
    }
    .padding(.vertical, 4)
  }
}

#Preview {
  NavigationStack {
    CreditsView()
  }
}
