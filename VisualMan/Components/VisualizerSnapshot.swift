//
//  VisualizerSnapshot.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/23/26.
//

import Observation
import UIKit

@MainActor
@Observable
final class VisualizerSnapshotter {
  @ObservationIgnored weak var captureView: UIView?
  @ObservationIgnored var captureOverride: (@MainActor () async -> Bool)?

  func capture() async -> Bool {
    if let override = captureOverride {
      return await override()
    }

    let image: UIImage?
    if let view = captureView, view.bounds.width > 0, view.bounds.height > 0 {
      let format = UIGraphicsImageRendererFormat()
      format.scale = view.window?.windowScene?.screen.scale ?? view.traitCollection.displayScale
      format.opaque = false

      let renderer = UIGraphicsImageRenderer(bounds: view.bounds, format: format)
      image = renderer.image { _ in
        view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
      }
    } else {
      image = nil
    }

    guard let image else { return false }
    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
    return true
  }
}
