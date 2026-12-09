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

    /// The nodes that are left for free, whose successors are in the same layer.
    let stay: NodeSetHandle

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
    /// The value of the expression is found for every node in every layer of the window, starting from
    /// the last layer and working backwards. Within a layer, the nodes that are left without moving to
    /// another layer form the only cycles, so a layer is a fixpoint over those nodes with the other nodes
    /// taken from later layers. The answer is the value at the first layer, before any cost is spent.
    /// - Parameters:
    ///   - operation: The operation.
    ///   - results: The results of the earlier operations in the plan.
    /// - Returns: The nodes that satisfy the operation.
    func evaluate(_ operation: WindowedOperation, results: [NodeSetHandle?]) async throws -> NodeSetHandle {
        let layout = try WindowLayout(window: operation.window, costs: costs)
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
        var classes: [(layers: [Int], mask: NodeSetHandle)] = []
        for (layers, nodes) in layout.classes {
            classes.append((layers, scope.track(try await backend.upload(nodes))))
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
        case .weak(let lhs, let rhs):
            inputs.first = try operand(lhs)
            inputs.second = try operand(rhs)
            let notLhs = scope.track(try await backend.not(inputs.first))
            let notRhs = scope.track(try await backend.not(inputs.second))
            inputs.derived = [
                scope.track(try await backend.and(notLhs, notRhs)),
                notRhs,
                scope.track(try await backend.and(notRhs, inputs.first)),
            ]
        }
        // Rows are the layers that share a position in the first dimension. A row is no longer needed once
        // no remaining layer can leave a node into it.
        let rowSize = layout.strides.first ?? 1
        let reach = classes.map { $0.layers.first ?? 0 }.max() ?? 0
        let merged = layout.dimensions.first?.maxLayer == nil
        let last = layout.dimensions.first?.lastLayer ?? 0
        var layers: [Int: NodeSetHandle] = [:]
        for index in stride(from: layout.layerCount - 1, through: 0, by: -1) {
            let position = layout.layer(at: index)
            let layerScope = HandleScope()
            // The nodes that are left for free (`stay`), the nodes whose successors all satisfy the
            // expression in the layer that leaving them reaches (`satisfied`), those with a successor that
            // does not (`violated`), and those whose successors all leave the window (`exits`).
            var stay: NodeSetHandle?
            var satisfied: NodeSetHandle?
            var violated: NodeSetHandle?
            var exits: NodeSetHandle?
            for (costs, mask) in classes {
                switch layout.step(from: position, costing: costs) {
                case .exit:
                    exits = try await combine(exits, mask, on: layerScope)
                case .stay:
                    stay = try await combine(stay, mask, on: layerScope)
                case .layer(let reachedIndex):
                    guard let reached = layers[reachedIndex] else {
                        throw DataParallelError.backend("Layer \(reachedIndex) has not been computed.")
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
            }
            let empty = layerScope.track(try await backend.constant(false))
            let sets = LayerSuccessors(
                stay: stay ?? empty,
                satisfied: satisfied ?? empty,
                violated: violated ?? empty,
                exits: exits ?? empty
            )
            let value: NodeSetHandle
            if layout.isBelowWindow(position) {
                // Before the window opens nodes are passed through, and a path that jumps over the window
                // fails.
                let seeds = layerScope.track(try await backend.or(sets.violated, sets.exits))
                let bad = layerScope.track(
                    try await backend.existsUntil(guarding: sets.stay, reaching: seeds)
                )
                value = try await backend.not(bad)
            } else {
                value = try await inWindow(kind, inputs: inputs, sets: sets, scope: layerScope)
            }
            await layerScope.releaseAll(on: backend)
            layers[index] = value
            if index.isMultiple(of: rowSize) {
                let row = index / rowSize
                let stale = row + reach
                if row > 0, stale <= last, !(merged && stale == last) {
                    for key in stale * rowSize..<(stale + 1) * rowSize {
                        if let handle = layers.removeValue(forKey: key) {
                            await backend.release(handle)
                        }
                    }
                }
            }
        }
        guard let start = layers.removeValue(forKey: 0) else {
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
    ///   - sets: The nodes of the layer that are left for free, whose successors all satisfy the
    ///     expression in the layer they reach, with a successor that does not, and whose successors all
    ///     leave the window.
    ///   - scope: Where to track temporary sets.
    private func inWindow(
        _ kind: WindowedOperation.Kind,
        inputs: WindowInputs,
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
            let bad = scope.track(try await backend.existsUntil(guarding: sets.stay, reaching: seeds))
            return try await backend.not(bad)
        case .finally:
            let seeds = scope.track(try await backend.or(inputs.first, sets.satisfied))
            return try await backend.allUntil(guarding: sets.stay, reaching: seeds)
        case .until:
            let guarded = scope.track(try await backend.and(inputs.first, sets.stay))
            let progress = scope.track(try await backend.and(inputs.first, sets.satisfied))
            let seeds = scope.track(try await backend.or(inputs.second, progress))
            return try await backend.allUntil(guarding: guarded, reaching: seeds)
        case .weak:
            // derived: neither operand, not the second operand, the first but not the second.
            let guarded = scope.track(try await backend.and(inputs.derived[1], sets.stay))
            let progress = scope.track(try await backend.and(inputs.derived[2], sets.violated))
            let seeds = scope.track(try await backend.or(inputs.derived[0], progress))
            let bad = scope.track(try await backend.existsUntil(guarding: guarded, reaching: seeds))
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
