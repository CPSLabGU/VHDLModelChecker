// DataParallelEngine.swift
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

/// Checks normalised TCTL expressions by labelling every node of a structure with the subformulas it
/// satisfies.
///
/// The engine walks a ``FormulaPlan`` once. Each operation produces a set of nodes on the backend, and
/// every temporal operator is a fixpoint computed by the backend from level-synchronous frontier passes.
/// The same engine drives the CPU backend, which is the reference implementation, and the GPU backend.
struct DataParallelEngine<Backend: FixpointBackend> {

    /// The structure to check.
    let structure: CompactKripkeStructure

    /// The source of the nodes that satisfy language expressions.
    let leaves: any LeafTruthProvider

    /// The backend that computes sets of nodes.
    let backend: Backend

    /// The cost of leaving every node, for each kind of cost that requirements may constrain.
    var costs: [ConstraintSymbol: NodeCosts] = [:]

    /// Find the initial states that do not satisfy a plan.
    /// - Parameter plan: The plan to evaluate.
    /// - Returns: The initial states that violate the expression, which is empty when it holds.
    func failingInitialStates(_ plan: FormulaPlan) async throws -> [Int] {
        let result = try await evaluate(plan)
        let initial = structure.initialStates.map { Int($0) }
        let values = try await backend.contains(result, nodes: initial)
        await backend.release(result)
        return zip(initial, values).filter { !$0.1 }.map { $0.0 }
    }

    /// Find the nodes that satisfy a plan.
    /// - Parameter plan: The plan to evaluate.
    /// - Returns: The nodes that satisfy the whole expression.
    func satisfiedNodes(_ plan: FormulaPlan) async throws -> BitSet {
        let result = try await evaluate(plan)
        let set = try await backend.download(result)
        await backend.release(result)
        return set
    }

    // swiftlint:disable cyclomatic_complexity

    /// Evaluate every operation of a plan.
    /// - Returns: The set of nodes satisfying the whole expression. The caller must release it.
    private func evaluate(_ plan: FormulaPlan) async throws -> NodeSetHandle {
        try await backend.load(structure: structure)
        var reachable = ReachableNodes(structure: structure)
        if structure.hasDeadlock, let node = reachable.firstDeadlock() {
            throw DataParallelError.deadlock(node: node)
        }
        var lastUse = [Int](repeating: -1, count: plan.operations.count)
        for (index, operation) in plan.operations.enumerated() {
            for operand in operation.operands {
                lastUse[operand] = index
            }
        }
        var results: [NodeSetHandle?] = []
        results.reserveCapacity(plan.operations.count)
        do {
            for (index, operation) in plan.operations.enumerated() {
                results.append(try await evaluate(operation, results: results, reachable: &reachable))
                for operand in Set(operation.operands) where lastUse[operand] == index {
                    if operand != plan.root, let handle = results[operand] {
                        await backend.release(handle)
                        results[operand] = nil
                    }
                }
            }
        } catch {
            for handle in results.compactMap({ $0 }) {
                await backend.release(handle)
            }
            throw error
        }
        guard let root = results[plan.root] else {
            throw DataParallelError.backend("The plan produced no result.")
        }
        for (index, handle) in results.enumerated() where index != plan.root {
            if let handle {
                await backend.release(handle)
            }
        }
        return root
    }

    // swiftlint:disable function_body_length

    /// Evaluate one operation given the results of the earlier operations.
    private func evaluate(
        _ operation: PlanOperation,
        results: [NodeSetHandle?],
        reachable: inout ReachableNodes
    ) async throws -> NodeSetHandle {
        func operand(_ index: Int) throws -> NodeSetHandle {
            guard let handle = results[index] else {
                throw DataParallelError.backend("Operand \(index) was released too early.")
            }
            return handle
        }
        switch operation {
        case .constant(let value):
            return try await backend.constant(value)
        case .windowed(let windowed):
            return try await evaluate(windowed, results: results)
        case .leaf(let expression):
            let truth = try await leaves.truth(of: expression)
            if !truth.failed.isEmpty {
                guard (truth.failed & reachable.nodes()).isEmpty else {
                    throw DataParallelError.leaf(truth.error ?? .internalError)
                }
            }
            return try await backend.upload(truth.satisfied)
        case .not(let value):
            return try await backend.not(operand(value))
        case .and(let lhs, let rhs):
            return try await backend.and(operand(lhs), operand(rhs))
        case .or(let lhs, let rhs):
            return try await backend.or(operand(lhs), operand(rhs))
        case .implies(let lhs, let rhs):
            let negated = try await backend.not(operand(lhs))
            let result = try await backend.or(negated, operand(rhs))
            await backend.release(negated)
            return result
        case .equivalence(let lhs, let rhs):
            return try await equivalence(operand(lhs), operand(rhs))
        case .allNext(let value):
            return try await backend.allNext(operand(value))
        case .allGlobally(let value):
            let violating = try await backend.not(operand(value))
            let everything = try await backend.constant(true)
            let reaching = try await backend.existsUntil(guarding: everything, reaching: violating)
            let result = try await backend.not(reaching)
            for handle in [violating, everything, reaching] {
                await backend.release(handle)
            }
            return result
        case .allFinally(let value):
            let everything = try await backend.constant(true)
            let result = try await backend.allUntil(guarding: everything, reaching: operand(value))
            await backend.release(everything)
            return result
        case .allUntil(let lhs, let rhs):
            return try await backend.allUntil(guarding: operand(lhs), reaching: operand(rhs))
        case .allWeak(let lhs, let rhs):
            let notRhs = try await backend.not(operand(rhs))
            let notLhs = try await backend.not(operand(lhs))
            let target = try await backend.and(notLhs, notRhs)
            let reaching = try await backend.existsUntil(guarding: notRhs, reaching: target)
            let result = try await backend.not(reaching)
            for handle in [notRhs, notLhs, target, reaching] {
                await backend.release(handle)
            }
            return result
        }
    }

    // swiftlint:enable function_body_length cyclomatic_complexity

    /// The nodes on which two sets agree.
    private func equivalence(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle {
        let both = try await backend.and(lhs, rhs)
        let notLhs = try await backend.not(lhs)
        let notRhs = try await backend.not(rhs)
        let neither = try await backend.and(notLhs, notRhs)
        let result = try await backend.or(both, neither)
        for handle in [both, notLhs, notRhs, neither] {
            await backend.release(handle)
        }
        return result
    }

}

/// The nodes that can be reached from the initial states, computed only if it is needed.
struct ReachableNodes {

    /// The structure.
    private let structure: CompactKripkeStructure

    /// The nodes, once they have been computed.
    private var computed: BitSet?

    /// Create the lazily computed set.
    init(structure: CompactKripkeStructure) {
        self.structure = structure
    }

    /// The nodes that can be reached.
    mutating func nodes() -> BitSet {
        if let computed {
            return computed
        }
        let nodes = structure.reachableNodes()
        computed = nodes
        return nodes
    }

    /// A node that can be reached and has no successors.
    mutating func firstDeadlock() -> Int? {
        let reachable = nodes()
        return (0..<structure.nodeCount).first { reachable[$0] && structure.outDegree(of: $0) == 0 }
    }

}
