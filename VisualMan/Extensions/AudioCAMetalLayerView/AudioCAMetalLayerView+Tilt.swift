//
//  AudioCAMetalLayerView+Tilt.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

#if !targetEnvironment(simulator)
import UIKit

extension AudioCAMetalLayerView.Coordinator {
  func updateDeviceInputs(from previous: CFTimeInterval, to now: CFTimeInterval, view: CAMetalHostView,
                          renderWidth: Int) {
    updateTilt(seconds: previous > 0 ? Float(min(now - previous, 0.1)) : 0, view: view)
    updateDisplayDensity(view: view, renderWidth: renderWidth)
  }

  func updateTilt(seconds: Float, view: CAMetalHostView) {
    guard let scene = view.window?.windowScene, !UIAccessibility.isReduceMotionEnabled,
          scene.session.role != .windowExternalDisplayNonInteractive else {
      stopTilt()
      return
    }
    let orientation = scene.effectiveGeometry.interfaceOrientation
    guard tracksTilt, renderer.usesTilt else {
      renderer.setTurn(DeviceTurn())
      if tiltTracker.isRunning || !tiltTracker.isSettled {
        renderer.setTilt(tiltTracker.settle(seconds: seconds, orientation: orientation))
      }
      return
    }
    tiltTracker.memorySeconds = renderer.tiltMemorySeconds
    tiltTracker.start()
    renderer.setTilt(tiltTracker.update(seconds: seconds, orientation: orientation))
    renderer.setTurn(tiltTracker.turn(orientation: orientation))
  }

  func updateDisplayDensity(view: CAMetalHostView, renderWidth: Int) {
    guard let scene = view.window?.windowScene, view.bounds.width > 0,
          scene.session.role != .windowExternalDisplayNonInteractive else {
      renderer.setDisplayDensity(pixelsPerCentimetre: 0)
      return
    }
    let pointsPerCentimetre = DisplayDensity.pointsPerCentimetre(idiom: view.traitCollection.userInterfaceIdiom,
                                                                 nativeScale: Float(scene.screen.nativeScale),
                                                                 nativeSize: scene.screen.nativeBounds.size)
    renderer.setDisplayDensity(pixelsPerCentimetre: pointsPerCentimetre * Float(renderWidth)
                               / Float(view.bounds.width))
  }

  func stopTilt() {
    guard tiltTracker.isRunning || !tiltTracker.isSettled else { return }
    tiltTracker.stop()
    renderer.setTilt(.zero)
    renderer.setTurn(DeviceTurn())
  }
}

#endif
