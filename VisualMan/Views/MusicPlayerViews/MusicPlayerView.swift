//
//  MusicPlayerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 7/14/25.
//

import SwiftUI
import Dependencies

struct MusicPlayerView: View {
  @State private var model: MusicPlayerViewModel

  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  @Dependency(ExternalDisplayManager.self) private var externalDisplay

  init(_ audioSources: [any AudioSource], startingIndex: Int) {
    _model = State(initialValue: MusicPlayerViewModel(audioSources: audioSources, startingIndex: startingIndex))
  }

  init(fileAudioSource: FileAudioSource) {
    self.init([fileAudioSource], startingIndex: 0)
  }

  var body: some View {
    ZStack {
      Group {
        if externalDisplay.isConnected {
          ExternalDisplayPlaceholderView(albumArt: model.currentAudioSource?.albumArt)
        } else {
          AudioReactiveVisualizerLayer(
            currentVisualizer: model.visualizerSelection.current,
            albumArt: model.currentAudioSource?.albumArt,
            prefersHiddenControls: model.prefersHiddenControls
          )
        }
      }
      .ignoresSafeArea()
      .onTapGesture {
        withAnimation(.easeInOut) { model.visualizerTapped() }
      }

      PlayerControlsLayer(model: model)

      PlayerToast(text: Text("Screenshot Saved"), isVisible: model.showsScreenshotToast,
                  background: toastBackground)

      PlayerToast(text: Text(model.recordingToast?.message ?? "Recording Saved"),
                  isVisible: model.recordingToast != nil,
                  background: toastBackground)
    }
    .accessibilityAction(.magicTap) {
      model.magicTapped()
    }
    .modifier(ExternalDisplayAccessory())
    .modifier(SettingsToolbarButton())
    .modifier(VisualizerUsageTracking(visualizer: model.visualizerSelection.current))
    .environment(model.snapshotter)
    .onAppear { model.onAppear() }
    .task { await model.task() }
    .onChange(of: model.playlistManager.currentIndex) { _, _ in
      model.currentSongChanged()
    }
    .onDisappear { model.onDisappear() }
    .alert(model.playback.playingError?.errorDescription
           ?? String(localized: "An unknown error occurred during playback."),
           isPresented: Bindable(model.playback).failedPlaying) {
      Button("Okay", role: .cancel) { model.playingErrorOkayTapped() }
    }
    .alert(model.audioManager.initializationError?.errorDescription
           ?? String(localized: "An unknown error occurred during initialization."),
           isPresented: Bindable(model.audioManager).failedToInitialize) {
      Button("Okay", role: .cancel) { model.initializationErrorOkayTapped() }
    }
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        #if !targetEnvironment(simulator)
        if model.visualizerSelection.current == .abstractExpressionism {
          Button {
            model.clearCanvasButtonTapped()
          } label: {
            Image(systemName: "eraser")
          }
          .accessibilityLabel("Clear Canvas")
        }

        if model.visualizerSelection.current == .technicolorGas {
          Menu {
            Picker("Solver", selection: Bindable(model.visualizerSelection).technicolorGasSolver) {
              ForEach(TechnicolorGasSolver.allCases, id: \.self) { mode in
                Text(mode.displayName)
              }
            }
          } label: {
            Image(systemName: "graph.2d")
          }
          .accessibilityLabel("Technicolor Gas Solver Mode")
        }
        #endif

        Button {
          Task { await model.screenshotButtonTapped() }
        } label: {
          Image(systemName: "camera")
        }
        .accessibilityLabel("Capture Screenshot")

        #if !targetEnvironment(simulator)
        Button {
          Task { await model.recordButtonTapped() }
        } label: {
          Image(systemName: model.recorder.isRecording ? "stop.circle.fill" : "record.circle")
            .foregroundStyle(model.recorder.isRecording ? AnyShapeStyle(.red) : AnyShapeStyle(.black))
            .symbolEffect(.pulse, isActive: model.recorder.isRecording)
        }
        .accessibilityLabel(model.recorder.isRecording ? Text("Stop Recording") : Text("Record Video"))
        #endif
      }

      ToolbarSpacer(.fixed, placement: .topBarTrailing)

      ToolbarItem(placement: .topBarTrailing) {
        visualizerSelectorMenu
      }
    }
  }

  private var visualizerSelectorMenu: some View {
    let current = model.visualizerSelection.current
    return Menu {
      ForEach(VMVisualizer.allCases, id: \.self) { type in
        Button {
          model.visualizerSelected(type)
        } label: {
          if type == current {
            Label(type.displayName, systemImage: "checkmark")
          } else {
            Text(type.displayName)
          }
        }
      }
    } label: {
      Text(current.toolbarName)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel(Text(current.displayName))
        .accessibilityInputLabels([
          Text(current.toolbarName),
          Text(current.displayName),
        ])
    }
  }

  private var toastBackground: AnyShapeStyle {
    if colorSchemeContrast == .increased || reduceTransparency {
      AnyShapeStyle(.black.opacity(0.85))
    } else {
      AnyShapeStyle(.ultraThinMaterial)
    }
  }
}

private struct PlayerToast: View {
  let text: Text
  let isVisible: Bool
  let background: AnyShapeStyle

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
      .frame(maxHeight: .infinity, alignment: .top)
      .padding(.top, 12)
      .allowsHitTesting(false)
      .accessibilityHidden(!isVisible)
  }
}

private struct AudioReactiveVisualizerLayer: View {
  let currentVisualizer: VMVisualizer
  let albumArt: UIImage?
  let prefersHiddenControls: Bool

  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
  @Dependency(AccessibilityManager.self) private var accessibilityManager
  @Dependency(AudioEngineManager.self) private var audioManager

  private var controlsHidden: Bool {
    prefersHiddenControls && !voiceOverEnabled && !switchControlEnabled
      && !accessibilityManager.keepsControlsVisible
  }

  var body: some View {
    VisualizerContainerView(
      currentVisualizer: currentVisualizer,
      albumArt: albumArt,
      isPlaying: audioManager.isPlaying
    )
    .environment(\.visualizerTouchesEnabled, controlsHidden)
  }
}

private struct PlayerControlsLayer: View {
  let model: MusicPlayerViewModel

  private var playback: PlaybackController { model.playback }
  private var audioManager: AudioEngineManager { model.audioManager }
  private var playlistManager: AudioPlaylistManager { model.playlistManager }

  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
  @Dependency(AccessibilityManager.self) private var accessibilityManager
  @ScaledMetric(relativeTo: .title2) private var titleHeight: CGFloat = 40

  private let sliderColor: Color = .white

  private var increasedContrast: Bool { colorSchemeContrast == .increased }
  private var normalFillColor: Color { increasedContrast ? sliderColor : sliderColor.opacity(0.5) }
  private var emptyColor: Color { sliderColor.opacity(increasedContrast ? 0.5 : 0.35) }
  private var controlsHidden: Bool {
    model.prefersHiddenControls && !voiceOverEnabled && !switchControlEnabled
      && !accessibilityManager.keepsControlsVisible
  }

  var body: some View {
    VStack {
      Spacer()
      if let current = playlistManager.currentAudioSource {
        MarqueeTextView(
          "\(current.title ?? String(localized: "Unknown")) • \(current.artist ?? String(localized: "Unknown"))",
          resetID: playlistManager.currentIndex
        )
        .font(.title2)
        .fontWeight(.semibold)
        .foregroundStyle(.white)
        .frame(height: titleHeight)
      }

      ProgressSliderView(value: { audioManager.currentTime },
                         setValue: { audioManager.currentTime = $0 },
                         inRange: TimeInterval.zero...max(audioManager.duration, 0.1),
                         activeFillColor: sliderColor,
                         fillColor: normalFillColor,
                         emptyColor: emptyColor,
                         height: 8,
                         onEditingChanged: progressSliderEditingChanged)
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .frame(height: 60)
      .padding(.horizontal)

      HStack {
        SkipBackwardButton(playback: playback, color: normalFillColor)
          .padding()

        Spacer()

        Button {
          playback.togglePlayback()
        } label: {
          Image(systemName: audioManager.isPlaying ? "pause" : "play")
            .foregroundStyle(normalFillColor)
        }
        .accessibilityLabel(audioManager.isPlaying ? Text("Pause") : Text("Play"))
        .padding()

        Spacer()

        Button {
          playback.skipForwards()
        } label: {
          Image(systemName: "forward")
            .foregroundStyle(normalFillColor)
        }
        .accessibilityLabel("Next")
        .padding()
      }
      .contentShape(Rectangle())
      .padding(.horizontal)

      AudioRoutePickerView(tintColor: UIColor(normalFillColor))
        .frame(width: 44, height: 44)
        .accessibilityLabel("Audio Output")
        .padding(.bottom)
    }
    .background(
      LinearGradient(
        stops: [
          .init(color: .clear, location: 0.4),
          .init(color: .black.opacity(increasedContrast ? 0.9 : 0.7), location: 1.0),
        ],
        startPoint: .top,
        endPoint: .bottom
      )
    )
    .contentShape(Rectangle())
    .onTapGesture { controlsTapped() }
    .zIndex(1)
    .opacity(controlsHidden ? 0 : 1)
    .allowsHitTesting(!controlsHidden)
    .accessibilityHidden(controlsHidden)
  }

  private func controlsTapped() {
    withAnimation(.easeInOut) {
      model.controlsTapped()
    }
  }

  private func progressSliderEditingChanged(_ isDragging: Bool) {
    guard !isDragging else { return }
    audioManager.seek(to: audioManager.currentTime)
  }
}

extension TechnicolorGasSolver {
  var displayName: LocalizedStringResource {
    switch self {
    case .pressureMultigrid: "V-grid solver (more realistic)"
    case .jacobi: "Jacobi solver (more efficient)"
    }
  }
}
