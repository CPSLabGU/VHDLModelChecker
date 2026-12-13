// LeafTruth.swift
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
import VHDLKripkeStructureStorage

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
    func truth(of expression: LanguageExpression) async throws -> LeafTruth

}

/// Evaluates language expressions on every node using the CPU implementation of the checker.
struct NodeLeafTruth: LeafTruthProvider {

    /// The truth of an expression on the nodes of some of the words of a set.
    private struct LeafChunk: Sendable {

        /// The first word of the chunk.
        let first: Int

        /// The words of the nodes that satisfy the expression.
        let satisfied: [UInt64]

        /// The words of the nodes on which the expression raises an error.
        let failed: [UInt64]

        /// The first error raised.
        let error: UnrecoverableError?

    }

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
    init<T>(structure: KripkeStructureIterator<T>, nodeIndexes: [UUID: Int]) async throws
    where T: KripkeStructureStore {
        var nodes: [Node?] = Array(repeating: nil, count: nodeIndexes.count)
        for (id, index) in nodeIndexes {
            nodes[index] = try await structure.store.node(id: id)
        }
        self.nodes = nodes.compactMap { $0 }
    }

    /// Evaluate an expression on the nodes of a range of words.
    private static func evaluate(
        _ expression: LanguageExpression,
        on nodes: [Node],
        words: Range<Int>
    ) -> LeafChunk {
        var satisfied = [UInt64](repeating: 0, count: words.count)
        var failed = [UInt64](repeating: 0, count: words.count)
        var firstError: UnrecoverableError?
        for word in words {
            let start = word * 64
            for index in start..<min(start + 64, nodes.count) {
                let bit = UInt64(1) << UInt64(index - start)
                do {
                    try expression.verify(node: nodes[index])
                    satisfied[word - words.lowerBound] |= bit
                } catch is VerificationError {
                    continue
                } catch let error as UnrecoverableError {
                    failed[word - words.lowerBound] |= bit
                    firstError = firstError ?? error
                } catch {
                    failed[word - words.lowerBound] |= bit
                    firstError = firstError ?? .internalError
                }
            }
        }
        return LeafChunk(first: words.lowerBound, satisfied: satisfied, failed: failed, error: firstError)
    }

    /// Join the chunks, which must be in order, into the truth of an expression.
    private static func combine(_ chunks: [LeafChunk], nodeCount: Int) -> LeafTruth {
        var satisfied: [UInt64] = []
        var failed: [UInt64] = []
        var error: UnrecoverableError?
        for chunk in chunks {
            satisfied.append(contentsOf: chunk.satisfied)
            failed.append(contentsOf: chunk.failed)
            error = error ?? chunk.error
        }
        return LeafTruth(
            satisfied: BitSet(count: nodeCount, words: satisfied),
            failed: BitSet(count: nodeCount, words: failed),
            error: error
        )
    }

    /// Evaluate an expression on every node, spreading the nodes over the available cores.
    func truth(of expression: LanguageExpression) async throws -> LeafTruth {
        let wordCount = (nodes.count + 63) / 64
        let wordsPerTask = 1 << 10
        guard wordCount > wordsPerTask else {
            return evaluate(expression)
        }
        let nodes = self.nodes
        let chunks = await withTaskGroup(of: LeafChunk.self) { group in
            for first in stride(from: 0, to: wordCount, by: wordsPerTask) {
                group.addTask {
                    Self.evaluate(expression, on: nodes, words: first..<min(first + wordsPerTask, wordCount))
                }
            }
            var chunks: [LeafChunk] = []
            for await chunk in group {
                chunks.append(chunk)
            }
            return chunks
        }
        return Self.combine(chunks.sorted { $0.first < $1.first }, nodeCount: nodes.count)
    }

    /// Evaluate an expression on every node without suspending.
    func evaluate(_ expression: LanguageExpression) -> LeafTruth {
        let wordCount = (nodes.count + 63) / 64
        let chunk = Self.evaluate(expression, on: nodes, words: 0..<wordCount)
        return Self.combine([chunk], nodeCount: nodes.count)
    }

}

/// Evaluates language expressions on every node with a compiled ``LeafProgram`` running on a
/// ``LeafKernel``.
///
/// Expressions that cannot be compiled, and nodes for which a program cannot decide the result (which
/// includes every node on which the CPU evaluation would raise an error), are evaluated by `fallback`.
struct LeafTableTruth: LeafTruthProvider {

    /// The packed nodes.
    ///
    /// These must already have been loaded into `kernel`.
    let table: LeafNodeTable

    /// The kernel that runs the programs.
    let kernel: any LeafKernel

    /// The provider used for anything the kernel cannot decide.
    let fallback: (any LeafTruthProvider)?

    /// Evaluate an expression on every node.
    func truth(of expression: LanguageExpression) async throws -> LeafTruth {
        let nodeCount = table.nodeIndexes.count
        guard let program = LeafProgramCompiler(table: table).compile(expression) else {
            return try await fallbackTruth(of: expression)
        }
        let bits = try await kernel.runAll(program: program, nodeCount: nodeCount)
        if bits.deferred {
            return try await fallbackTruth(of: expression)
        }
        return LeafTruth(
            satisfied: BitSet(count: nodeCount, words: bits.satisfied),
            failed: BitSet(count: nodeCount),
            error: nil
        )
    }

    /// Evaluate an expression with the fallback provider.
    private func fallbackTruth(of expression: LanguageExpression) async throws -> LeafTruth {
        guard let fallback else {
            throw DataParallelError.leaf(.notSupported)
        }
        return try await fallback.truth(of: expression)
    }

}

/// An error raised while checking a structure with the data-parallel engine.
enum DataParallelError: Error {

    /// A node that can be reached has no successors.
    case deadlock(node: Int)

    /// A language expression could not be evaluated on a node that can be reached.
    case leaf(UnrecoverableError)

    /// The backend failed to run.
    case backend(String)

    /// The requirement uses a feature that the engine cannot evaluate for this structure.
    case unsupported(String)

}
