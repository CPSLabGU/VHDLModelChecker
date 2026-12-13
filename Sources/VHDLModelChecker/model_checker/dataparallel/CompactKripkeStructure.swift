// CompactKripkeStructure.swift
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
import VHDLKripkeStructureStorage

/// A Kripke structure stored as flat integer arrays in compressed sparse row form.
///
/// Nodes are the integers `0..<nodeCount`. Both the forward graph and the reverse graph are stored, so
/// that fixpoints can be propagated backwards from a frontier. The arrays use 64-bit offsets and 32-bit
/// node ids, which allows more than four billion edges and nearly four and a half billion nodes, and
/// matches the output of the GPU exploration of arrangements.
struct CompactKripkeStructure: Sendable {

    /// The number of nodes.
    let nodeCount: Int

    /// Identifies this structure, so that backends can skip loading a structure they already hold.
    let identifier = UUID()

    /// The index in `targets` of the first edge leaving each node.
    ///
    /// This has `nodeCount + 1` elements.
    let offsets: [UInt64]

    /// The destination of every edge, grouped by source node.
    let targets: [UInt32]

    /// The index in `sources` of the first edge entering each node.
    ///
    /// This has `nodeCount + 1` elements.
    let reverseOffsets: [UInt64]

    /// The source of every edge, grouped by destination node.
    let sources: [UInt32]

    /// The initial nodes.
    let initialStates: [UInt32]

    /// The number of edges.
    var edgeCount: Int {
        targets.count
    }

    /// Whether any node has no successors.
    var hasDeadlock: Bool {
        (0..<nodeCount).contains { offsets[$0] == offsets[$0 + 1] }
    }

    /// Create a structure from its forward edges.
    /// - Parameters:
    ///   - offsets: The index in `targets` of the first edge leaving each node, followed by the number of
    ///     edges.
    ///   - targets: The destination of every edge, grouped by source node.
    ///   - initialStates: The initial nodes.
    init(offsets: [UInt64], targets: [UInt32], initialStates: [UInt32]) {
        let nodeCount = offsets.count - 1
        var reverseOffsets = [UInt64](repeating: 0, count: nodeCount + 1)
        for target in targets {
            reverseOffsets[Int(target) + 1] += 1
        }
        for index in 0..<nodeCount {
            reverseOffsets[index + 1] += reverseOffsets[index]
        }
        var cursors = reverseOffsets
        var sources = [UInt32](repeating: 0, count: targets.count)
        for node in 0..<nodeCount {
            for edge in Int(offsets[node])..<Int(offsets[node + 1]) {
                let target = Int(targets[edge])
                sources[Int(cursors[target])] = UInt32(node)
                cursors[target] += 1
            }
        }
        self.nodeCount = nodeCount
        self.offsets = offsets
        self.targets = targets
        self.reverseOffsets = reverseOffsets
        self.sources = sources
        self.initialStates = initialStates
    }

    /// Create a structure from a Kripke structure iterator.
    /// - Parameters:
    ///   - structure: The structure to pack.
    ///   - nodeIndexes: The index of every node.
    init<T>(structure: KripkeStructureIterator<T>, nodeIndexes: [UUID: Int]) async throws
    where T: KripkeStructureStore {
        var adjacency = [[UInt32]](repeating: [], count: nodeIndexes.count)
        for (id, index) in nodeIndexes {
            let edges = try await structure.store.edges(node: id)
            var destinations: [UInt32] = []
            destinations.reserveCapacity(edges.count)
            for edge in edges {
                guard let targetID = try await structure.store.id(node: edge.target),
                    let targetIndex = nodeIndexes[targetID]
                else {
                    continue
                }
                destinations.append(UInt32(targetIndex))
            }
            adjacency[index] = destinations
        }
        var offsets = [UInt64](repeating: 0, count: adjacency.count + 1)
        for (index, edges) in adjacency.enumerated() {
            offsets[index + 1] = offsets[index] + UInt64(edges.count)
        }
        var cursor: StoreCursor?
        var initialStates: [UUID] = []
        repeat {
            let page = try await structure.store.initialNodes(after: cursor, limit: 1024)
            initialStates.append(contentsOf: page.items.map(\.id))
            cursor = page.nextCursor
        } while cursor != nil
        self.init(
            offsets: offsets,
            targets: adjacency.flatMap { $0 },
            initialStates: initialStates.compactMap { nodeIndexes[$0].map { UInt32($0) } }
                .sorted()
        )
    }

    /// The number of edges leaving a node.
    func outDegree(of node: Int) -> Int {
        Int(offsets[node + 1] - offsets[node])
    }

    /// The destinations of the edges leaving a node.
    func successors(of node: Int) -> ArraySlice<UInt32> {
        targets[Int(offsets[node])..<Int(offsets[node + 1])]
    }

    /// The sources of the edges entering a node.
    func predecessors(of node: Int) -> ArraySlice<UInt32> {
        sources[Int(reverseOffsets[node])..<Int(reverseOffsets[node + 1])]
    }

    /// The nodes that can be reached from the initial states.
    func reachableNodes() -> BitSet {
        var reached = BitSet(count: nodeCount)
        var frontier: [Int] = []
        for state in initialStates where !reached[Int(state)] {
            reached[Int(state)] = true
            frontier.append(Int(state))
        }
        while !frontier.isEmpty {
            var next: [Int] = []
            for node in frontier {
                for target in successors(of: node) where !reached[Int(target)] {
                    reached[Int(target)] = true
                    next.append(Int(target))
                }
            }
            frontier = next
        }
        return reached
    }

}
