// MetalLeafKernel.swift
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

/// Runs ``LeafProgram``s on the GPU using Metal.
///
/// The Metal source implements exactly the same instruction set and semantics as
/// ``LeafProgram/evaluate(node:table:)``, which is used to test the compiler on every platform.
actor MetalLeafKernel: LeafKernel {

    /// The Metal source of the kernel.
    private static let source = """
        #include <metal_stdlib>
        using namespace metal;

        #define STACK_DEPTH \(LeafProgram.maxStackDepth + 1)

        inline int notValue(int value) {
            return value == 0 ? 1 : (value == 1 ? 0 : value);
        }

        inline int andValue(int lhs, int rhs) {
            return lhs == 0 ? 0 : (lhs == 1 ? rhs : lhs);
        }

        inline int orValue(int lhs, int rhs) {
            return lhs == 1 ? 1 : (lhs == 0 ? rhs : lhs);
        }

        inline int equalsValue(int kind, int value, int literalKind, int literalValue) {
            if (kind == 0) {
                return 2;
            }
            if (kind == 5) {
                return 3;
            }
            bool isLogic = kind == 3 || kind == 4;
            bool literalIsLogic = literalKind == 3 || literalKind == 4;
            if (!(kind == literalKind || (isLogic && literalIsLogic))) {
                return 0;
            }
            return value == literalValue ? 1 : 0;
        }

        inline int greaterValue(int kind, int value, int literalKind, int literalValue) {
            if (kind == 0) {
                return 0;
            }
            if (kind == 5) {
                return 3;
            }
            if (kind != 2 || literalKind != 2) {
                return 0;
            }
            return value > literalValue ? 1 : 0;
        }

        kernel void evaluateLeaves(
            device const int *code [[buffer(0)]],
            device const int *requests [[buffer(1)]],
            device const int *cellKinds [[buffer(2)]],
            device const int *cellValues [[buffer(3)]],
            device const int *nodeInfo [[buffer(4)]],
            constant uint2 &config [[buffer(5)]],
            device int *results [[buffer(6)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= config.y) {
                return;
            }
            uint columns = config.x;
            int start = requests[id * 3];
            int count = requests[id * 3 + 1];
            uint node = uint(requests[id * 3 + 2]);
            int stack[STACK_DEPTH];
            int top = 0;
            for (int pc = 0; pc < count; pc++) {
                int base = (start + pc) * 4;
                int a = code[base + 1];
                int b = code[base + 2];
                int c = code[base + 3];
                switch (code[base]) {
                case 0:
                    stack[top++] = a;
                    break;
                case 1:
                    stack[top - 1] = notValue(stack[top - 1]);
                    break;
                case 2:
                    stack[top - 2] = andValue(stack[top - 2], stack[top - 1]);
                    top--;
                    break;
                case 3:
                    stack[top - 2] = orValue(stack[top - 2], stack[top - 1]);
                    top--;
                    break;
                case 4: {
                    uint cell = node * columns + uint(a);
                    stack[top++] = equalsValue(cellKinds[cell], cellValues[cell], b, c);
                    break;
                }
                case 5: {
                    uint cell = node * columns + uint(a);
                    stack[top++] = greaterValue(cellKinds[cell], cellValues[cell], b, c);
                    break;
                }
                case 6:
                    stack[top++] = nodeInfo[node * 3 + 1 + uint(a)] == b ? 1 : 0;
                    break;
                case 7:
                    stack[top++] = nodeInfo[node * 3] == a ? 1 : 0;
                    break;
                case 8:
                    stack[top++] = nodeInfo[node * 3] != 0 ? 1 : 0;
                    break;
                case 9: {
                    uint cell = node * columns + uint(a);
                    stack[top++] = (cellKinds[cell] == 1 && cellValues[cell] != 0) ? 1 : 0;
                    break;
                }
                default:
                    results[id] = 2;
                    return;
                }
            }
            results[id] = top == 1 ? stack[0] : 2;
        }
        """

    /// The GPU.
    private let device: any MTLDevice

    /// The queue used to submit work.
    private let queue: any MTLCommandQueue

    /// The compiled kernel.
    private let pipeline: any MTLComputePipelineState

    /// The kind of every cell of the loaded nodes.
    private var cellKinds: (any MTLBuffer)?

    /// The value of every cell of the loaded nodes.
    private var cellValues: (any MTLBuffer)?

    /// The information about every loaded node.
    private var nodeInfo: (any MTLBuffer)?

    /// The number of columns in the loaded nodes.
    private var columnCount = 0

    /// Create a kernel using the default GPU.
    ///
    /// - Returns: `nil` when there is no GPU or the kernel fails to compile.
    init?() {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeLibrary(source: Self.source, options: nil),
            let function = library.makeFunction(name: "evaluateLeaves"),
            let pipeline = try? device.makeComputePipelineState(function: function)
        else {
            return nil
        }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    /// Upload the packed nodes to the GPU.
    func load(table: LeafNodeTable) async throws {
        self.cellKinds = try makeBuffer(table.cellKinds)
        self.cellValues = try makeBuffer(table.cellValues)
        self.nodeInfo = try makeBuffer(table.nodeInfo)
        self.columnCount = table.columnCount
    }

    /// Run a batch of programs on the GPU.
    func run(code: [Int32], requests: [Int32]) async throws -> [Int32] {
        guard let cellKinds, let cellValues, let nodeInfo else {
            throw ModelCheckerError.internalError
        }
        let count = requests.count / 3
        guard count > 0 else {
            return []
        }
        let codeBuffer = try makeBuffer(code)
        let requestBuffer = try makeBuffer(requests)
        guard
            let resultBuffer = device.makeBuffer(
                length: count * MemoryLayout<Int32>.stride,
                options: .storageModeShared
            ),
            let commandBuffer = queue.makeCommandBuffer(),
            let encoder = commandBuffer.makeComputeCommandEncoder()
        else {
            throw ModelCheckerError.internalError
        }
        var config = SIMD2<UInt32>(UInt32(columnCount), UInt32(count))
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(codeBuffer, offset: 0, index: 0)
        encoder.setBuffer(requestBuffer, offset: 0, index: 1)
        encoder.setBuffer(cellKinds, offset: 0, index: 2)
        encoder.setBuffer(cellValues, offset: 0, index: 3)
        encoder.setBuffer(nodeInfo, offset: 0, index: 4)
        encoder.setBytes(&config, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 5)
        encoder.setBuffer(resultBuffer, offset: 0, index: 6)
        let width = min(pipeline.maxTotalThreadsPerThreadgroup, 256)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1)
        )
        encoder.endEncoding()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commandBuffer.addCompletedHandler { _ in
                continuation.resume()
            }
            commandBuffer.commit()
        }
        guard commandBuffer.status == .completed else {
            throw ModelCheckerError.internalError
        }
        let results = resultBuffer.contents().bindMemory(to: Int32.self, capacity: count)
        return Array(UnsafeBufferPointer(start: results, count: count))
    }

    /// Create a buffer containing `values`.
    private func makeBuffer(_ values: [Int32]) throws -> any MTLBuffer {
        let stride = MemoryLayout<Int32>.stride
        guard !values.isEmpty else {
            guard let buffer = device.makeBuffer(length: stride, options: .storageModeShared) else {
                throw ModelCheckerError.internalError
            }
            return buffer
        }
        let buffer = values.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap {
                device.makeBuffer(bytes: $0, length: values.count * stride, options: .storageModeShared)
            }
        }
        guard let buffer else {
            throw ModelCheckerError.internalError
        }
        return buffer
    }

}
#endif
