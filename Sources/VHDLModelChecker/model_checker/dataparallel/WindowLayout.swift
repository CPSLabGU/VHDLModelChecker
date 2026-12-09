// WindowLayout.swift
// VHDLModelChecker
//
// Created by Morgan McColl.
// Copyright © 2024 Morgan McColl. All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//
// 1. Redistributions of source code must retain the above copyright
//    notice, this list of conditions and the following disclaimer.
//
// 2. Redistributions in binary form must reproduce the above
//    copyright notice, this list of conditions and the following
//    disclaimer in the documentation and/or other materials
//    provided with the distribution.
//
// 3. All advertising materials mentioning features or use of this
//    software must display the following acknowledgement:
//
//    This product includes software developed by Morgan McColl.
//
// 4. Neither the name of the author nor the names of contributors
//    may be used to endorse or promote products derived from this
//    software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
// "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
// LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
// A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER
// OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
// PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
// PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
// LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
// NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// -----------------------------------------------------------------------
// This program is free software; you can redistribute it and/or
// modify it under the above terms or under the terms of the GNU
// General Public License as published by the Free Software Foundation;
// either version 2 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program; if not, see http://www.gnu.org/licenses/
// or write to the Free Software Foundation, Inc., 51 Franklin Street,
// Fifth Floor, Boston, MA  02110-1301, USA.

import Foundation

/// The layers of one kind of accumulated cost that a window covers.
///
/// Layers are numbered by how many units of cost have been spent since the window opened. When the window
/// has no upper bound, every layer from `minLayer` onwards behaves the same, so they are merged into one.
struct WindowDimension: Sendable {

    /// The first layer that is inside the window.
    let minLayer: Int

    /// The last layer that is inside the window, or `nil` if the window has no upper bound.
    let maxLayer: Int?

    /// The last layer that is distinguished.
    var lastLayer: Int {
        maxLayer ?? minLayer
    }

    /// The number of layers that are distinguished.
    var layerCount: Int {
        lastLayer + 1
    }

}

/// The layers of accumulated cost that a window is evaluated over.
///
/// A window constrains one or more kinds of cost. In each, all accumulated costs are whole multiples of a
/// unit, so the window is a finite grid of layers. A node costs a whole number of layers to leave in each
/// dimension.
struct WindowLayout: Sendable {

    /// The result of leaving a node from a layer.
    enum Step: Equatable, Sendable {

        /// Every successor is above the window.
        case exit

        /// The successors are in the same layer.
        case stay

        /// The successors are in a different layer, identified by its index.
        case layer(Int)

    }

    /// The most layers that are evaluated.
    ///
    /// Larger windows are left to the job-based checker.
    static let layerLimit = 100_000

    /// The dimensions of the grid, in the order of the constrained costs.
    let dimensions: [WindowDimension]

    /// The nodes grouped by the number of layers it costs to leave them in each dimension.
    let classes: [(layers: [Int], nodes: BitSet)]

    /// The number of layers between neighbouring layers in each dimension, in the layer index.
    let strides: [Int]

    /// The number of layers that have to be evaluated.
    var layerCount: Int {
        guard let stride = strides.first, let dimension = dimensions.first else {
            return 1
        }
        return stride * dimension.layerCount
    }

    /// Create a layout.
    /// - Parameters:
    ///   - window: The window.
    ///   - costs: The cost of leaving every node, for every kind of cost.
    init(window: PlanWindow, costs: [ConstraintSymbol: NodeCosts]) throws {
        var dimensions: [WindowDimension] = []
        var nodeLayers: [[Int]] = []
        for bound in window.bounds {
            guard let nodeCosts = costs[bound.symbol] else {
                throw DataParallelError.unsupported("The structure has no costs for \(bound.symbol).")
            }
            var unit = 0
            for cost in nodeCosts.costs where cost > 0 {
                unit = Self.greatestCommonDivisor(unit, Int(cost))
            }
            unit = max(unit, 1)
            let minimum = NodeCosts.units(of: bound.minimum, granularity: nodeCosts.granularity)
            let maximum =
                bound.maximum == .max
                ? nil : NodeCosts.units(of: bound.maximum, granularity: nodeCosts.granularity) / unit
            let dimension = WindowDimension(minLayer: (minimum + unit - 1) / unit, maxLayer: maximum)
            guard dimension.lastLayer < Self.layerLimit else {
                throw DataParallelError.unsupported("The window has more than \(Self.layerLimit) layers.")
            }
            dimensions.append(dimension)
            nodeLayers.append(nodeCosts.costs.map { Int($0) / unit })
        }
        var strides = [Int](repeating: 1, count: dimensions.count)
        for index in stride(from: dimensions.count - 2, through: 0, by: -1) {
            let (product, overflow) = strides[index + 1]
                .multipliedReportingOverflow(
                    by: dimensions[index + 1].layerCount
                )
            guard !overflow, product <= Self.layerLimit else {
                throw DataParallelError.unsupported("The window has more than \(Self.layerLimit) layers.")
            }
            strides[index] = product
        }
        if let first = strides.first, let dimension = dimensions.first {
            guard first * dimension.layerCount <= Self.layerLimit else {
                throw DataParallelError.unsupported("The window has more than \(Self.layerLimit) layers.")
            }
        }
        let nodeCount = nodeLayers.first?.count ?? 0
        var groups: [[Int]: BitSet] = [:]
        for node in 0..<nodeCount {
            let key = nodeLayers.map { $0[node] }
            groups[key, default: BitSet(count: nodeCount)][node] = true
        }
        self.dimensions = dimensions
        self.strides = strides
        self.classes = groups.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map { ($0.key, $0.value) }
    }

    /// The greatest common divisor of two numbers.
    private static func greatestCommonDivisor(_ lhs: Int, _ rhs: Int) -> Int {
        var (lhs, rhs) = (lhs, rhs)
        while rhs != 0 {
            (lhs, rhs) = (rhs, lhs % rhs)
        }
        return lhs
    }

    /// The layer at an index.
    /// - Parameter index: The index of the layer.
    /// - Returns: The layer, as a number of units spent in each dimension.
    func layer(at index: Int) -> [Int] {
        dimensions.indices.map { (index / strides[$0]) % dimensions[$0].layerCount }
    }

    /// Whether a layer is before the window opens.
    /// - Parameter layer: The layer.
    /// - Returns: Whether any kind of cost has not reached the minimum of the window.
    func isBelowWindow(_ layer: [Int]) -> Bool {
        zip(layer, dimensions).contains { $0 < $1.minLayer }
    }

    /// Leave a node.
    /// - Parameters:
    ///   - layer: The layer that the node is left from.
    ///   - costs: The number of layers it costs to leave the node in each dimension.
    /// - Returns: Where the successors of the node are.
    func step(from layer: [Int], costing costs: [Int]) -> Step {
        var next = layer
        for index in dimensions.indices {
            let target = layer[index] + costs[index]
            if let maximum = dimensions[index].maxLayer {
                guard target <= maximum else {
                    return .exit
                }
                next[index] = target
            } else {
                next[index] = min(target, dimensions[index].lastLayer)
            }
        }
        guard next != layer else {
            return .stay
        }
        return .layer(zip(next, strides).reduce(0) { $0 + $1.0 * $1.1 })
    }

}
