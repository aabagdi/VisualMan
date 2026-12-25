//
//  SharedKeys.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 11/24/26.
//

import Sharing

extension SharedKey where Self == AppStorageKey<Bool>.Default {
  static var hapticsEnabled: Self {
    Self[.appStorage("hapticsEnabled"), default: true]
  }

  static var keepsControlsVisible: Self {
    Self[.appStorage("keepsControlsVisible"), default: false]
  }

  static var visualizerInteractionEnabled: Self {
    Self[.appStorage("visualizerInteractionEnabled"), default: true]
  }

  static var hidesScreenMirroringHint: Self {
    Self[.appStorage("hideScreenMirroringHint"), default: false]
  }
}

extension SharedKey where Self == AppStorageKey<Double>.Default {
  static var hapticsStrength: Self {
    Self[.appStorage("hapticsStrength"), default: HapticsManager.Constants.defaultStrength]
  }
}

extension SharedKey where Self == AppStorageKey<VisualizerRecordingFormat>.Default {
  static var visualizerRecordingFormat: Self {
    Self[.appStorage("visualizerRecordingFormat"), default: .hdr]
  }
}

extension SharedKey where Self == AppStorageKey<VisualizerUsage>.Default {
  static var visualizerUsage: Self {
    Self[.appStorage("visualizerUsage"), default: VisualizerUsage()]
  }
}

extension SharedKey where Self == AppStorageKey<Bool?> {
  static var reducesFlashingOverride: Self {
    .appStorage("reducesFlashing")
  }
}

extension SharedKey where Self == AppStorageKey<VisualizerIntensity?> {
  static var visualizerIntensityOverride: Self {
    .appStorage("visualizerIntensity")
  }
}

extension SharedKey where Self == AppStorageKey<VisualizerQuality?> {
  static var visualizerQualityOverride: Self {
    .appStorage("visualizerQuality")
  }
}
