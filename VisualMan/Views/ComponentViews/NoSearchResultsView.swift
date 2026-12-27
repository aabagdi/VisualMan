//
//  NoSearchResultsView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/27/26.
//

import SwiftUI

struct NoSearchResultsView: View {
  let searchText: String

  var body: some View {
    ContentUnavailableView("Nothing found!", systemImage: "magnifyingglass",
                           description: Text("No matches for “\(searchText)”. Try another search!"))
  }
}

#Preview {
  NoSearchResultsView(searchText: "Abbey Road")
}
