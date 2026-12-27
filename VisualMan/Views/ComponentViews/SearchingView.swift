//
//  SearchingView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import SwiftUI

struct SearchingView: View {
  var body: some View {
    ProgressView {
      Text("Searching your library!")
        .font(.headline)
    }
  }
}

#Preview {
  SearchingView()
}
