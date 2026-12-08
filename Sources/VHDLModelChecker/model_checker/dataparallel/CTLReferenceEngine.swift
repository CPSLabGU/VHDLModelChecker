// CTLReferenceEngine.swift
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
import TCTLParser
import VHDLKripkeStructures

/// The set of nodes satisfying a language expression.
struct LeafTruth: Sendable {

    /// The nodes that satisfy the expression.
    var satisfied: BitSet

    /// The nodes for which evaluating the expression raises an unrecoverable error.
    var failed: BitSet

    /// The error raised for the nodes in `failed`.
    var error: UnrecoverableError?

}

/// A source of the nodes that satisfy language expressions.
protocol LeafTruthProvider: Sendable {

    /// Find the nodes that satisfy an expression.
    /// - Parameter expression: The expression to evaluate on every node.
    /// - Returns: The nodes that satisfy the expression, and the nodes for which it cannot be evaluated.
    func truth(of expression: LanguageExpression) throws -> LeafTruth

}

/// Evaluates language expressions on every node using the CPU implementation of the checker.
struct NodeLeafTruth: LeafTruthProvider {

    /// The nodes, indexed by node index.
    let nodes: [Node]

    /// Create a provider from nodes that are already indexed.
    /// - Parameter nodes: The nodes, indexed by node index.
    init(nodes: [Node]) {
        self.nodes = nodes
    }

    /// Create a provider.
    /// - Parameters:
    ///   - structure: The structure containing the nodes.
    ///   - nodeIndexes: The index of every node.
    init(structure: KripkeStructureIterator, nodeIndexes: [UUID: Int]) {
        var nodes = [Node?](repeating: nil, count: nodeIndexes.count)
        for (id, index) in nodeIndexes {
            nodes[index] = structure.nodes[id]
        }
        self.nodes = nodes.compactMap { $0 }
    }

    /// Evaluate an expression on every node.
    func truth(of expression: LanguageExpression) throws -> LeafTruth {
        var truth = LeafTruth(
            satisfied: BitSet(count: nodes.count),
            failed: BitSet(count: nodes.count),
            error: nil
        )
        for (index, node) in nodes.enumerated() {
            do {
                try expression.verify(node: node)
                truth.satisfied[index] = true
            } catch is VerificationError {
                continue
            } catch let error as UnrecoverableError {
                truth.failed[index] = true
                truth.error = truth.error ?? error
            }
        }
        return truth
    }

}

/// An error raised while checking a structure with the data-parallel engine.
enum DataParallelError: Error {

    /// A node that can be reached has no successors.
    case deadlock(node: Int)

    /// A language expression could not be evaluated on a node that can be reached.
    case leaf(UnrecoverableError)

}

/// Checks normalised TCTL expressions by labelling every node of a structure with the subformulas it
/// satisfies.
///
/// Every operator is built from two propagation primitives that work on frontiers of nodes and flat
/// arrays: reachability along the reverse graph, and propagation through a counter of the successors that
/// are still undecided. This is the reference implementation of the GPU engine. The GPU kernels run the
/// same level-synchronous passes and this implementation is used to test them.
struct CTLReferenceEngine {

    /// The structure to check.
    let structure: CompactKripkeStructure

    /// The source of the nodes that satisfy language expressions.
    let leaves: any LeafTruthProvider

    /// Find the nodes that satisfy a plan.
    /// - Parameter plan: The plan to evaluate.
    /// - Returns: The nodes that satisfy the whole expression.
    func satisfiedNodes(_ plan: FormulaPlan) throws -> BitSet {
        let reachable = structure.reachableNodes()
        for node in 0..<structure.nodeCount where reachable[node] && structure.outDegree(of: node) == 0 {
            throw DataParallelError.deadlock(node: node)
        }
        var results: [BitSet] = []
        results.reserveCapacity(plan.operations.count)
        for operation in plan.operations {
            results.append(try evaluate(operation, results: results, reachable: reachable))
        }
        return results[plan.root]
    }

    /// Find the initial states that do not satisfy a plan.
    /// - Parameter plan: The plan to evaluate.
    /// - Returns: The initial states that violate the expression, which is empty when it holds.
    func failingInitialStates(_ plan: FormulaPlan) throws -> [Int] {
        let satisfied = try satisfiedNodes(plan)
        return structure.initialStates.map { Int($0) }.filter { !satisfied[$0] }
    }

    /// Evaluate one operation given the results of the earlier operations.
    private func evaluate(
        _ operation: PlanOperation,
        results: [BitSet],
        reachable: BitSet
    ) throws -> BitSet {
        let all = BitSet(count: structure.nodeCount, repeating: true)
        switch operation {
        case .leaf(let expression):
            let truth = try leaves.truth(of: expression)
            guard (truth.failed & reachable).isEmpty else {
                throw DataParallelError.leaf(truth.error ?? .internalError)
            }
            return truth.satisfied
        case .not(let operand):
            return results[operand].inverted()
        case .and(let lhs, let rhs):
            return results[lhs] & results[rhs]
        case .or(let lhs, let rhs):
            return results[lhs] | results[rhs]
        case .implies(let lhs, let rhs):
            return results[lhs].inverted() | results[rhs]
        case .equivalence(let lhs, let rhs):
            return (results[lhs] & results[rhs]) | (results[lhs].inverted() & results[rhs].inverted())
        case .allNext(let operand):
            return allNext(results[operand])
        case .allGlobally(let operand):
            return existsUntil(guarding: all, reaching: results[operand].inverted()).inverted()
        case .allFinally(let operand):
            return allUntil(guarding: all, reaching: results[operand])
        case .allUntil(let lhs, let rhs):
            return allUntil(guarding: results[lhs], reaching: results[rhs])
        case .allWeak(let lhs, let rhs):
            let notRhs = results[rhs].inverted()
            return existsUntil(guarding: notRhs, reaching: results[lhs].inverted() & notRhs).inverted()
        }
    }

    /// The nodes whose successors all satisfy `operand`.
    private func allNext(_ operand: BitSet) -> BitSet {
        var result = BitSet(count: structure.nodeCount)
        for node in 0..<structure.nodeCount {
            result[node] = structure.successors(of: node).allSatisfy { operand[Int($0)] }
        }
        return result
    }

    /// The nodes with a path to a node in `target` along which every node but the last is in `guarding`.
    ///
    /// This is `E [guarding U target]`, computed by propagating backwards from `target` one frontier at a
    /// time.
    private func existsUntil(guarding: BitSet, reaching target: BitSet) -> BitSet {
        var result = target
        var frontier = (0..<structure.nodeCount).filter { target[$0] }
        while !frontier.isEmpty {
            var next: [Int] = []
            for node in frontier {
                for source in structure.predecessors(of: node) {
                    let source = Int(source)
                    if !result[source] && guarding[source] {
                        result[source] = true
                        next.append(source)
                    }
                }
            }
            frontier = next
        }
        return result
    }

    /// The nodes for which every path reaches a node in `target`, passing only through nodes in
    /// `guarding` before it.
    ///
    /// This is `A [guarding U target]`. A node joins the result when all of its successors have, which is
    /// tracked with a counter of the successors that have not joined yet.
    private func allUntil(guarding: BitSet, reaching target: BitSet) -> BitSet {
        var result = target
        var remaining = (0..<structure.nodeCount).map { structure.outDegree(of: $0) }
        var frontier = (0..<structure.nodeCount).filter { target[$0] }
        while !frontier.isEmpty {
            var next: [Int] = []
            for node in frontier {
                for source in structure.predecessors(of: node) {
                    let source = Int(source)
                    guard !result[source], guarding[source] else {
                        continue
                    }
                    remaining[source] -= 1
                    // swiftlint:disable:next empty_count
                    if remaining[source] == 0 {
                        result[source] = true
                        next.append(source)
                    }
                }
            }
            frontier = next
        }
        return result
    }

}
