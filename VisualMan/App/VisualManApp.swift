//
//  VisualManApp.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/7/25.
//

import SwiftUI
import UIKit
import Dependencies

@main
struct VisualManApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @State private var showLowPowerAlert = false

  @Dependency(MusicLibraryAccessManager.self) private var musicLibraryManager
  @Dependency(VisualizerRendererCache.self) private var rendererCache
  @Dependency(HapticsManager.self) private var hapticsManager

  var body: some Scene {
    WindowGroup {
      if !isTesting {
        rootView
      }
    }
  }

  private var rootView: some View {
    HomeScreenView()
      .task {
        await musicLibraryManager.requestMusicLibraryAccess()
      }
      .task { await powerStateChanged() }
      .task { hapticsManager.prewarm() }
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
        rendererCache.purge()
      }
      .alert("Low Power Mode Enabled", isPresented: $showLowPowerAlert) {
        Button("OK") { }
      } message: {
        Text("VisualMan performs best with Low Power Mode turned off.")
      }
      .environment(rendererCache)
  }

  private func powerStateChanged() async {
    showLowPowerAlert = ProcessInfo.processInfo.isLowPowerModeEnabled
    for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
      showLowPowerAlert = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
  }
}
