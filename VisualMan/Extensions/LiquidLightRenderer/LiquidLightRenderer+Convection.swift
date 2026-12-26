//
//  LiquidLightRenderer+Convection.swift
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#if !targetEnvironment(simulator)
import Metal

struct LiquidConvectionParams {
  var stepDt: Float
  var drive: Float
  var time: Float
  var dishRadius: Float
  var cellsAcross: Float
  var startsCold: UInt32
}

extension LiquidLightRenderer {
  struct ConvectionPipelines {
    let step: MTLComputePipelineState
    let spread: MTLComputePipelineState
  }

  struct Convection {
    var rise: [MTLTexture]
    let spread: MTLTexture
    var warmth: Float = 0
    var startsCold = true

    var all: [MTLTexture] { rise + [spread] }
  }

  static let convectionGrid = 96
  static let convectionCells: Float = 8 / dishZoom
  static let convectionRate: Float = 1.0
  static let maxConvectionStep: Float = 0.0045
  static let warmingSeconds: Float = 50
  static let coldDrive: Float = -0.2
  static let warmDrive: Float = 0.45
  static let agitationCooling: Float = 0.6

  static func makeConvection(device: MTLDevice) -> Convection? {
    func texture(_ format: MTLPixelFormat) -> MTLTexture? {
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: convectionGrid,
                                                                height: convectionGrid, mipmapped: false)
      descriptor.usage = [.shaderRead, .shaderWrite]
      descriptor.storageMode = .private
      return device.makeTexture(descriptor: descriptor)
    }
    guard let first = texture(.r32Float), let second = texture(.r32Float),
          let spread = texture(.rgba16Float) else { return nil }
    return Convection(rise: [first, second], spread: spread)
  }

  func becameSelected() {
    convection.warmth = 0
    convection.startsCold = true
  }

  var convectionDrive: Float {
    let agitation = min(1, pooled + stirred + abs(twist.swirl))
    return Self.coldDrive + (Self.warmDrive - Self.coldDrive) * convection.warmth - Self.agitationCooling * agitation
  }

  func stepConvection(encoder: GPUComputeEncoder) {
    convection.warmth += (1 - convection.warmth) * (1 - exp(-frameDt / Self.warmingSeconds))
    let span = frameDt * Self.convectionRate
    let steps = max(1, Int((span / Self.maxConvectionStep).rounded(.up)))
    func params(startsCold: Bool) -> GPUBufferAddress {
      writeUniform(LiquidConvectionParams(stepDt: span / Float(steps), drive: convectionDrive, time: wallClock,
                                          dishRadius: Self.floorRadius, cellsAcross: Self.convectionCells,
                                          startsCold: startsCold ? 1 : 0))
    }
    if convection.startsCold {
      convectionPass(encoder, pipelines.convection.step, output: convection.rise[1], params: params(startsCold: true))
      convection.rise.swapAt(0, 1)
      convection.startsCold = false
    }
    let warming = params(startsCold: false)
    for _ in 0..<steps {
      convectionPass(encoder, pipelines.convection.step, output: convection.rise[1], params: warming)
      convection.rise.swapAt(0, 1)
    }
    convectionPass(encoder, pipelines.convection.spread, output: convection.spread, params: warming)
  }

  private func convectionPass(_ encoder: GPUComputeEncoder, _ pipeline: MTLComputePipelineState,
                              output: MTLTexture, params: GPUBufferAddress) {
    encoder.setComputePipelineState(pipeline)
    argumentTable.setTexture(convection.rise[0], index: 0)
    argumentTable.setTexture(output, index: 1)
    argumentTable.setAddress(params, index: 0)
    encoder.dispatchThreads(threadsPerGrid: MTLSize(width: output.width, height: output.height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.barrier(afterEncoderStages: .dispatch, beforeEncoderStages: .dispatch)
  }
}

#endif
