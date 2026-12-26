//
//  TiltTracker.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/11/26.
//

import CoreMotion
import UIKit
import simd

@MainActor
protocol TiltMotionSource: AnyObject {
  var isAvailable: Bool { get }
  var rotationRate: SIMD3<Float>? { get }
  var gravity: SIMD3<Float>? { get }
  func start(updateInterval: TimeInterval)
  func stop()
}

@MainActor
final class DeviceTiltMotionSource: TiltMotionSource {
  private let motion = CMMotionManager()

  var isAvailable: Bool { motion.isDeviceMotionAvailable }

  var rotationRate: SIMD3<Float>? {
    guard let rate = motion.deviceMotion?.rotationRate else { return nil }
    return SIMD3(Float(rate.x), Float(rate.y), Float(rate.z))
  }

  var gravity: SIMD3<Float>? {
    guard let gravity = motion.deviceMotion?.gravity else { return nil }
    return SIMD3(Float(gravity.x), Float(gravity.y), Float(gravity.z))
  }

  func start(updateInterval: TimeInterval) {
    motion.deviceMotionUpdateInterval = updateInterval
    motion.startDeviceMotionUpdates()
  }

  func stop() {
    motion.stopDeviceMotionUpdates()
  }
}

struct DeviceTurn: Equatable {
  var rate: Float = 0
  var down: SIMD2<Float> = .zero
}

@MainActor
final class TiltTracker {
  nonisolated static let recentreSeconds: Float = 10
  nonisolated static let maxTilt: Float = 0.7
  nonisolated static let restEye = SIMD3<Float>(0, 0, 1)
  nonisolated static let updateInterval: TimeInterval = 1 / 60
  nonisolated static let settleSeconds: Float = 0.2
  nonisolated static let settledTilt: Float = 0.002

  private let source: any TiltMotionSource
  var memorySeconds: Float = TiltTracker.recentreSeconds
  private var eye = TiltTracker.restEye
  private(set) var isRunning = false
  private var awaitsFirstStep = false

  var isSettled: Bool { eye == Self.restEye }

  init(source: any TiltMotionSource = DeviceTiltMotionSource()) {
    self.source = source
  }

  func start() {
    guard !isRunning, source.isAvailable else { return }
    source.start(updateInterval: Self.updateInterval)
    isRunning = true
    awaitsFirstStep = true
  }

  func stop() {
    pause()
    eye = Self.restEye
  }

  func update(seconds: Float, orientation: UIInterfaceOrientation) -> SIMD2<Float> {
    let step = awaitsFirstStep ? 0 : seconds
    awaitsFirstStep = false
    if isRunning, let rate = source.rotationRate {
      eye = Self.advance(eye: eye, rotationRate: rate, seconds: step, memorySeconds: memorySeconds)
    }
    return Self.screenTilt(eye: eye, orientation: orientation)
  }

  func settle(seconds: Float, orientation: UIInterfaceOrientation) -> SIMD2<Float> {
    pause()
    eye = Self.relax(eye: eye, seconds: seconds)
    return Self.screenTilt(eye: eye, orientation: orientation)
  }

  func turn(orientation: UIInterfaceOrientation) -> DeviceTurn {
    guard isRunning, let rate = source.rotationRate, let gravity = source.gravity else { return DeviceTurn() }
    return DeviceTurn(rate: rate.z, down: Self.screenVector(gravity, orientation: orientation))
  }

  private func pause() {
    guard isRunning else { return }
    source.stop()
    isRunning = false
  }

  nonisolated static func relax(eye: SIMD3<Float>, seconds: Float) -> SIMD3<Float> {
    let next = eye + (restEye - eye) * (1 - exp(-seconds / settleSeconds))
    let length = simd_length(next)
    guard length > 1e-4, simd_length(SIMD2(next.x, next.y)) > settledTilt * length else { return restEye }
    return next / length
  }

  nonisolated static func advance(eye: SIMD3<Float>, rotationRate: SIMD3<Float>, seconds: Float,
                                  memorySeconds: Float = recentreSeconds) -> SIMD3<Float> {
    var next = eye - simd_cross(rotationRate, eye) * seconds
    next += (restEye - next) * (1 - exp(-seconds / memorySeconds))
    let length = simd_length(next)
    guard length > 1e-4 else { return restEye }
    return next / length
  }

  nonisolated static func screenVector(_ vector: SIMD3<Float>, orientation: UIInterfaceOrientation) -> SIMD2<Float> {
    switch orientation {
    case .landscapeRight: SIMD2(-vector.y, -vector.x)
    case .landscapeLeft: SIMD2(vector.y, vector.x)
    case .portraitUpsideDown: SIMD2(-vector.x, vector.y)
    default: SIMD2(vector.x, -vector.y)
    }
  }

  nonisolated static func screenTilt(eye: SIMD3<Float>, orientation: UIInterfaceOrientation) -> SIMD2<Float> {
    let tilt = screenVector(eye, orientation: orientation)
    let length = simd_length(tilt)
    return length > maxTilt ? tilt * (maxTilt / length) : tilt
  }
}
