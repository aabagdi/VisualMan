//
//  TechnicolorGasRenderer+Resources.swift
//  VisualMan
//

#if !targetEnvironment(simulator)
import Metal
import os

extension TechnicolorGasRenderer {
  struct Resources {
    let commandQueue: GPUCommandQueue
    let commandBuffer: GPUCommandBuffer
    let sharedEvent: MTLSharedEvent
    let allocators: [GPUCommandAllocator]
    let uniformBuffers: [MTLBuffer]
    let firstUniformBuffer: MTLBuffer
    let argumentTables: [GPUArgumentTable]
    let gridSize: Int
    let textures: Textures
    let residencySet: GPUResidencySet
    let technicolorLUT: MTLTexture
    let technicolorGrain: MTLTexture
    let stretchStatsBuffer: MTLBuffer
  }

  static func createResidencySet(device: MTLDevice) -> GPUResidencySet? {
    guard let residencySet = GPUResidencySet(device: device, initialCapacity: 40) else {
      logger.error("Failed to create residency set")
      return nil
    }
    return residencySet
  }

  static func makeResources(device: MTLDevice) -> Resources? {
    guard let commandQueue = GPUCommandQueue(device: device),
          let commandBuffer = commandQueue.makeCommandBuffer(device: device),
          let sharedEvent = device.makeSharedEvent() else {
      return nil
    }
    sharedEvent.signaledValue = 0

    guard let allocatorsAndBuffers = createAllocatorsAndBuffers(device: device),
          let firstUniformBuffer = allocatorsAndBuffers.buffers.first else { return nil }

    guard let argumentTables = createArgumentTables(device: device) else { return nil }
    let initialGrid = 1024
    guard let textures = createTextures(device: device, width: initialGrid, height: initialGrid),
          let residencySet = createResidencySet(device: device),
          let technicolorLUT = createTechnicolorLUT(device: device),
          let technicolorGrain = createTechnicolorGrain(device: device) else { return nil }
    guard let stretchStatsBuffer = device.makeBuffer(
      length: stretchStatsStride * Int(maxFramesInFlight),
      options: .storageModeShared) else { return nil }
    memset(stretchStatsBuffer.contents(), 0, stretchStatsBuffer.length)

    return Resources(commandQueue: commandQueue,
                     commandBuffer: commandBuffer,
                     sharedEvent: sharedEvent,
                     allocators: allocatorsAndBuffers.allocators,
                     uniformBuffers: allocatorsAndBuffers.buffers,
                     firstUniformBuffer: firstUniformBuffer,
                     argumentTables: argumentTables,
                     gridSize: initialGrid,
                     textures: textures,
                     residencySet: residencySet,
                     technicolorLUT: technicolorLUT,
                     technicolorGrain: technicolorGrain,
                     stretchStatsBuffer: stretchStatsBuffer)
  }

  func configureResidencySet() {
    packedVelocityViews = Self.makePackedVelocityViews([velocityA, velocityB, flowMapStartVelocity])
    for tex in residentSimulationTextures { residencySet.addAllocation(tex) }
    residencySet.addAllocation(technicolorLUT)
    residencySet.addAllocation(technicolorGrain)
    residencySet.addAllocation(stretchStatsBuffer)
    for buf in uniformBuffers { residencySet.addAllocation(buf) }

    residencySet.commit()

    commandQueue.addResidencySet(residencySet)
  }
}

#endif
