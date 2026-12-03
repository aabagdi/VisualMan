# Architecture

VisualMan follows **MV (Model–View) with a dependency-injected service layer**, plus a protocol-based rendering layer for the Metal visualizers. SwiftUI views read `@Observable` services directly; a view model is added only when a screen has real logic of its own.

## Layers

| Layer | Where | What lives there |
| --- | --- | --- |
| System entry points | `VisualMan/App/`, `VisualMan/Intents/` | App and scene delegates, the external display scene, App Intents and Siri |
| UI | `VisualMan/Views/`, `VisualMan/ViewModels/` | SwiftUI views; view models such as `MusicPlayerViewModel` |
| Services | `VisualMan/Managers/`, `VisualMan/Components/` | Long-lived `@Observable` managers: audio engine, playback, playlist, haptics, accessibility, usage stats |
| Models and protocols | `VisualMan/Models/`, `VisualMan/Protocols/` | Value types and the seams between layers (`AudioSource`, `PlaybackEngine`, `NowPlayingControls`) |
| Dependency wiring | `VisualMan/Dependencies/` | `DependencyKey` conformances and `@Shared` keys |
| Rendering | `VisualMan/Managers/Renderers/`, `VisualMan/Extensions/<Renderer>/`, `VisualMan/Shaders/Compute/`, `VisualMan/Views/VisualizerViews/Compute/` | The four Metal renderers (Metal 4, with a Metal 3 fallback), their shaders, the `MetalVisualizerRenderer` protocol and the `CAMetalLayer` host view |

## Rules

- **Dependencies point one way.** Entry points and views call services; services never import SwiftUI or reference a view. Views that services need, such as `VisualizerSnapshotHost` and `AudioMetalView`, live in `Views/`. SwiftLint enforces this for `Managers/`, `Components/`, `Models/`, `Protocols/` and `Intents/` with the `service_layer_imports_swiftui` custom rule.
- **Renderers stay self-contained.** A renderer only receives band levels and a drawable size through `encodeFrame`; it never reads app state. The host view is the one place that pulls audio from `AudioEngineManager`.
- **Services are reached through swift-dependencies.** Views, models and intents use `@Dependency(SomeManager.self)`, so App Intents and the TV scene share the same instances as the main UI without going through the view tree.
- **Real-time data is pulled, not pushed.** Visualizers and the Metal host read audio levels from `AudioEngineManager` every frame. They never receive them as view inputs, so the audio rate never invalidates SwiftUI views.
- **View models are optional.** Add an `@Observable` view model when a screen has logic worth testing (`MusicPlayerViewModel`). Its methods are named after what the user did (`screenshotButtonTapped()`), and async work is `async` so tests can await it. `ThreeDBarsVisualizerViewModel` is a plain class rather than an `@Observable` one: it drives RealityKit entities from a display link, and no SwiftUI view reads its state.

## Rendering

Each renderer conforms to `MetalVisualizerRenderer`: it encodes its compute passes into its own command buffer and returns an intermediate texture. `AudioMetalView` drives any renderer from a `CADisplayLink`, then blits and presents the result in a separate command buffer. Adding a visualizer means adding a renderer type and a small SwiftUI view in the app that wraps it in `MetalVisualizerContainerView`.

Compute and stitchable shaders compile into the app's `default.metallib` and share `Shaders/Utilities/ShaderUtils.h`. The renderers, the host view and the `GPU*` wrappers are wrapped in `#if !targetEnvironment(simulator)`, because the Simulator SDK ships empty MTL4 headers and the wrappers name MTL4 types on both backends.

Renderers and the host view talk to the GPU through the `GPU*` enums in `VisualMan/Components/` (`GPUCommandQueue`, `GPUCommandBuffer`, `GPUComputeEncoder`, `GPUArgumentTable`, `GPUPipelineCompiler`). Each has a `.metal4` case that forwards to the `MTL4` object and a `.metal3` case backed by the classes in `Metal3Commands.swift`, so devices without Metal 4 (A13) run the same renderers and shaders. `GPUBackend(device:)` picks the backend once per device; the launch argument `-VisualizerForceMetal3 YES` forces the Metal 3 path on a Metal 4 device for testing.

## Testing

`VisualManTests` is a Swift Testing bundle hosted in the app. It links only `DependenciesTestSupport`, and every suite extends `BaseSuite`, which applies `.serialized` and a `.dependencies` trait (an immediate clock and incrementing UUIDs). `PlaybackController` depends on the `PlaybackEngine` and `NowPlayingControls` protocols rather than on `AudioEngineManager` and `LockScreenControlManager`, so tests drive it with `FakePlaybackEngine` and `FakeNowPlayingControls`.
