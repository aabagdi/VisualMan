//
//  PlayerToast.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import SwiftUI

struct PlayerToast: View {
  let text: Text
  let isVisible: Bool
  var alignment: Alignment = .top

  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    text
      .font(.subheadline)
      .fontWeight(.semibold)
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(background, in: Capsule())
      .opacity(isVisible ? 1 : 0)
      .animation(.easeInOut(duration: 0.35), value: isVisible)
      .frame(maxHeight: .infinity, alignment: alignment)
      .padding(.vertical, 12)
      .allowsHitTesting(false)
      .accessibilityHidden(!isVisible)
  }

  private var background: AnyShapeStyle {
    if colorSchemeContrast == .increased || reduceTransparency {
      AnyShapeStyle(.black.opacity(0.85))
    } else {
      AnyShapeStyle(.ultraThinMaterial)
    }
  }
}

struct RecordingToastView: View {
  let toast: RecordingToast?
  var alignment: Alignment = .top

  @State private var lastToast = RecordingToast.saved

  var body: some View {
    PlayerToast(text: Text((toast ?? lastToast).message), isVisible: toast != nil, alignment: alignment)
      .onChange(of: toast) { _, toast in
        if let toast { lastToast = toast }
      }
  }
}
