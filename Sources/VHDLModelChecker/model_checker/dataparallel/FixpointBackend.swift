// FixpointBackend.swift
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

/// A reference to a set of nodes stored by a ``FixpointBackend``.
///
/// Sets stay on the backend (for example in GPU memory) until they are downloaded, so that only the final
/// answer needs to cross between devices.
typealias NodeSetHandle = Int

/// A device that computes sets of nodes of a ``CompactKripkeStructure``.
///
/// Every operation returns a new set. A set remains valid until it is released.
protocol FixpointBackend: Sendable {

    /// Load the structure that the sets refer to. This invalidates every earlier set.
    func load(structure: CompactKripkeStructure) async throws

    /// Store a set on the backend.
    func upload(_ set: BitSet) async throws -> NodeSetHandle

    /// Create a set that is either empty or contains every node.
    func constant(_ value: Bool) async throws -> NodeSetHandle

    /// The complement of a set.
    func not(_ set: NodeSetHandle) async throws -> NodeSetHandle

    /// The intersection of two sets.
    func and(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle

    /// The union of two sets.
    func or(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle

    /// The nodes whose successors all belong to `set`.
    func allNext(_ set: NodeSetHandle) async throws -> NodeSetHandle

    /// The nodes with a path to a node in `target` along which every node but the last is in `guarding`.
    ///
    /// This is `E [guarding U target]`.
    func existsUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle

    /// The nodes for which every path reaches a node in `target`, passing only through nodes in `guarding`
    /// before it.
    ///
    /// This is `A [guarding U target]`.
    func allUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle

    /// Copy a set from the backend.
    func download(_ set: NodeSetHandle) async throws -> BitSet

    /// Find which of the given nodes belong to a set.
    func contains(_ set: NodeSetHandle, nodes: [Int]) async throws -> [Bool]

    /// Release a set.
    func release(_ set: NodeSetHandle) async

}

/// Computes sets of nodes on the CPU.
///
/// The algorithms are the ones the GPU kernels run: operations that extend a set work on a frontier of
/// newly added nodes, one level at a time, and use a counter for each node to track its undecided
/// successors. This backend is the reference that the GPU backend is tested against.
actor CPUFixpointBackend: FixpointBackend {

    /// The loaded structure.
    private var structure: CompactKripkeStructure?

    /// The stored sets.
    private var sets: [NodeSetHandle: BitSet] = [:]

    /// The handle of the next set.
    private var nextHandle = 0

    /// Create a backend.
    init() {}

    /// Load the structure.
    func load(structure: CompactKripkeStructure) async throws {
        guard self.structure?.identifier != structure.identifier else {
            return
        }
        self.structure = structure
        self.sets.removeAll()
    }

    /// Store a set.
    func upload(_ set: BitSet) async throws -> NodeSetHandle {
        store(set)
    }

    /// Create a constant set.
    func constant(_ value: Bool) async throws -> NodeSetHandle {
        store(BitSet(count: try loaded().nodeCount, repeating: value))
    }

    /// Complement a set.
    func not(_ set: NodeSetHandle) async throws -> NodeSetHandle {
        store(try get(set).inverted())
    }

    /// Intersect two sets.
    func and(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle {
        store(try get(lhs) & get(rhs))
    }

    /// Unite two sets.
    func or(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle {
        store(try get(lhs) | get(rhs))
    }

    /// The nodes whose successors all belong to a set.
    func allNext(_ set: NodeSetHandle) async throws -> NodeSetHandle {
        let structure = try loaded()
        let operand = try get(set)
        var result = BitSet(count: structure.nodeCount)
        for node in 0..<structure.nodeCount {
            result[node] = structure.successors(of: node).allSatisfy { operand[Int($0)] }
        }
        return store(result)
    }

    /// `E [guarding U target]`.
    func existsUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle {
        let structure = try loaded()
        let guardSet = try get(guarding)
        var result = try get(target)
        var frontier = (0..<structure.nodeCount).filter { result[$0] }
        while !frontier.isEmpty {
            var next: [Int] = []
            for node in frontier {
                for source in structure.predecessors(of: node) {
                    let source = Int(source)
                    if !result[source] && guardSet[source] {
                        result[source] = true
                        next.append(source)
                    }
                }
            }
            frontier = next
        }
        return store(result)
    }

    /// `A [guarding U target]`.
    func allUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle {
        let structure = try loaded()
        let guardSet = try get(guarding)
        var result = try get(target)
        var remaining = (0..<structure.nodeCount).map { structure.outDegree(of: $0) }
        var frontier = (0..<structure.nodeCount).filter { result[$0] }
        while !frontier.isEmpty {
            var next: [Int] = []
            for node in frontier {
                for source in structure.predecessors(of: node) {
                    let source = Int(source)
                    guard guardSet[source] else {
                        continue
                    }
                    remaining[source] -= 1
                    // swiftlint:disable:next empty_count
                    if remaining[source] == 0 && !result[source] {
                        result[source] = true
                        next.append(source)
                    }
                }
            }
            frontier = next
        }
        return store(result)
    }

    /// Copy a set.
    func download(_ set: NodeSetHandle) async throws -> BitSet {
        try get(set)
    }

    /// Find which nodes belong to a set.
    func contains(_ set: NodeSetHandle, nodes: [Int]) async throws -> [Bool] {
        let set = try get(set)
        return nodes.map { set[$0] }
    }

    /// Release a set.
    func release(_ set: NodeSetHandle) async {
        sets[set] = nil
    }

    /// The loaded structure.
    private func loaded() throws -> CompactKripkeStructure {
        guard let structure else {
            throw DataParallelError.backend("No structure has been loaded.")
        }
        return structure
    }

    /// A stored set.
    private func get(_ handle: NodeSetHandle) throws -> BitSet {
        guard let set = sets[handle] else {
            throw DataParallelError.backend("Unknown set \(handle).")
        }
        return set
    }

    /// Store a set and return its handle.
    private func store(_ set: BitSet) -> NodeSetHandle {
        nextHandle += 1
        sets[nextHandle] = set
        return nextHandle
    }

}
