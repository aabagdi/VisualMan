//
//  AudioCAMetalLayerView.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 4/9/26.
//

#if !targetEnvironment(simulator)
import SwiftUI
import Metal
import QuartzCore
import Dependencies
import os

nonisolated let blitLogger = Logger(subsystem: "com.VisualMan", category: "AudioMetalView")

struct AudioCAMetalLayerView<R: MetalVisualizerRenderer>: UIViewRepresentable {
  let renderer: R
  var config: MetalViewConfig = MetalViewConfig()

  func makeUIView(context: Context) -> CAMetalHostView {
    let makeState = pointsOfInterest.beginInterval("Make Metal View", id: pointsOfInterest.makeSignpostID(),
                                                   "\(String(describing: R.self), privacy: .public)")
    defer { pointsOfInterest.endInterval("Make Metal View", makeState) }
    let view = CAMetalHostView()
    let layer = view.metalLayer
    layer.device = renderer.device
    layer.pixelFormat = config.pixelFormat
    layer.framebufferOnly = true
    layer.maximumDrawableCount = 3
    layer.isOpaque = true
    layer.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    view.backgroundColor = config.backgroundColor ?? .black
    view.isOpaque = true
    view.accessibilityIgnoresInvertColors = true

    context.coordinator.clearColor = config.clearColor
    context.coordinator.maxFPS = config.maxFramesPerSecond
    context.coordinator.tracksTouches = config.tracksTouches
    context.coordinator.tracksTilt = config.tracksTilt
    context.coordinator.attach(view: view)
    return view
  }

  func updateUIView(_ uiView: CAMetalHostView, context: Context) {
    context.coordinator.clearColor = config.clearColor
    context.coordinator.maxFPS = config.maxFramesPerSecond
    context.coordinator.tracksTouches = config.tracksTouches
    context.coordinator.tracksTilt = config.tracksTilt
  }

  static func dismantleUIView(_ uiView: CAMetalHostView, coordinator: Coordinator) {
    let dismantleState = pointsOfInterest.beginInterval("Dismantle Metal View", id: pointsOfInterest.makeSignpostID(),
                                                        "\(String(describing: R.self), privacy: .public)")
    defer { pointsOfInterest.endInterval("Dismantle Metal View", dismantleState) }
    coordinator.detach()
    let renderer = coordinator.renderer
    renderer.sharedEvent.wait(untilSignaledValue: renderer.frameNumber, timeoutMS: 100)
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(renderer: renderer, config: config)
  }

  @MainActor
  final class Coordinator: NSObject {
    let renderer: R
    @Dependency(AudioEngineManager.self) private var audioManager
    @Dependency(VisualizerQualityManager.self) private var qualityManager
    @Dependency(VisualizerRecorder.self) var recorder
    private var quality: VisualizerQuality?
    var clearColor: MTLClearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    var tracksTouches = false {
      didSet {
        if oldValue, !tracksTouches { renderer.setTouches([]) }
      }
    }
    var tracksTilt = false
    let tiltTracker = TiltTracker()
    private var lastFrameTime: CFTimeInterval = 0
    let config: MetalViewConfig
    private var tracksDisplayHeadroom = false
    var blitPipeline: (any MTLRenderPipelineState)?
    var blitArgumentTables: [GPUArgumentTable]?
    var recordingArgumentTables: [GPUArgumentTable]?
    var presentCommandBuffer: GPUCommandBuffer?
    var presentAllocators: [GPUCommandAllocator]
    var presentEvent: MTLSharedEvent?
    var presentCount: UInt64 = 0
    var heldFrame: MTLTexture?
    let computeListener = MTLSharedEventListener(dispatchQueue: DispatchQueue(label: "com.VisualMan.FrameCost"))
    var firstFrameState: OSSignpostIntervalState?

    private var thermalObserver: (any NSObjectProtocol)?
    private var lifecycle: AppLifecycleObserver?
    var currentThermalState: ProcessInfo.ThermalState = .nominal
    var drawableScaleFactor: CGFloat = 1.0
    private weak var hostView: CAMetalHostView?
    var displayLink: CADisplayLink?
    private var isInBackground = false
    private var isInWindow = false
    var targetFPS: Int = 120
    let pacer = FramePacer()
    private var pacedFPS: Int = 120
    private var governor: FramePacer.Governor
    var maxFPS: Int = 120 {
      didSet {
        guard maxFPS != oldValue else { return }
        displayLink?.preferredFrameRateRange = makeFrameRateRange()
      }
    }
    private var framesRendered: Int = 0
    private var gpuRampedUp = false
    private let rampUpFrameThreshold = 30
    private var hasEverPresented = false
    var presentResourceRetry = RetryBackoff()
    private var consecutiveSkippedFrames = 0
    private let stalledGPUFrameThreshold = 120

    init(renderer: R, config: MetalViewConfig) {
      self.renderer = renderer
      self.config = config
      governor = FramePacer.Governor(startRate: config.startFramesPerSecond)
      if config.pacesFrameRate { pacedFPS = governor.rate }

      let device = renderer.device
      self.blitPipeline = Self.makeBlitPipeline(device: device, pixelFormat: config.pixelFormat)
      self.blitArgumentTables = Self.makeBlitArgumentTables(device: device)
      self.presentAllocators = Self.makePresentAllocators(device: device)
      self.presentCommandBuffer = renderer.commandQueue.makeCommandBuffer(device: device)
      self.presentEvent = device.makeSharedEvent()

      super.init()
      currentThermalState = ProcessInfo.processInfo.thermalState
      applyThermalPolicy()
      thermalObserver = NotificationCenter.default.addObserver(
        forName: ProcessInfo.thermalStateDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.thermalStateChanged()
        }
      }
      lifecycle = AppLifecycleObserver(
        onBackground: { [weak self] in self?.setBackgrounded(true) },
        onForeground: { [weak self] in self?.setBackgrounded(false) })
    }

    isolated deinit {
      if let observer = thermalObserver {
        NotificationCenter.default.removeObserver(observer)
      }
    }

    func attach(view: CAMetalHostView) {
      firstFrameState = pointsOfInterest.beginInterval("Time to First Frame", id: pointsOfInterest.makeSignpostID(),
                                                       "\(String(describing: R.self), privacy: .public)")
      self.hostView = view
      if case .metal4(let queue) = renderer.commandQueue {
        queue.addResidencySet(view.metalLayer.residencySet)
      }
      view.onWindowAttach = { [weak self] in
        self?.windowAttached()
      }
      view.onWindowDetach = { [weak self] in
        self?.windowDetached()
      }
      view.isMultipleTouchEnabled = true
      view.onTouchesChanged = { [weak self] touches in
        guard let self, tracksTouches else { return }
        renderer.setTouches(touches)
      }
      if view.window != nil {
        windowAttached()
      }
    }

    private func windowAttached() {
      isInWindow = true
      configureDrawable()
      startDisplayLinkIfNeeded()
      displayLink?.isPaused = isInBackground
    }

    private func windowDetached() {
      isInWindow = false
      stopTilt()
      displayLink?.isPaused = true
    }

    func detach() {
      if let firstFrameState {
        pointsOfInterest.endInterval("Time to First Frame", firstFrameState, "Detached before first frame")
        self.firstFrameState = nil
      }
      hostView?.onWindowAttach = nil
      hostView?.onWindowDetach = nil
      hostView?.onTouchesChanged = nil
      if tracksTouches { renderer.setTouches([]) }
      stopTilt()
      if let hostView {
        presentEvent?.wait(untilSignaledValue: presentCount, timeoutMS: 100)
        if case .metal4(let queue) = renderer.commandQueue {
          queue.removeResidencySet(hostView.metalLayer.residencySet)
        }
      }
      displayLink?.invalidate()
      displayLink = nil
      hostView = nil
    }

    private func startDisplayLinkIfNeeded() {
      guard displayLink == nil else { return }
      syncQuality()
      let scene = hostView?.window?.windowScene
      let externalScreen = scene?.session.role == .windowExternalDisplayNonInteractive ? scene?.screen : nil
      let link = externalScreen?.displayLink(withTarget: self, selector: #selector(onDisplayLink))
        ?? CADisplayLink(target: self, selector: #selector(onDisplayLink))
      link.preferredFrameRateRange = makeFrameRateRange()
      link.add(to: .main, forMode: .common)
      self.displayLink = link
    }

    @objc private func onDisplayLink() {
      autoreleasepool {
        drawFrame()
      }
    }

    private func drawFrame() {
      guard let view = hostView, !isInBackground else { return }
      guard !pacer.takeFrameSkip() else { return }

      framesRendered += 1
      if !gpuRampedUp && framesRendered >= rampUpFrameThreshold {
        gpuRampedUp = true
      }

      let drawableSize = view.metalLayer.drawableSize
      let scale = updateResolutionScale()
      let scaledWidth = Int((drawableSize.width * scale).rounded())
      let scaledHeight = Int((drawableSize.height * scale).rounded())
      guard scaledWidth > 0, scaledHeight > 0 else { return }

      let now = CACurrentMediaTime()
      if lastFrameTime > 0, now - lastFrameTime > 0.1 {
        renderer.prepareForResume()
      }
      updateDeviceInputs(from: lastFrameTime, to: now, view: view, renderWidth: scaledWidth)
      lastFrameTime = now

      guard hasPresentResources || recoverPresentResources(pixelFormat: view.metalLayer.pixelFormat),
            let blitPipeline else { return }

      updateDisplayHeadroom(for: view)

      updatePacing()

      if config.pacesFrameRate,
         presentHeldFrame(pipeline: blitPipeline, layer: view.metalLayer, skipsAfterWait: blockedDrawableWait) {
        hasEverPresented = true
      }

      let audioLevels = audioManager.audioLevels
      let intermediateTex = renderer.encodeFrame(
        bass: audioLevels.bassLevel,
        mid: audioLevels.midLevel,
        high: audioLevels.highLevel,
        drawableWidth: scaledWidth,
        drawableHeight: scaledHeight
      )

      let submitted = CACurrentMediaTime()
      commitOrTrackSkippedFrame(encoded: intermediateTex != nil)

      if config.pacesFrameRate, let intermediateTex {
        holdFrame(intermediateTex, submitted: submitted)
        return
      }

      guard intermediateTex != nil || !hasEverPresented,
            let drawable = pacer.acquireDrawable(skipsAfterWait: blockedDrawableWait,
                                                 view.metalLayer.nextDrawable) else { return }

      if presentFrame(pipeline: blitPipeline,
                      intermediateTex: intermediateTex,
                      drawable: drawable,
                      submitted: submitted) {
        hasEverPresented = true
      }
    }
  }
}

extension AudioCAMetalLayerView.Coordinator {
  private func updateDisplayHeadroom(for view: CAMetalHostView) {
    guard tracksDisplayHeadroom, let screen = view.window?.windowScene?.screen else { return }
    renderer.setDisplayHeadroom(Float(screen.currentEDRHeadroom))
  }

  private func configureDrawable() {
    guard let layer = hostView?.metalLayer else { return }
    let screen = hostView?.window?.windowScene?.screen
    let extended = config.wantsExtendedDynamicRange && (screen.map { $0.potentialEDRHeadroom > 1 } ?? true)
    let fallsBack = config.wantsExtendedDynamicRange && !extended
    let pixelFormat = fallsBack ? config.standardRangePixelFormat : config.pixelFormat
    configurePresentResources(pixelFormat: pixelFormat, rebuildsPipeline: pixelFormat != layer.pixelFormat)
    layer.pixelFormat = pixelFormat
    layer.colorspace = fallsBack ? config.standardRangeColorSpace : config.colorSpace
    layer.wantsExtendedDynamicRangeContent = extended
    tracksDisplayHeadroom = extended
    if !extended {
      renderer.setDisplayHeadroom(1)
    }
  }

  private func setBackgrounded(_ background: Bool) {
    isInBackground = background
    displayLink?.isPaused = background || !isInWindow
    if background { stopTilt() }
    if !background {
      pacer.reset()
      governor.restart()
      renderer.recoverFromStalledGPU()
      recoverFromStalledPresents()
    }
  }

  private var requestedFPS: Int {
    min(targetFPS, maxFPS, pacedFPS, quality?.maxFramesPerSecond ?? maxFPS)
  }

  func makeFrameRateRange() -> CAFrameRateRange {
    let preferred = Float(requestedFPS)
    if preferred >= 120 {
      return CAFrameRateRange(minimum: 60, maximum: preferred, preferred: preferred)
    }
    return CAFrameRateRange(minimum: preferred, maximum: preferred, preferred: preferred)
  }

  private var blockedDrawableWait: CFTimeInterval? {
    guard config.pacesFrameRate, hasEverPresented, governor.allowsFrameSkip else { return nil }
    return FramePacer.blockedDrawableLoad / Double(requestedFPS)
  }

  private func updateResolutionScale() -> CGFloat {
    drawableScaleFactor * CGFloat(syncQuality().resolutionScale)
  }

  @discardableResult
  private func syncQuality() -> VisualizerQuality {
    let level = qualityManager.level
    if level != quality {
      quality = level
      renderer.setSimulationDetail(level.simulationDetail)
      displayLink?.preferredFrameRateRange = makeFrameRateRange()
    }
    return level
  }

  private func commitOrTrackSkippedFrame(encoded: Bool) {
    if encoded {
      renderer.commitCompute()
      consecutiveSkippedFrames = 0
      return
    }
    consecutiveSkippedFrames += 1
    if consecutiveSkippedFrames >= stalledGPUFrameThreshold {
      consecutiveSkippedFrames = 0
      renderer.recoverFromStalledGPU()
      recoverFromStalledPresents()
    }
  }

  private func updatePacing() {
    guard config.pacesFrameRate, let link = displayLink else { return }
    let linkPeriod = link.targetTimestamp - link.timestamp
    let requestedPeriod = 1 / Double(requestedFPS)
    let isOffGrid = linkPeriod < requestedPeriod * FramePacer.offGridPeriod
    let cost = pacer.takeFrameCost()
    var rate = governor.tick(isOffGrid: isOffGrid)
    let leftGrid = rate != pacedFPS
    if !leftGrid, let cost {
      rate = governor.update(cost: cost, displayPeriod: max(linkPeriod, requestedPeriod))
    }
    guard rate != pacedFPS else { return }
    let reason = leftGrid ? "off grid" : String(format: "frames cost %.2f ms", (cost ?? 0) * 1000)
    let periodMS = linkPeriod * 1000
    blitLogger.info("""
      Display rate \(self.pacedFPS) -> \(rate) Hz, \(reason, privacy: .public), \
      link period \(periodMS, format: .fixed(precision: 2)) ms
      """)
    pacedFPS = rate
    link.preferredFrameRateRange = makeFrameRateRange()
    pacer.reset()
  }
}

#endif
