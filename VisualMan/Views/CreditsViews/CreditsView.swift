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
        CreditRows(credits: Credit.abstractExpressionism)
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
        CreditRows(credits: Credit.technicolorGas)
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
        CreditRows(credits: Credit.liquidLight)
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
        CreditRows(credits: Credit.gameOfLife)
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
        CreditRows(credits: Credit.libraries)
      }

      Section {
        LicenseLink(title: "Dependencies", license: "MIT License", text: LicenseText.dependencies)
        LicenseLink(title: "Mixbox", license: "CC BY-NC 4.0", text: LicenseText.mixbox)
        LicenseLink(title: "Sharing", license: "MIT License", text: LicenseText.sharing)
        LicenseLink(title: "spectral_film_lut", license: "MIT License", text: LicenseText.spectralFilmLUT)
        LicenseLink(
          title: "Supporting Libraries",
          license: "MIT, Apache 2.0",
          text: LicenseText.supportingLibraries
        )
        LicenseLink(
          title: "Timeline of Historical Film Colors",
          license: "CC BY-NC-ND 4.0",
          text: LicenseText.filmColors
        )
        LicenseLink(title: "VisualMan", license: "MIT License", text: LicenseText.visualMan)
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

struct CreditRows: View {
  let credits: [Credit]

  var body: some View {
    ForEach(credits) { credit in
      CreditRow(credit: credit)
    }
  }
}

struct CreditRow: View {
  let credit: Credit

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(credit.title)
          .font(.headline)

        Spacer()

        if let url = credit.url {
          Link(destination: url) {
            Image(systemName: "arrow.up.right.square")
              .imageScale(.medium)
          }
          .buttonStyle(.borderless)
          .accessibilityLabel("Open \(credit.title) website")
        }
      }

      Text(credit.role)
        .font(.subheadline)

      HStack(spacing: 6) {
        Text(credit.attribution)
        if let license = credit.license {
          Text(license)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: .capsule)
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)

      if let note = credit.note {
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
