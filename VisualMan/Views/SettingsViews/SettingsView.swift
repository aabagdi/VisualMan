//
//  SettingsView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import SwiftUI
import Dependencies
import Intents
import Sharing

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Dependency(HapticsManager.self) private var hapticsManager
  @Dependency(AccessibilityManager.self) private var accessibilityManager
  @Dependency(VisualizerQualityManager.self) private var qualityManager

  var body: some View {
    @Bindable var hapticsManager = hapticsManager
    @Bindable var accessibilityManager = accessibilityManager
    @Bindable var qualityManager = qualityManager

    Form {
      Section {
        Toggle(
          "Bass Haptics",
          systemImage: "iphone.radiowaves.left.and.right",
          isOn: $hapticsManager.isActive
        )
        .disabled(!hapticsManager.isSupported)

        if hapticsManager.isActive {
          VStack(alignment: .leading) {
            Label("Haptic Strength", systemImage: "dial.medium")
              .accessibilityHidden(true)
            DetentSlider(
              value: $hapticsManager.strength,
              range: HapticsManager.Constants.strengthRange,
              detent: HapticsManager.Constants.defaultStrength,
              snapDistance: HapticsManager.Constants.strengthSnapDistance,
              accessibilityLabel: "Haptic Strength"
            )
          }
        }
      } header: {
        Text("Haptics")
      } footer: {
        if hapticsManager.isSupported {
          Text("Vibrates along with the bass of the song that is playing, so you can feel the beat.")
        } else {
          Text("This device doesn't support haptics.")
        }
      }

      Section {
        Picker("Intensity", systemImage: "waveform", selection: $accessibilityManager.intensity) {
          ForEach(VisualizerIntensity.allCases, id: \.self) { intensity in
            Text(intensity.displayName)
          }
        }

        Toggle("Reduce Flashing", systemImage: "bolt.slash", isOn: $accessibilityManager.reducesFlashing)
      } header: {
        Text("Visualizers")
      } footer: {
        Text("""
          Intensity sets how strongly the visualizers react to the music. Reduce Flashing slows down \
          sudden brightness changes. Both follow Reduce Motion and Dim Flashing Lights in iOS \
          Settings until you change them here. Choosing the same setting as iOS makes it follow iOS again.
          """)
      }

      Section {
        Toggle(
          "Interactive Visualizers",
          systemImage: "hand.draw",
          isOn: $accessibilityManager.allowsVisualizerInteraction
        )
      } header: {
        Text("Interaction")
      } footer: {
        Text("""
          Lets you press and tilt LCD Game of Life, stir and tilt '60s Liquid Light, and drag and pinch \
          3D Bars to move the camera. Touch and tilt in LCD Game of Life and '60s Liquid Light work while the \
          playback controls are hidden.
          """)
      }

      Section {
        Picker("Quality", systemImage: "gauge.with.dots.needle.50percent", selection: $qualityManager.selection) {
          Text("Automatic").tag(VisualizerQuality?.none)
          ForEach(VisualizerQuality.allCases, id: \.self) { quality in
            Text(quality.displayName).tag(VisualizerQuality?.some(quality))
          }
        }
      } header: {
        Text("Performance")
      } footer: {
        Text("""
          Lower quality draws Technicolor Gas, '60s Liquid Light, LCD Game of Life and Abstract \
          Expressionism with less detail, which helps older devices keep up and saves battery. \
          Automatic uses \(Text(qualityManager.recommended.displayName)) on this device.
          """)
      }

      RecordingFormatSection()

      Section {
        Toggle(
          "Keep Controls Visible",
          systemImage: "rectangle.bottomthird.inset.filled",
          isOn: $accessibilityManager.keepsControlsVisible
        )
      } header: {
        Text("Player")
      } footer: {
        Text("""
          Tapping the visualizer won't hide the playback controls. They always stay visible while \
          VoiceOver or Switch Control is on.
          """)
      }

      SiriAccessSection()

      Section {
        NavigationLink {
          VisualizerStatsView()
        } label: {
          Label("Visualizer Stats", systemImage: "chart.bar")
        }
      } header: {
        Text("Stats")
      }
    }
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Done", systemImage: "checkmark") {
          dismiss()
        }
      }
    }
  }
}

private struct RecordingFormatSection: View {
  @Shared(.visualizerRecordingFormat) private var format

  var body: some View {
    Section {
      Picker("Format", systemImage: "record.circle", selection: Binding($format)) {
        ForEach(VisualizerRecordingFormat.allCases, id: \.self) { format in
          Text(format.displayName)
        }
      }
    } header: {
      Text("Recording")
    } footer: {
      Text("""
        HDR keeps the bright highlights of Technicolor Gas, '60s Liquid Light and Abstract Expressionism \
        and looks best on HDR screens. SDR looks the same on every screen.
        """)
    }
  }
}

private struct SiriAccessSection: View {
  @State private var status = INPreferences.siriAuthorizationStatus()
  @Environment(\.openURL) private var openURL

  private nonisolated static func requestSiriAuthorization() async -> INSiriAuthorizationStatus {
    await withCheckedContinuation { continuation in
      INPreferences.requestSiriAuthorization { continuation.resume(returning: $0) }
    }
  }

  var body: some View {
    Section {
      switch status {
      case .authorized:
        Label("Siri Can Play Music", systemImage: "checkmark.circle")
      case .denied, .restricted:
        Button("Open Settings", systemImage: "gear") {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
          }
        }
      default:
        Button("Allow Siri to Play Music", systemImage: "music.mic") {
          Task { status = await Self.requestSiriAuthorization() }
        }
      }
    } header: {
      Text("Siri")
    } footer: {
      switch status {
      case .denied, .restricted:
        Text("Siri isn't allowed to use VisualMan. You can turn it on in Settings.")
      default:
        Text("""
          Lets you ask Siri to play songs from your library, like “Play Come As You Are on VisualMan.” \
          Needed when Apple Intelligence is off or not available.
          """)
      }
    }
  }
}

#Preview {
  NavigationStack {
    SettingsView()
  }
}
