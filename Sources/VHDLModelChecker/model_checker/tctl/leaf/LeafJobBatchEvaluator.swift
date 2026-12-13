// LeafJobBatchEvaluator.swift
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
import VHDLKripkeStructureStorage

/// Evaluates the language leaves of a batch of jobs on a ``LeafKernel`` (such as a GPU).
///
/// Only jobs whose expression is a language expression are sent to the kernel. These are the only jobs
/// that read the properties of a node. The kernel reports whether each leaf is satisfied or not. Any job
/// that the kernel cannot decide, which includes every job that would throw an error, and all other kinds
/// of jobs are evaluated by the CPU, so the results are identical to ``CPUJobBatchEvaluator``.
actor LeafJobBatchEvaluator: JobBatchEvaluating {

    /// A compiled expression, or `nil` when the expression cannot be run by the kernel.
    private struct CompiledExpression {

        /// The program.
        let program: LeafProgram?

    }

    /// The kernel that runs the programs.
    private let kernel: any LeafKernel

    /// The evaluator for jobs the kernel cannot evaluate.
    private let fallback: CPUJobBatchEvaluator

    /// The smallest batch worth sending to the kernel.
    private let minimumBatchSize: Int

    /// The number of jobs this evaluator prefers to receive in a single batch.
    nonisolated let preferredBatchSize: Int

    /// The packed nodes, or `nil` if the structure has not been loaded into the kernel.
    private var table: LeafNodeTable?

    /// The compiled expressions.
    private var programs: [LanguageExpression: CompiledExpression] = [:]

    /// How the work has been split between the kernel and the CPU.
    private var statistics = LeafEvaluatorStatistics()

    /// Create an evaluator.
    /// - Parameters:
    ///   - kernel: The kernel that runs the programs.
    ///   - preferredBatchSize: The number of jobs to evaluate in a single batch.
    ///   - minimumBatchSize: The smallest batch worth sending to the kernel. Smaller batches are evaluated
    ///     on the CPU.
    ///   - fallbackConcurrency: The number of concurrent tasks used for jobs evaluated on the CPU.
    init(
        kernel: any LeafKernel,
        preferredBatchSize: Int = 4096,
        minimumBatchSize: Int = 32,
        fallbackConcurrency: Int = ProcessInfo.processInfo.activeProcessorCount
    ) {
        self.kernel = kernel
        self.preferredBatchSize = max(1, preferredBatchSize)
        self.minimumBatchSize = max(1, minimumBatchSize)
        self.fallback = CPUJobBatchEvaluator(maxConcurrency: fallbackConcurrency)
    }

    /// Pack the structure and load it into the kernel.
    func prepare<T>(structure: KripkeStructureIterator<T>) async throws where T: KripkeStructureStore {
        programs.removeAll()
        let table = try await LeafNodeTable(structure: structure)
        do {
            try await kernel.load(table: table)
            self.table = table
        } catch {
            self.table = nil
        }
    }

    // swiftlint:disable function_body_length
    // swiftlint:disable cyclomatic_complexity

    /// Evaluate a batch of requests.
    func evaluate(_ requests: [JobEvaluationRequest]) async -> [Result<JobEvaluation, any Error>] {
        let clock = ContinuousClock()
        statistics.calls += 1
        statistics.requests += requests.count
        guard let table, requests.count >= minimumBatchSize else {
            statistics.smallBatchRequests += requests.count
            let start = clock.now
            let results = await fallback.evaluate(requests)
            statistics.cpu += clock.now - start
            return results
        }
        var packingStart = clock.now
        var code: [Int32] = []
        var offsets: [LanguageExpression: (start: Int, count: Int)] = [:]
        var launch: [Int32] = []
        var launchIndexes: [Int] = []
        let compiler = LeafProgramCompiler(table: table)
        for (index, request) in requests.enumerated() {
            guard case .language(let expression) = request.expression else {
                statistics.notLeaf += 1
                continue
            }
            guard let node = table.nodeIndexes[request.nodeId] else {
                statistics.unknownNode += 1
                continue
            }
            let location: (start: Int, count: Int)
            if let existing = offsets[expression] {
                location = existing
            } else {
                guard let program = program(for: expression, compiler: compiler) else {
                    statistics.uncompiled += 1
                    if statistics.uncompiledExamples.count < 10 {
                        statistics.uncompiledExamples.insert(expression.rawValue)
                    }
                    continue
                }
                location = (code.count / 4, program.instructionCount)
                code.append(contentsOf: program.code)
                offsets[expression] = location
            }
            launch.append(contentsOf: [Int32(location.start), Int32(location.count), Int32(node)])
            launchIndexes.append(index)
        }
        statistics.packing += clock.now - packingStart
        var results = [Result<JobEvaluation, any Error>?](repeating: nil, count: requests.count)
        if !launchIndexes.isEmpty {
            let kernelStart = clock.now
            let values = try? await kernel.run(code: code, requests: launch)
            statistics.kernel += clock.now - kernelStart
            statistics.kernelCalls += 1
            statistics.kernelRequests += launchIndexes.count
            if let values, values.count == launchIndexes.count {
                for (index, value) in zip(launchIndexes, values) {
                    switch value {
                    case LeafValue.satisfied:
                        statistics.kernelSatisfied += 1
                        results[index] = .success(JobEvaluation(invalidResults: [], results: []))
                    case LeafValue.unsatisfied:
                        statistics.kernelUnsatisfied += 1
                        results[index] = .failure(VerificationError.unsatisfied(node: requests[index].node))
                    default:
                        statistics.kernelDeferred += 1
                    }
                }
            } else {
                statistics.kernelFailures += 1
            }
        }
        packingStart = clock.now
        let remaining = results.indices.filter { results[$0] == nil }
        let fallbackResults = await fallback.evaluate(remaining.map { requests[$0] })
        for (index, result) in zip(remaining, fallbackResults) {
            results[index] = result
        }
        statistics.cpu += clock.now - packingStart
        return results.compactMap { $0 }
    }

    // swiftlint:enable cyclomatic_complexity
    // swiftlint:enable function_body_length

    /// Clear the statistics.
    func resetStatistics() async {
        statistics = LeafEvaluatorStatistics()
    }

    /// Describe how the work was split between the kernel and the CPU.
    func statisticsReport(elapsed: Duration) async -> String? {
        statistics.report(elapsed: elapsed)
    }

    /// Compile an expression, reusing previously compiled expressions.
    private func program(for expression: LanguageExpression, compiler: LeafProgramCompiler) -> LeafProgram? {
        if let compiled = programs[expression] {
            return compiled.program
        }
        let program = compiler.compile(expression)
        programs[expression] = CompiledExpression(program: program)
        return program
    }

}

/// Constructors for GPU-backed evaluators.
extension LeafJobBatchEvaluator {

    /// Create an evaluator that runs on the GPU.
    ///
    /// - Returns: `nil` when this platform has no GPU backend or no GPU is available.
    static func gpu() -> LeafJobBatchEvaluator? {
        #if canImport(Metal)
        guard let kernel = MetalLeafKernel() else {
            return nil
        }
        return LeafJobBatchEvaluator(kernel: kernel)
        #else
        return nil
        #endif
    }

}
