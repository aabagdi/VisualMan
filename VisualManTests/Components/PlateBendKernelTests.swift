//
//  PlateBendKernelTests.swift
//  VisualManTests
//
//  Created by Aadit Bagdi on 12/11/26.
//

import Testing
@testable import VisualMan

extension BaseSuite {
  @Suite struct PlateBendKernelTests {
    private static let angles = (0...16).map { Double($0) * .pi / 16 }

    @Test(arguments: [Float(0.4), 0.56, 0.8, 1, 1.15, 1.4])
    func responseFollowsTheExactOperator(lengthScale: Float) {
      let weights = PlateBendKernel.weights(lengthScale: lengthScale)
      for angleY in Self.angles {
        for angleX in Self.angles {
          let response = PlateBendKernel.response(weights, angleX: angleX, angleY: angleY)
          let exact = PlateBendKernel.exactResponse(lengthScale: lengthScale, angleX: angleX, angleY: angleY)
          #expect(abs(response - exact) < 0.005, "scale \(lengthScale) at \(angleX), \(angleY)")
          #expect(response < 1.0001 && response > -0.001)
        }
      }
    }

    @Test func weightsOverTheWholeFootprintSumToOne() {
      let weights = PlateBendKernel.weights(lengthScale: 1)
      var total = 0.0
      for row in 0..<PlateBendKernel.side {
        for column in 0..<PlateBendKernel.side {
          total += Double(weights[row * PlateBendKernel.side + column]) * (row == 0 ? 1 : 2) * (column == 0 ? 1 : 2)
        }
      }
      #expect(abs(total - 1) < 1e-5)
    }

    @Test func kernelCoversOneQuadrantOfTheShaderFootprint() {
      #expect(PlateBendKernel.side == PlateBendKernel.radius + 1)
      #expect(PlateBendKernel.reference.count == PlateBendKernel.side * PlateBendKernel.side)
      #expect(PlateBendKernel.weights(lengthScale: 0.5).count == PlateBendKernel.reference.count)
    }

    @Test func referenceScaleKeepsTheTunedKernel() {
      let weights = PlateBendKernel.reference
      #expect(abs(weights[0] - 0.3010) < 1e-3)
      #expect(abs(weights[1] - 0.1378) < 1e-3)
      #expect(abs(weights[PlateBendKernel.side] - weights[1]) < 1e-6)
    }

    @Test func largerCellsBendLessPerCell() {
      let reference = PlateBendKernel.response(PlateBendKernel.reference, angleX: 1, angleY: 0)
      let larger = PlateBendKernel.response(PlateBendKernel.weights(lengthScale: 0.56), angleX: 1, angleY: 0)
      let smaller = PlateBendKernel.response(PlateBendKernel.weights(lengthScale: 1.3), angleX: 1, angleY: 0)
      #expect(larger > reference && reference > smaller)
    }
  }
}
