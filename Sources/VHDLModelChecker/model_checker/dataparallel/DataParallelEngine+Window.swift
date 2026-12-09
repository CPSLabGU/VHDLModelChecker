// DataParallelEngine+Window.swift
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

// swiftlint:disable file_length

/// The layers of accumulated cost that a window is evaluated over.
///
/// All accumulated costs are whole multiples of `unit` granules, so a window is a finite sequence of
/// layers numbered by how many units of cost have been spent since the window opened. A node costs a whole
/// number of layers to leave.
struct WindowLayout {

    /// The most layers that are evaluated.
    ///
    /// Larger windows are left to the job-based checker.
    static let layerLimit = 100_000

    /// The first layer that is inside the window.
    let minLayer: Int

    /// The last layer that is inside the window, or `nil` if the window has no upper bound.
    let maxLayer: Int?

    /// The nodes that can be left for free.
    let zero: BitSet

    /// The nodes that cost a given positive number of layers to leave.
    let classes: [(cost: Int, nodes: BitSet)]

    /// The number of layers that have to be evaluated.
    var layerCount: Int {
        (maxLayer ?? minLayer) + 1
    }

    /// Create a layout.
    /// - Parameters:
    ///   - window: The window.
    ///   - costs: The cost of leaving every node.
    init(window: PlanWindow, costs: NodeCosts) throws {
        var unit = 0
        for cost in costs.costs where cost > 0 {
            unit = Self.greatestCommonDivisor(unit, Int(cost))
        }
        unit = max(unit, 1)
        let minUnits = NodeCosts.units(of: window.minimum, granularity: costs.granularity)
        minLayer = (minUnits + unit - 1) / unit
        if window.maximum == .max {
            maxLayer = nil
        } else {
            maxLayer = NodeCosts.units(of: window.maximum, granularity: costs.granularity) / unit
        }
        guard (maxLayer ?? minLayer) < Self.layerLimit else {
            throw DataParallelError.unsupported("The window has more than \(Self.layerLimit) layers.")
        }
        var zero = BitSet(count: costs.costs.count)
        var classes: [Int: BitSet] = [:]
        for (node, cost) in costs.costs.enumerated() {
            let layers = Int(cost) / unit
            if layers == 0 {
                zero[node] = true
            } else {
                classes[layers, default: BitSet(count: costs.costs.count)][node] = true
            }
        }
        self.zero = zero
        self.classes = classes.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// The greatest common divisor of two numbers.
    private static func greatestCommonDivisor(_ lhs: Int, _ rhs: Int) -> Int {
        var (lhs, rhs) = (lhs, rhs)
        while rhs != 0 {
            (lhs, rhs) = (rhs, lhs % rhs)
        }
        return lhs
    }

}

/// Remembers sets created while evaluating a layer so that they can be released together.
private final class HandleScope {

    /// The sets that have been created.
    private var handles: [NodeSetHandle] = []

    /// Track a set.
    func track(_ handle: NodeSetHandle) -> NodeSetHandle {
        handles.append(handle)
        return handle
    }

    /// Release every set that has been tracked.
    func releaseAll<Backend: FixpointBackend>(on backend: Backend) async {
        for handle in handles {
            await backend.release(handle)
        }
        handles.removeAll()
    }

}

/// The result of evaluating the successors of nodes in a layer inside a window.
struct LayerSuccessors {

    /// The nodes whose successors all satisfy the expression in the layer they reach.
    let satisfied: NodeSetHandle

    /// The nodes with a successor that does not satisfy the expression.
    let violated: NodeSetHandle

    /// The nodes whose successors all leave the window.
    let exits: NodeSetHandle

}

/// Evaluation of quantified expressions within a window of accumulated cost.
extension DataParallelEngine {

    /// The operand sets of a windowed operation that do not depend on the layer.
    private struct WindowInputs {

        /// The first operand.
        var first = 0

        /// The second operand, if there is one.
        var second = 0

        /// Sets derived from the operands that the formulas of the operation need.
        var derived: [NodeSetHandle] = []

    }

    /// Evaluate a quantified expression within a window of accumulated cost.
    ///
    /// The value of the expression is found for every node and accumulated cost in the window, starting
    /// from the last layer and working backwards. Within a layer, nodes that can be left for free form the
    /// only cycles, so a layer is a fixpoint over those nodes with the nodes that cost something taken
    /// from later layers. The answer is the value at the layer where the window opens.
    /// - Parameters:
    ///   - operation: The operation.
    ///   - results: The results of the earlier operations in the plan.
    /// - Returns: The nodes that satisfy the operation.
    func evaluate(_ operation: WindowedOperation, results: [NodeSetHandle?]) async throws -> NodeSetHandle {
        guard let nodeCosts = costs[operation.window.symbol] else {
            throw DataParallelError.unsupported("The structure has no costs for \(operation.window.symbol).")
        }
        let layout = try WindowLayout(window: operation.window, costs: nodeCosts)
        let scope = HandleScope()
        do {
            let result = try await evaluate(operation.kind, layout: layout, results: results, scope: scope)
            await scope.releaseAll(on: backend)
            return result
        } catch {
            await scope.releaseAll(on: backend)
            throw error
        }
    }

    // swiftlint:disable function_body_length cyclomatic_complexity

    /// Evaluate the layers of a window.
    private func evaluate(
        _ kind: WindowedOperation.Kind,
        layout: WindowLayout,
        results: [NodeSetHandle?],
        scope: HandleScope
    ) async throws -> NodeSetHandle {
        func operand(_ index: Int) throws -> NodeSetHandle {
            guard let handle = results[index] else {
                throw DataParallelError.backend("Operand \(index) was released too early.")
            }
            return handle
        }
        let zero = scope.track(try await backend.upload(layout.zero))
        var classes: [(cost: Int, mask: NodeSetHandle)] = []
        for (cost, nodes) in layout.classes {
            classes.append((cost, scope.track(try await backend.upload(nodes))))
        }
        // The operands, and the sets derived from them, that are the same in every layer.
        var inputs = WindowInputs()
        switch kind {
        case .next(let value):
            inputs.first = try operand(value)
            inputs.derived = [scope.track(try await backend.allNext(inputs.first))]
        case .globally(let value):
            inputs.first = try operand(value)
            inputs.derived = [scope.track(try await backend.not(inputs.first))]
        case .finally(let value):
            inputs.first = try operand(value)
        case .until(let lhs, let rhs):
            inputs.first = try operand(lhs)
            inputs.second = try operand(rhs)
            inputs.derived = [scope.track(try await backend.and(inputs.first, zero))]
        case .weak(let lhs, let rhs):
            inputs.first = try operand(lhs)
            inputs.second = try operand(rhs)
            let notLhs = scope.track(try await backend.not(inputs.first))
            let notRhs = scope.track(try await backend.not(inputs.second))
            inputs.derived = [
                scope.track(try await backend.and(notLhs, notRhs)),
                scope.track(try await backend.and(notRhs, zero)),
                scope.track(try await backend.and(notRhs, inputs.first)),
            ]
        }
        // The layers that have been computed.
        var layers: [Int: NodeSetHandle] = [:]
        // The value of the expression once the window has opened, when the window never closes.
        var open: NodeSetHandle?
        if layout.maxLayer == nil {
            open = scope.track(try await unboundedValue(kind, inputs: inputs, scope: scope))
        }
        let top = layout.maxLayer ?? layout.minLayer - 1
        let reach = classes.map(\.cost).filter { $0 <= (layout.maxLayer ?? Int.max) }.max() ?? 0
        if top >= 0 {
            for layer in stride(from: top, through: 0, by: -1) {
                let layerScope = HandleScope()
                // The nodes whose successors all satisfy the expression in the layer that leaving them
                // reaches (`satisfied`), those with a successor that does not (`violated`), and those
                // whose successors all leave the window (`exits`).
                var satisfied: NodeSetHandle?
                var violated: NodeSetHandle?
                var exits: NodeSetHandle?
                for (cost, mask) in classes {
                    if let last = layout.maxLayer, layer + cost > last {
                        exits = try await combine(exits, mask, on: layerScope)
                        continue
                    }
                    let reached = layer + cost >= layout.minLayer && open != nil ? open : layers[layer + cost]
                    guard let reached else {
                        throw DataParallelError.backend("Layer \(layer + cost) has not been computed.")
                    }
                    let next = layerScope.track(try await backend.allNext(reached))
                    let notNext = layerScope.track(try await backend.not(next))
                    satisfied = try await combine(
                        satisfied,
                        layerScope.track(try await backend.and(mask, next)),
                        on: layerScope
                    )
                    violated = try await combine(
                        violated,
                        layerScope.track(try await backend.and(mask, notNext)),
                        on: layerScope
                    )
                }
                let empty = layerScope.track(try await backend.constant(false))
                let value: NodeSetHandle
                if layer < layout.minLayer {
                    let seeds = try await backend.or(violated ?? empty, exits ?? empty)
                    let bad = try await backend.existsUntil(guarding: zero, reaching: seeds)
                    value = try await backend.not(bad)
                    await backend.release(seeds)
                    await backend.release(bad)
                } else {
                    value = try await inWindow(
                        kind,
                        inputs: inputs,
                        zero: zero,
                        sets: LayerSuccessors(
                            satisfied: satisfied ?? empty,
                            violated: violated ?? empty,
                            exits: exits ?? empty
                        ),
                        scope: layerScope
                    )
                }
                await layerScope.releaseAll(on: backend)
                layers[layer] = value
                for stale in layers.keys where stale > layer + reach {
                    if let handle = layers.removeValue(forKey: stale) {
                        await backend.release(handle)
                    }
                }
            }
        }
        let start: NodeSetHandle
        if let first = layers[0] {
            start = first
            layers[0] = nil
        } else if let open {
            start = try await backend.or(open, open)
        } else {
            throw DataParallelError.backend("The window has no layers.")
        }
        for handle in layers.values {
            await backend.release(handle)
        }
        return start
    }

    /// The nodes that satisfy a quantified expression in a layer inside the window.
    /// - Parameters:
    ///   - kind: The kind of expression.
    ///   - inputs: The operands of the expression.
    ///   - zero: The nodes that can be left for free.
    ///   - sets: The nodes whose successors all satisfy the expression in the layer they reach, the nodes
    ///     with a successor that does not, and the nodes whose successors all leave the window.
    ///   - scope: Where to track temporary sets.
    private func inWindow(
        _ kind: WindowedOperation.Kind,
        inputs: WindowInputs,
        zero: NodeSetHandle,
        sets: LayerSuccessors,
        scope: HandleScope
    ) async throws -> NodeSetHandle {
        switch kind {
        case .next:
            // A node with no successor in the window violates the expression.
            let stays = scope.track(try await backend.not(sets.exits))
            return try await backend.and(stays, inputs.derived[0])
        case .globally:
            let seeds = scope.track(try await backend.or(inputs.derived[0], sets.violated))
            let bad = scope.track(try await backend.existsUntil(guarding: zero, reaching: seeds))
            return try await backend.not(bad)
        case .finally:
            let seeds = scope.track(try await backend.or(inputs.first, sets.satisfied))
            return try await backend.allUntil(guarding: zero, reaching: seeds)
        case .until:
            let progress = scope.track(try await backend.and(inputs.first, sets.satisfied))
            let seeds = scope.track(try await backend.or(inputs.second, progress))
            return try await backend.allUntil(guarding: inputs.derived[0], reaching: seeds)
        case .weak:
            // derived: neither operand, not the second operand and free, the first but not the second.
            let progress = scope.track(try await backend.and(inputs.derived[2], sets.violated))
            let seeds = scope.track(try await backend.or(inputs.derived[0], progress))
            let bad = scope.track(try await backend.existsUntil(guarding: inputs.derived[1], reaching: seeds))
            return try await backend.not(bad)
        }
    }

    /// The nodes that satisfy a quantified expression with no upper bound on the cost.
    ///
    /// Every successor is inside the window, so the value does not depend on the layer and the expression
    /// is the unconstrained one. Costs only matter before the window opens.
    private func unboundedValue(
        _ kind: WindowedOperation.Kind,
        inputs: WindowInputs,
        scope: HandleScope
    ) async throws -> NodeSetHandle {
        let all = scope.track(try await backend.constant(true))
        switch kind {
        case .next:
            return try await backend.or(inputs.derived[0], inputs.derived[0])
        case .globally:
            let bad = scope.track(try await backend.existsUntil(guarding: all, reaching: inputs.derived[0]))
            return try await backend.not(bad)
        case .finally:
            return try await backend.allUntil(guarding: all, reaching: inputs.first)
        case .until:
            return try await backend.allUntil(guarding: inputs.first, reaching: inputs.second)
        case .weak:
            let notRhs = scope.track(try await backend.not(inputs.second))
            let bad = scope.track(
                try await backend.existsUntil(guarding: notRhs, reaching: inputs.derived[0])
            )
            return try await backend.not(bad)
        }
    }

    // swiftlint:enable function_body_length cyclomatic_complexity

    /// Add a set to an optional union of sets.
    private func combine(
        _ union: NodeSetHandle?,
        _ set: NodeSetHandle,
        on scope: HandleScope
    ) async throws -> NodeSetHandle {
        guard let union else {
            return set
        }
        return scope.track(try await backend.or(union, set))
    }

}

// swiftlint:enable file_length
