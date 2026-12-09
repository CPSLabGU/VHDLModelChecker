// MetalFixpointBackend.swift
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

#if canImport(Metal)
import Foundation
import Metal

// swiftlint:disable file_length type_body_length

/// Computes sets of nodes on the GPU using Metal.
///
/// A set of nodes is a buffer of 32-bit words with one bit per node, in the same layout as ``BitSet``.
/// The structure is stored as four flat arrays: the forward and reverse edges in compressed sparse row
/// form. Operations that extend a set (`E [· U ·]` and `A [· U ·]`) run one kernel per level of a
/// breadth-first search backwards from the nodes already in the set:
///
/// - Every thread takes one node of the frontier and visits its predecessors.
/// - A predecessor joins the set when an atomic bit-set sees that it was not yet in it, which also
///   decides which thread appends it to the next frontier.
/// - For `A [· U ·]` a predecessor first decrements an atomic counter of its successors that are not yet in
///   the set, and only joins when the counter reaches zero.
///
/// Every node enters a frontier at most once, so a frontier never needs more than one slot per node.
actor MetalFixpointBackend: FixpointBackend {

    /// The buffers describing the loaded structure.
    private struct Graph {

        /// The index of the first edge leaving each node.
        let offsets: any MTLBuffer

        /// The destination of every edge.
        let targets: any MTLBuffer

        /// The index of the first edge entering each node.
        let reverseOffsets: any MTLBuffer

        /// The source of every edge.
        let sources: any MTLBuffer

        /// The two frontiers that are swapped on every level.
        let frontiers: [any MTLBuffer]

        /// The number of nodes in each frontier.
        let counters: [any MTLBuffer]

        /// The number of successors of each node that are not yet in the set being computed.
        let remaining: any MTLBuffer

    }

    /// The Metal source of the kernels.
    private static let source = """
        #include <metal_stdlib>
        using namespace metal;

        inline bool testBit(device const uint *set, uint index) {
            return ((set[index >> 5] >> (index & 31u)) & 1u) != 0u;
        }

        inline uint tailMask(uint word, uint wordCount, uint nodeCount) {
            uint used = nodeCount & 31u;
            return (word == wordCount - 1u && used != 0u) ? ((1u << used) - 1u) : 0xFFFFFFFFu;
        }

        kernel void fillKernel(
            device uint *out [[buffer(0)]],
            constant uint4 &cfg [[buffer(1)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            out[id] = cfg.z != 0u ? tailMask(id, cfg.x, cfg.y) : 0u;
        }

        kernel void copyKernel(
            device const uint *source [[buffer(0)]],
            device uint *out [[buffer(1)]],
            constant uint4 &cfg [[buffer(2)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            out[id] = source[id];
        }

        kernel void notKernel(
            device const uint *a [[buffer(0)]],
            device uint *out [[buffer(1)]],
            constant uint4 &cfg [[buffer(2)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            out[id] = (~a[id]) & tailMask(id, cfg.x, cfg.y);
        }

        kernel void andKernel(
            device const uint *a [[buffer(0)]],
            device const uint *b [[buffer(1)]],
            device uint *out [[buffer(2)]],
            constant uint4 &cfg [[buffer(3)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            out[id] = a[id] & b[id];
        }

        kernel void orKernel(
            device const uint *a [[buffer(0)]],
            device const uint *b [[buffer(1)]],
            device uint *out [[buffer(2)]],
            constant uint4 &cfg [[buffer(3)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            out[id] = a[id] | b[id];
        }

        kernel void allNextKernel(
            device const ulong *offsets [[buffer(0)]],
            device const uint *targets [[buffer(1)]],
            device const uint *a [[buffer(2)]],
            device atomic_uint *out [[buffer(3)]],
            constant uint4 &cfg [[buffer(4)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.y) {
                return;
            }
            ulong end = offsets[id + 1];
            for (ulong edge = offsets[id]; edge < end; edge++) {
                if (!testBit(a, targets[edge])) {
                    return;
                }
            }
            atomic_fetch_or_explicit(&out[id >> 5], 1u << (id & 31u), memory_order_relaxed);
        }

        kernel void collectKernel(
            device const uint *set [[buffer(0)]],
            device uint *frontier [[buffer(1)]],
            device atomic_uint *counter [[buffer(2)]],
            constant uint4 &cfg [[buffer(3)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            uint word = set[id];
            while (word != 0u) {
                uint bit = ctz(word);
                word &= word - 1u;
                uint slot = atomic_fetch_add_explicit(counter, 1u, memory_order_relaxed);
                frontier[slot] = id * 32u + bit;
            }
        }

        kernel void remainingInitKernel(
            device const ulong *offsets [[buffer(0)]],
            device uint *remaining [[buffer(1)]],
            constant uint4 &cfg [[buffer(2)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.y) {
                return;
            }
            remaining[id] = uint(offsets[id + 1] - offsets[id]);
        }

        kernel void existsExpandKernel(
            device const ulong *reverseOffsets [[buffer(0)]],
            device const uint *sources [[buffer(1)]],
            device const uint *frontier [[buffer(2)]],
            device const uint *guardSet [[buffer(3)]],
            device atomic_uint *result [[buffer(4)]],
            device uint *next [[buffer(5)]],
            device atomic_uint *nextCounter [[buffer(6)]],
            constant uint4 &cfg [[buffer(7)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            uint node = frontier[id];
            ulong end = reverseOffsets[node + 1];
            for (ulong edge = reverseOffsets[node]; edge < end; edge++) {
                uint source = sources[edge];
                if (!testBit(guardSet, source)) {
                    continue;
                }
                uint mask = 1u << (source & 31u);
                uint old = atomic_fetch_or_explicit(&result[source >> 5], mask, memory_order_relaxed);
                if ((old & mask) == 0u) {
                    uint slot = atomic_fetch_add_explicit(nextCounter, 1u, memory_order_relaxed);
                    next[slot] = source;
                }
            }
        }

        kernel void allUntilExpandKernel(
            device const ulong *reverseOffsets [[buffer(0)]],
            device const uint *sources [[buffer(1)]],
            device const uint *frontier [[buffer(2)]],
            device const uint *guardSet [[buffer(3)]],
            device atomic_uint *result [[buffer(4)]],
            device atomic_uint *remaining [[buffer(5)]],
            device uint *next [[buffer(6)]],
            device atomic_uint *nextCounter [[buffer(7)]],
            constant uint4 &cfg [[buffer(8)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= cfg.x) {
                return;
            }
            uint node = frontier[id];
            ulong end = reverseOffsets[node + 1];
            for (ulong edge = reverseOffsets[node]; edge < end; edge++) {
                uint source = sources[edge];
                if (!testBit(guardSet, source)) {
                    continue;
                }
                uint before = atomic_fetch_sub_explicit(&remaining[source], 1u, memory_order_relaxed);
                if (before == 1u) {
                    uint mask = 1u << (source & 31u);
                    uint old = atomic_fetch_or_explicit(&result[source >> 5], mask, memory_order_relaxed);
                    if ((old & mask) == 0u) {
                        uint slot = atomic_fetch_add_explicit(nextCounter, 1u, memory_order_relaxed);
                        next[slot] = source;
                    }
                }
            }
        }
        """

    /// The names of the kernels in ``source``.
    private static let kernelNames = [
        "fillKernel", "copyKernel", "notKernel", "andKernel", "orKernel", "allNextKernel", "collectKernel",
        "remainingInitKernel", "existsExpandKernel", "allUntilExpandKernel",
    ]

    /// The GPU.
    private let device: any MTLDevice

    /// The queue used to submit work.
    private let queue: any MTLCommandQueue

    /// The compiled kernels.
    private let pipelines: [String: any MTLComputePipelineState]

    /// The number of nodes in the loaded structure.
    private var nodeCount = 0

    /// The number of 32-bit words in a set.
    private var wordCount = 0

    /// The loaded structure.
    private var graph: Graph?

    /// The identifier of the loaded structure.
    private var loadedIdentifier: UUID?

    /// The stored sets.
    private var sets: [NodeSetHandle: any MTLBuffer] = [:]

    /// The handle of the next set.
    private var nextHandle = 0

    /// Create a backend using the default GPU.
    ///
    /// - Returns: `nil` when there is no GPU or the kernels fail to compile.
    init?() {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: Self.source, options: nil)
        else {
            return nil
        }
        var pipelines: [String: any MTLComputePipelineState] = [:]
        for name in Self.kernelNames {
            guard
                let function = library.makeFunction(name: name),
                let pipeline = try? device.makeComputePipelineState(function: function)
            else {
                return nil
            }
            pipelines[name] = pipeline
        }
        self.device = device
        self.queue = queue
        self.pipelines = pipelines
    }

    /// Upload the structure to the GPU.
    func load(structure: CompactKripkeStructure) async throws {
        guard loadedIdentifier != structure.identifier else {
            return
        }
        guard structure.nodeCount > 0, structure.nodeCount < Int(UInt32.max) else {
            throw DataParallelError.backend("The structure must have between 1 and 2^32 - 1 nodes.")
        }
        sets.removeAll()
        graph = nil
        loadedIdentifier = nil
        nodeCount = structure.nodeCount
        wordCount = (structure.nodeCount + 31) / 32
        graph = Graph(
            offsets: try makeBuffer(structure.offsets),
            targets: try makeBuffer(structure.targets),
            reverseOffsets: try makeBuffer(structure.reverseOffsets),
            sources: try makeBuffer(structure.sources),
            frontiers: [try makeBuffer(length: nodeCount * 4), try makeBuffer(length: nodeCount * 4)],
            counters: [try makeBuffer(length: 4), try makeBuffer(length: 4)],
            remaining: try makeBuffer(length: nodeCount * 4)
        )
        loadedIdentifier = structure.identifier
    }

    /// Store a set on the GPU.
    func upload(_ set: BitSet) async throws -> NodeSetHandle {
        try loaded()
        let buffer = try makeBuffer(length: wordCount * 4)
        set.words.withUnsafeBytes {
            if let base = $0.baseAddress {
                buffer.contents().copyMemory(from: base, byteCount: min($0.count, wordCount * 4))
            }
        }
        return register(buffer)
    }

    /// Create a constant set.
    func constant(_ value: Bool) async throws -> NodeSetHandle {
        try loaded()
        let buffer = try makeBuffer(length: wordCount * 4)
        try await run(
            "fillKernel",
            threads: wordCount,
            [buffer],
            [UInt32(wordCount), UInt32(nodeCount), value ? 1 : 0]
        )
        return register(buffer)
    }

    /// Complement a set.
    func not(_ set: NodeSetHandle) async throws -> NodeSetHandle {
        let operand = try get(set)
        let buffer = try makeBuffer(length: wordCount * 4)
        try await run(
            "notKernel",
            threads: wordCount,
            [operand, buffer],
            [UInt32(wordCount), UInt32(nodeCount)]
        )
        return register(buffer)
    }

    /// Intersect two sets.
    func and(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle {
        try await combine("andKernel", lhs, rhs)
    }

    /// Unite two sets.
    func or(_ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws -> NodeSetHandle {
        try await combine("orKernel", lhs, rhs)
    }

    /// The nodes whose successors all belong to a set.
    func allNext(_ set: NodeSetHandle) async throws -> NodeSetHandle {
        let graph = try loaded()
        let operand = try get(set)
        let buffer = try makeBuffer(length: wordCount * 4)
        try await run("fillKernel", threads: wordCount, [buffer], [UInt32(wordCount), UInt32(nodeCount), 0])
        try await run(
            "allNextKernel",
            threads: nodeCount,
            [graph.offsets, graph.targets, operand, buffer],
            [UInt32(wordCount), UInt32(nodeCount)]
        )
        return register(buffer)
    }

    /// `E [guarding U target]`.
    func existsUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle {
        try loaded()
        let guardSet = try get(guarding)
        let result = try makeBuffer(length: wordCount * 4)
        try await run("copyKernel", threads: wordCount, [try get(target), result], [UInt32(wordCount)])
        try await propagate(guardSet: guardSet, result: result, counted: false)
        return register(result)
    }

    /// `A [guarding U target]`.
    func allUntil(guarding: NodeSetHandle, reaching target: NodeSetHandle) async throws -> NodeSetHandle {
        let graph = try loaded()
        let guardSet = try get(guarding)
        let result = try makeBuffer(length: wordCount * 4)
        try await run("copyKernel", threads: wordCount, [try get(target), result], [UInt32(wordCount)])
        try await run(
            "remainingInitKernel",
            threads: nodeCount,
            [graph.offsets, graph.remaining],
            [UInt32(wordCount), UInt32(nodeCount)]
        )
        try await propagate(guardSet: guardSet, result: result, counted: true)
        return register(result)
    }

    /// Copy a set from the GPU.
    func download(_ set: NodeSetHandle) async throws -> BitSet {
        let buffer = try get(set)
        var words = [UInt64](repeating: 0, count: (nodeCount + 63) / 64)
        words.withUnsafeMutableBytes {
            if let base = $0.baseAddress {
                base.copyMemory(from: buffer.contents(), byteCount: min($0.count, wordCount * 4))
            }
        }
        return BitSet(count: nodeCount, words: words)
    }

    /// Find which nodes belong to a set.
    func contains(_ set: NodeSetHandle, nodes: [Int]) async throws -> [Bool] {
        let buffer = try get(set)
        let words = buffer.contents().bindMemory(to: UInt32.self, capacity: wordCount)
        return nodes.map { (words[$0 >> 5] >> UInt32($0 & 31)) & 1 != 0 }
    }

    /// Release a set.
    func release(_ set: NodeSetHandle) async {
        sets[set] = nil
    }

    /// Combine two sets with a binary kernel.
    private func combine(_ kernel: String, _ lhs: NodeSetHandle, _ rhs: NodeSetHandle) async throws
        -> NodeSetHandle
    {
        try loaded()
        let buffer = try makeBuffer(length: wordCount * 4)
        try await run(kernel, threads: wordCount, [try get(lhs), try get(rhs), buffer], [UInt32(wordCount)])
        return register(buffer)
    }

    /// Extend `result` backwards along the reverse graph until no more nodes can be added.
    ///
    /// - Parameters:
    ///   - guardSet: The nodes that may be added.
    ///   - result: The set to extend. It must contain the nodes the search starts from.
    ///   - counted: Whether a node is only added once all of its successors are in the set.
    private func propagate(guardSet: any MTLBuffer, result: any MTLBuffer, counted: Bool) async throws {
        let graph = try loaded()
        var current = 0
        setCounter(graph.counters[0], 0)
        try await run(
            "collectKernel",
            threads: wordCount,
            [result, graph.frontiers[0], graph.counters[0]],
            [UInt32(wordCount), UInt32(nodeCount)]
        )
        var count = readCounter(graph.counters[0])
        while count > 0 {
            let next = 1 - current
            setCounter(graph.counters[next], 0)
            if counted {
                try await run(
                    "allUntilExpandKernel",
                    threads: Int(count),
                    [
                        graph.reverseOffsets, graph.sources, graph.frontiers[current], guardSet, result,
                        graph.remaining, graph.frontiers[next], graph.counters[next],
                    ],
                    [count]
                )
            } else {
                try await run(
                    "existsExpandKernel",
                    threads: Int(count),
                    [
                        graph.reverseOffsets, graph.sources, graph.frontiers[current], guardSet, result,
                        graph.frontiers[next], graph.counters[next],
                    ],
                    [count]
                )
            }
            count = readCounter(graph.counters[next])
            current = next
        }
    }

    /// Run a kernel and wait for it to finish.
    /// - Parameters:
    ///   - name: The name of the kernel.
    ///   - threads: The number of threads to run.
    ///   - buffers: The buffers bound to the leading arguments of the kernel.
    ///   - configuration: Up to four values bound to the `uint4` argument after the buffers.
    private func run(
        _ name: String,
        threads: Int,
        _ buffers: [any MTLBuffer],
        _ configuration: [UInt32]
    ) async throws {
        guard threads > 0 else {
            return
        }
        guard
            let pipeline = pipelines[name],
            let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeComputeCommandEncoder()
        else {
            throw DataParallelError.backend("Could not create the command for \(name).")
        }
        encoder.setComputePipelineState(pipeline)
        for (index, buffer) in buffers.enumerated() {
            encoder.setBuffer(buffer, offset: 0, index: index)
        }
        var values = SIMD4<UInt32>(repeating: 0)
        for (index, value) in configuration.prefix(4).enumerated() {
            values[index] = value
        }
        encoder.setBytes(&values, length: MemoryLayout<SIMD4<UInt32>>.stride, index: buffers.count)
        let width = min(pipeline.maxTotalThreadsPerThreadgroup, 256)
        encoder.dispatchThreads(
            MTLSize(width: threads, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1)
        )
        encoder.endEncoding()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commands.addCompletedHandler { _ in
                continuation.resume()
            }
            commands.commit()
        }
        guard commands.status == .completed else {
            throw DataParallelError.backend("The command for \(name) failed.")
        }
    }

    /// The loaded structure.
    @discardableResult
    private func loaded() throws -> Graph {
        guard let graph else {
            throw DataParallelError.backend("No structure has been loaded.")
        }
        return graph
    }

    /// A stored set.
    private func get(_ handle: NodeSetHandle) throws -> any MTLBuffer {
        guard let buffer = sets[handle] else {
            throw DataParallelError.backend("Unknown set \(handle).")
        }
        return buffer
    }

    /// Store a set and return its handle.
    private func register(_ buffer: any MTLBuffer) -> NodeSetHandle {
        nextHandle += 1
        sets[nextHandle] = buffer
        return nextHandle
    }

    /// Create an empty buffer.
    private func makeBuffer(length: Int) throws -> any MTLBuffer {
        let length = max(length, 4)
        guard
            length <= device.maxBufferLength,
            let buffer = device.makeBuffer(length: length, options: .storageModeShared)
        else {
            throw DataParallelError.backend("Could not allocate a buffer of \(length) bytes.")
        }
        return buffer
    }

    /// Create a buffer containing the elements of an array.
    private func makeBuffer<Element>(_ elements: [Element]) throws -> any MTLBuffer {
        let buffer = try makeBuffer(length: elements.count * MemoryLayout<Element>.stride)
        elements.withUnsafeBytes {
            if let base = $0.baseAddress {
                buffer.contents().copyMemory(from: base, byteCount: $0.count)
            }
        }
        return buffer
    }

    /// Set the value of a counter buffer.
    private func setCounter(_ buffer: any MTLBuffer, _ value: UInt32) {
        buffer.contents().storeBytes(of: value, as: UInt32.self)
    }

    /// Read the value of a counter buffer.
    private func readCounter(_ buffer: any MTLBuffer) -> UInt32 {
        buffer.contents().load(as: UInt32.self)
    }

}

#endif

// swiftlint:enable file_length type_body_length
