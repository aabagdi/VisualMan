//
//  View+StitchableShader.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

import SwiftUI
import Dependencies

struct StitchableShaderEffect: ViewModifier {
  let shader: StitchableShader
  var audio: SmoothedAudio

  @Dependency(VisualizerRecorder.self) private var recorder

  func body(content: Content) -> some View {
    content.visualEffect { [shader, audio] content, proxy in
      content.colorEffect(Shader(function: ShaderFunction(library: .default, name: shader.rawValue),
                                 arguments: Self.arguments(for: shader, audio: audio, size: proxy.size)))
    }
    .onChange(of: audio.time) {
      guard recorder.isRecording else { return }
      recorder.recordShaderFrame(shader, audio: audio)
    }
  }

  private nonisolated static func arguments(for shader: StitchableShader, audio: SmoothedAudio,
                                            size: CGSize) -> [Shader.Argument] {
    var arguments: [Shader.Argument] = [
      .float(audio.time),
      .float(audio.bass),
      .float(audio.mid),
      .float(audio.high),
    ]
    switch shader {
    case .fireworks:
      arguments.append(.float(min((audio.bass + audio.mid + audio.high) / 3.0 * 1.2, 1.0)))
    case .plasma, .julia, .metaball, .interference, .voronoi, .auroraBorealis:
      arguments.append(.float3(audio.bandTime.x, audio.bandTime.y, audio.bandTime.z))
    }
    arguments.append(.float2(size))
    return arguments
  }
}

extension View {
  func stitchableShader(_ shader: StitchableShader, audio: SmoothedAudio) -> some View {
    modifier(StitchableShaderEffect(shader: shader, audio: audio))
  }
}
