//
//  SearchPromptView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import SwiftUI

struct SearchPromptView: View {
  var body: some View {
    ContentUnavailableView("Start searching!", systemImage: "magnifyingglass",
                           description: Text("Results will pop up here as you type."))
  }
}

#Preview {
  SearchPromptView()
}
