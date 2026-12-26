//
//  MetalViewConfig.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/9/26.
//

#if !targetEnvironment(simulator)
import UIKit
import Metal

struct MetalViewConfig {
  var clearColor: MTLClearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
  var backgroundColor: UIColor?
  var maxFramesPerSecond: Int = 120
  var pacesFrameRate: Bool = false
  var startFramesPerSecond: Int = FramePacer.startRate
  var colorSpace: CGColorSpace?
  var pixelFormat: MTLPixelFormat = .bgra8Unorm
  var wantsExtendedDynamicRange: Bool = false
  var standardRangeColorSpace: CGColorSpace?
  var standardRangePixelFormat: MTLPixelFormat = .bgra8Unorm
  var tracksTouches: Bool = false
  var tracksTilt: Bool = false
}

#endif
