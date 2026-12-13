// JobBatchEvaluating.swift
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

/// A type that evaluates batches of independent jobs.
///
/// Implementations must be free of side effects on the job store. This allows the evaluation of a batch
/// to be offloaded to alternative backends.
protocol JobBatchEvaluating: Sendable {

    /// The number of jobs the evaluator prefers to receive in a single batch.
    var preferredBatchSize: Int { get }

    /// Prepare the evaluator for verifying jobs against a structure.
    ///
    /// This is called once before the first batch is evaluated. Evaluators that pack the structure for a
    /// different device should do so here. The default implementation does nothing.
    /// - Parameter structure: The structure that will be verified.
    func prepare<T>(structure: KripkeStructureIterator<T>) async throws where T: KripkeStructureStore

    /// Evaluate a batch of requests.
    /// - Parameter requests: The requests to evaluate.
    /// - Returns: The result of each request, in the same order as `requests`.
    func evaluate(_ requests: [JobEvaluationRequest]) async -> [Result<JobEvaluation, any Error>]

    /// Clear any recorded statistics. The default implementation does nothing.
    func resetStatistics() async

    /// Describe the statistics recorded since the last reset, if the evaluator records any.
    /// - Parameter elapsed: The total time the requirement took to verify.
    /// - Returns: The description, or `nil` when the evaluator does not record statistics.
    func statisticsReport(elapsed: Duration) async -> String?

}

/// Default behaviour for evaluators.
extension JobBatchEvaluating {

    /// Do nothing.
    func prepare<T>(structure: KripkeStructureIterator<T>) async throws where T: KripkeStructureStore {}

    /// Do nothing.
    func resetStatistics() async {}

    /// Record no statistics.
    func statisticsReport(elapsed: Duration) async -> String? {
        nil
    }

}

/// Evaluates batches of jobs on the CPU with a bounded number of concurrent tasks.
struct CPUJobBatchEvaluator: JobBatchEvaluating {

    /// The maximum number of requests evaluated concurrently.
    ///
    /// Values below 2 evaluate serially.
    let maxConcurrency: Int

    /// The number of jobs evaluated concurrently.
    var preferredBatchSize: Int {
        maxConcurrency
    }

    /// Create an evaluator.
    /// - Parameter maxConcurrency: The maximum number of requests evaluated concurrently.
    init(maxConcurrency: Int) {
        self.maxConcurrency = maxConcurrency
    }

    /// Evaluate a batch of requests.
    func evaluate(_ requests: [JobEvaluationRequest]) async -> [Result<JobEvaluation, any Error>] {
        guard maxConcurrency > 1, requests.count > 1 else {
            return requests.map { request in Result { try request.evaluate() } }
        }
        return await withTaskGroup(of: (Int, Result<JobEvaluation, any Error>).self) { group in
            var results = [Result<JobEvaluation, any Error>?](repeating: nil, count: requests.count)
            var nextIndex = 0
            func addNext() {
                guard nextIndex < requests.count else {
                    return
                }
                let index = nextIndex
                let request = requests[index]
                nextIndex += 1
                group.addTask { (index, Result { try request.evaluate() }) }
            }
            for _ in 0..<min(maxConcurrency, requests.count) {
                addNext()
            }
            while let (index, result) = await group.next() {
                results[index] = result
                addNext()
            }
            return results.compactMap { $0 }
        }
    }

}
