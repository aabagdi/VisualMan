//
//  AppDelegate.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/26/26.
//

import Dependencies
import Intents
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
  @Dependency(VisualizerRecorder.self) private var recorder

  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    _ = recorder
    return true
  }

  func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
    intent is INPlayMediaIntent ? PlayMediaIntentHandler() : nil
  }
}
