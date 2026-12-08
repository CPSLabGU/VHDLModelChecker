// VerificationProfile.swift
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

/// The name of the environment variable that enables profiling of a verification.
let profileEnvironmentVariable = "VHDL_MODEL_CHECKER_PROFILE"

/// Add conversion to seconds.
extension Duration {

    /// The duration in seconds.
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

}

/// Format a duration and its share of a total.
/// - Parameters:
///   - duration: The duration.
///   - total: The total duration.
/// - Returns: The formatted string.
private func format(_ duration: Duration, of total: Duration) -> String {
    let percent = total.seconds > 0 ? duration.seconds / total.seconds * 100 : 0
    return String(format: "%.3fs (%.1f%%)", duration.seconds, percent)
}

/// Statistics describing where the model checker spends its time.
struct CheckerProfile {

    /// The labels of the batch size buckets.
    private static let bucketLabels = ["1", "2-31", "32-127", "128-1023", "1024+"]

    /// The number of batches.
    private(set) var batches = 0

    /// The number of jobs.
    private(set) var jobs = 0

    /// The number of jobs that only verify a language expression.
    private(set) var leafJobs = 0

    /// The number of jobs that were sent to the evaluator.
    private(set) var requests = 0

    /// The number of evaluated jobs that only verify a language expression.
    private(set) var leafRequests = 0

    /// The size of the largest batch.
    private(set) var largestBatch = 0

    /// The time spent claiming jobs from the store.
    var claim = Duration.zero

    /// The time spent preparing jobs, which reads the store.
    var prepare = Duration.zero

    /// The time spent in the evaluator.
    var evaluate = Duration.zero

    /// The time spent applying results, which writes the store.
    var apply = Duration.zero

    /// The number of batches in each size bucket.
    private var buckets = [Int](repeating: 0, count: bucketLabels.count)

    /// The number of jobs in each state after preparation.
    private var kinds: [String: Int] = [:]

    /// Record a batch.
    /// - Parameters:
    ///   - size: The number of jobs in the batch.
    ///   - leaves: The number of leaf jobs in the batch.
    ///   - requests: The number of jobs sent to the evaluator.
    ///   - leafRequests: The number of jobs sent to the evaluator that are leaf jobs.
    mutating func record(size: Int, leaves: Int, requests: Int, leafRequests: Int) {
        batches += 1
        jobs += size
        leafJobs += leaves
        self.requests += requests
        self.leafRequests += leafRequests
        largestBatch = max(largestBatch, size)
        switch size {
        case ..<2:
            buckets[0] += 1
        case ..<32:
            buckets[1] += 1
        case ..<128:
            buckets[2] += 1
        case ..<1024:
            buckets[3] += 1
        default:
            buckets[4] += 1
        }
    }

    /// Record the state of a prepared job.
    mutating func record(kind: String) {
        kinds[kind, default: 0] += 1
    }

    /// Describe the profile.
    /// - Parameters:
    ///   - elapsed: The total time the requirement took to verify.
    ///   - evaluator: The report of the evaluator.
    /// - Returns: The description.
    func report(elapsed: Duration, evaluator: String?) -> String {
        let accounted = claim + prepare + evaluate + apply
        let sizes = zip(Self.bucketLabels, buckets).map { "\($0.0): \($0.1)" }.joined(separator: ", ")
        let outcomes = kinds.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            .joined(separator: ", ")
        let average = batches > 0 ? Double(jobs) / Double(batches) : 0
        var lines = [
            "Profile:",
            "  jobs: \(jobs) in \(batches) batches (average \(String(format: "%.1f", average)), "
                + "largest \(largestBatch)); leaf jobs: \(leafJobs)",
            "  batch sizes: \(sizes)",
            "  job states: \(outcomes)",
            "  evaluated jobs: \(requests) (leaf: \(leafRequests))",
            "  time claiming jobs:      \(format(claim, of: elapsed))",
            "  time preparing jobs:     \(format(prepare, of: elapsed))",
            "  time evaluating jobs:    \(format(evaluate, of: elapsed))",
            "  time applying results:   \(format(apply, of: elapsed))",
            "  time unaccounted:        \(format(max(elapsed - accounted, .zero), of: elapsed))",
        ]
        if let evaluator {
            lines.append(evaluator)
        }
        return lines.joined(separator: "\n")
    }

}

/// Statistics describing how a ``LeafJobBatchEvaluator`` splits work between the kernel and the CPU.
struct LeafEvaluatorStatistics {

    /// The number of calls to the evaluator.
    var calls = 0

    /// The number of requests.
    var requests = 0

    /// The number of requests that arrived in batches too small to use the kernel.
    var smallBatchRequests = 0

    /// The number of requests that are not language expressions.
    var notLeaf = 0

    /// The number of requests for nodes that are not in the packed structure.
    var unknownNode = 0

    /// The number of requests with expressions that cannot be compiled.
    var uncompiled = 0

    /// Examples of expressions that cannot be compiled.
    var uncompiledExamples: Set<String> = []

    /// The number of times the kernel ran.
    var kernelCalls = 0

    /// The number of requests sent to the kernel.
    var kernelRequests = 0

    /// The number of requests the kernel decided as satisfied.
    var kernelSatisfied = 0

    /// The number of requests the kernel decided as unsatisfied.
    var kernelUnsatisfied = 0

    /// The number of requests the kernel handed back to the CPU.
    var kernelDeferred = 0

    /// The number of times the kernel failed to run.
    var kernelFailures = 0

    /// The time spent compiling expressions and building kernel input.
    var packing = Duration.zero

    /// The time spent running the kernel.
    var kernel = Duration.zero

    /// The time spent evaluating requests on the CPU.
    var cpu = Duration.zero

    /// The number of requests evaluated on the CPU.
    var cpuRequests: Int {
        requests - kernelSatisfied - kernelUnsatisfied
    }

    /// Describe the statistics.
    /// - Parameter elapsed: The total time the requirement took to verify.
    /// - Returns: The description.
    func report(elapsed: Duration) -> String {
        let decided = kernelSatisfied + kernelUnsatisfied
        let share = requests > 0 ? Double(decided) / Double(requests) * 100 : 0
        var lines = [
            "  evaluator: \(calls) calls, \(requests) requests, "
                + "\(String(format: "%.1f", share))% decided by the kernel",
            "    kernel: \(kernelCalls) runs, \(kernelRequests) requests "
                + "(satisfied \(kernelSatisfied), unsatisfied \(kernelUnsatisfied), "
                + "deferred to CPU \(kernelDeferred)), \(kernelFailures) failures",
            "    CPU: \(cpuRequests) requests (batch too small \(smallBatchRequests), "
                + "not a language expression \(notLeaf), unknown node \(unknownNode), "
                + "expression not compiled \(uncompiled))",
            "    time packing:   \(format(packing, of: elapsed))",
            "    time in kernel: \(format(kernel, of: elapsed))",
            "    time on CPU:    \(format(cpu, of: elapsed))",
        ]
        if !uncompiledExamples.isEmpty {
            lines.append(
                "    expressions not compiled: \(uncompiledExamples.sorted().joined(separator: "; "))"
            )
        }
        return lines.joined(separator: "\n")
    }

}
