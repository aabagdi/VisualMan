//
//  AudioRoutePickerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/20/26.
//

import SwiftUI
import AVKit
import Dependencies
import Sharing

struct AudioRoutePickerView: View {
  var tintColor: UIColor = .label
  var activeTintColor: UIColor = .tintColor

  @Dependency(ExternalDisplayManager.self) private var externalDisplay
  @Dependency(\.continuousClock) private var clock

  @Environment(\.scenePhase) private var scenePhase

  @Shared(.hidesScreenMirroringHint) private var hidesScreenMirroringHint

  @State private var isRoutedToAirPlay = false
  @State private var airPlaySwitchCount = 0
  @State private var showScreenMirroringHint = false
  @State private var outputsAtMenuOpen: [String] = []
  @State private var isConnecting = false
  @State private var connectAttempt = 0

  var body: some View {
    RoutePickerRepresentable(
      tintColor: tintColor,
      activeTintColor: activeTintColor,
      onBeginPresentingRoutes: {
        outputsAtMenuOpen = currentOutputIDs()
        isConnecting = false
      },
      onEndPresentingRoutes: {
        guard currentOutputIDs() == outputsAtMenuOpen else { return }
        isConnecting = true
        connectAttempt += 1
      }
    )
      .opacity(isConnecting ? 0.3 : 1)
      .overlay {
        if isConnecting {
          ProgressView()
            .allowsHitTesting(false)
        }
      }
      .accessibilityValue(isConnecting ? "Connecting" : "")
      .task(id: connectAttempt) {
        guard isConnecting else { return }
        do {
          try await clock.sleep(for: .seconds(15))
        } catch {
          return
        }
        isConnecting = false
      }
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { isConnecting = false }
      }
      .onChange(of: externalDisplay.isConnected) { _, connected in
        if connected { isConnecting = false }
      }
      .task {
        updateRoute(isInitial: true)
        for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) {
          updateRoute(isInitial: false)
        }
      }
      .task(id: airPlaySwitchCount) {
        guard airPlaySwitchCount > 0, !hidesScreenMirroringHint else { return }
        do {
          try await clock.sleep(for: .seconds(1.5))
        } catch {
          return
        }
        guard isRoutedToAirPlay, !externalDisplay.isConnected else { return }
        showScreenMirroringHint = true
      }
      .alert("Show the Visualizer on Your TV", isPresented: $showScreenMirroringHint) {
        Button("OK") { }
        Button("Don't Show Again") { $hidesScreenMirroringHint.withLock { $0 = true } }
      } message: {
        Text("""
          If this AirPlay device is a TV, turn on screen mirroring. \
          VisualMan will then stream the visualizer to the external display.
          """)
      }
  }

  private func currentOutputIDs() -> [String] {
    AVAudioSession.sharedInstance().currentRoute.outputs.map(\.uid)
  }

  private func updateRoute(isInitial: Bool) {
    if isConnecting && currentOutputIDs() != outputsAtMenuOpen {
      isConnecting = false
    }
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    let airPlay = outputs.contains { $0.portType == .airPlay }
    if airPlay && !isRoutedToAirPlay && !isInitial {
      airPlaySwitchCount += 1
    }
    isRoutedToAirPlay = airPlay
  }
}

private struct RoutePickerRepresentable: UIViewRepresentable {
  let tintColor: UIColor
  let activeTintColor: UIColor
  let onBeginPresentingRoutes: () -> Void
  let onEndPresentingRoutes: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  func makeUIView(context: Context) -> AVRoutePickerView {
    let picker = AVRoutePickerView()
    picker.delegate = context.coordinator
    picker.prioritizesVideoDevices = false
    picker.backgroundColor = .clear
    return picker
  }

  func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
    uiView.tintColor = tintColor
    uiView.activeTintColor = activeTintColor
    context.coordinator.onBeginPresentingRoutes = onBeginPresentingRoutes
    context.coordinator.onEndPresentingRoutes = onEndPresentingRoutes
  }

  final class Coordinator: NSObject, AVRoutePickerViewDelegate {
    var onBeginPresentingRoutes: () -> Void = { }
    var onEndPresentingRoutes: () -> Void = { }

    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      onBeginPresentingRoutes()
    }

    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      onEndPresentingRoutes()
    }
  }
}
