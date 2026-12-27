//
//  View+GroupedScreenBackground.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import SwiftUI

extension View {
  func groupedScreenBackground() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        Color(.systemGroupedBackground)
          .ignoresSafeArea()
      }
  }
}
