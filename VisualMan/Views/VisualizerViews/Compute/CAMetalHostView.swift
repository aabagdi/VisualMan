//
//  CAMetalHostView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/9/26.
//

#if !targetEnvironment(simulator)
import UIKit
import QuartzCore

final class CAMetalHostView: UIView {
  private static let externalDisplayMaxPixels: CGFloat = 1920 * 1080

  override static var layerClass: AnyClass { CAMetalLayer.self }
  var metalLayer: CAMetalLayer {
    guard let layer = layer as? CAMetalLayer else {
      fatalError("CAMetalHostView.layerClass must be CAMetalLayer")
    }
    return layer
  }

  var onWindowAttach: (() -> Void)?
  var onWindowDetach: (() -> Void)?
  var onTouchesChanged: (([VisualizerTouch]) -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    updateDrawableSize()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if let window {
      metalLayer.contentsScale = window.screen.nativeScale
      updateDrawableSize()
      onWindowAttach?()
    } else {
      onWindowDetach?()
    }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesBegan(touches, with: event)
    reportTouches(event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    reportTouches(event)
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    reportTouches(event)
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    reportTouches(event)
  }

  private func reportTouches(_ event: UIEvent?) {
    guard let onTouchesChanged, bounds.width > 0, bounds.height > 0 else { return }
    let active = (event?.touches(for: self) ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
    onTouchesChanged(active.map { touch in
      let location = touch.location(in: self)
      let pressure: CGFloat
      if touch.maximumPossibleForce > 0, touch.force > 0 {
        pressure = min(touch.force / touch.maximumPossibleForce, 1)
      } else {
        pressure = min(max((touch.majorRadius - 12) / 40, 0), 0.6)
      }
      return VisualizerTouch(id: ObjectIdentifier(touch),
                             position: CGPoint(x: location.x / bounds.width, y: location.y / bounds.height),
                             radius: touch.majorRadius / bounds.width,
                             pressure: pressure)
    })
  }

  private func updateDrawableSize() {
    let scale = metalLayer.contentsScale
    var size = CGSize(width: bounds.width * scale,
                      height: bounds.height * scale)
    if window?.windowScene?.session.role == .windowExternalDisplayNonInteractive {
      let fit = min(1, Self.externalDisplayMaxPixels / max(size.width * size.height, 1)).squareRoot()
      size = CGSize(width: (size.width * fit).rounded(), height: (size.height * fit).rounded())
    }
    guard size.width > 0, size.height > 0 else { return }
    if metalLayer.drawableSize != size {
      metalLayer.drawableSize = size
    }
  }
}

#endif
