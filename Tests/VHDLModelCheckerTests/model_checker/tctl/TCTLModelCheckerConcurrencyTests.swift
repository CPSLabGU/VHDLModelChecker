// TCTLModelCheckerConcurrencyTests.swift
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
import Testing
import VHDLKripkeStructures
import VHDLKripkeStructureStorage
@testable import VHDLModelChecker
import VHDLParsing

// swiftlint:disable missing_docs
// swiftlint:disable force_unwrapping

/// Tests that bounded job parallelism does not change verification results.
@Suite
struct TCTLModelCheckerConcurrencyTests {

    /// The structures used by the cases.
    ///
    /// These are shared with the other checker suites.
    enum Fixture: String, Sendable {

        /// The generated structure from `output.json`.
        case generated

        /// The old mode selector structure.
        case modeSelector

        /// A graph with disconnected cycles.
        case weak

        /// A constrained graph that satisfies `A G x = true`.
        case constrainedPassing

        /// A constrained graph that violates `A G x = true`.
        case constrainedFailing

    }

    /// A specification to verify against a structure.
    struct Case: CustomTestStringConvertible, Sendable {

        /// The structure to verify.
        let fixture: Fixture

        /// The raw specification.
        let specification: String

        /// The expected outcome of the verification.
        let expected: String

        /// The name of the case.
        var testDescription: String {
            "\(specification) (\(fixture.rawValue))"
        }

    }

    /// The cases to compare.
    static let cases: [Case] = [
        // Cycles.
        Case(fixture: .generated, specification: "A G failureCount >= 0", expected: "internalError"),
        Case(fixture: .generated, specification: "A F failureCount < 0", expected: "internalError"),
        Case(fixture: .generated, specification: "A X (currentState /= Initial)", expected: "unsatisfied"),
        // Revisits.
        Case(
            fixture: .modeSelector,
            specification: "A G operationalMode = '1' -> E operationalMode = '1' U bootMode = '1'",
            expected: "passed"
        ),
        Case(fixture: .weak, specification: "E x = true W y = true", expected: "passed"),
        // Constraints.
        Case(fixture: .constrainedPassing, specification: "{A G x = true}_{t < 2 us}", expected: "passed"),
        Case(
            fixture: .constrainedFailing,
            specification: "{A G x = true}_{t < 2 us}",
            expected: "unsatisfied"
        ),
        Case(
            fixture: .constrainedPassing,
            specification: "{A G x = true}_{E > 15 uJ, t <= 10 us, t < 2 us}",
            expected: "mismatchedConstraints"
        ),
    ]

    /// The concurrency limit used for parallel runs.
    static let parallelism = 8

    private let x = VariableName(rawValue: "x")!

    private let y = VariableName(rawValue: "y")!

    private let z = VariableName(rawValue: "z")!

    private let state = VariableName(rawValue: "A")!

    /// The name of the case of an error.
    private static func name(of error: any Error) -> String {
        guard let error = error as? ModelCheckerError else {
            return "other"
        }
        switch error {
        case .unsatisfied:
            return "unsatisfied"
        case .constraintViolation:
            return "constraintViolation"
        case .internalError:
            return "internalError"
        case .notSupported:
            return "notSupported"
        case .mismatchedConstraints:
            return "mismatchedConstraints"
        case .corruptKripkeStructure:
            return "corruptKripkeStructure"
        }
    }

    /// Serial and parallel verification agree and match the expected outcome.
    @Test(arguments: cases)
    func serialAndParallelAgree(testCase: Case) async throws {
        let structure = try await makeStructure(testCase.fixture)
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n\(testCase.specification)"
        )!
        let serial = await outcome(maxConcurrency: 1, structure: structure, specification: specification)
        let parallel = await outcome(
            maxConcurrency: Self.parallelism,
            structure: structure,
            specification: specification
        )
        let evaluator = LeafJobBatchEvaluator(
            kernel: ReferenceLeafKernel(),
            preferredBatchSize: Self.parallelism,
            minimumBatchSize: 1
        )
        let kernel = await outcome(
            maxConcurrency: 1,
            structure: structure,
            specification: specification,
            evaluator: evaluator
        )
        #expect(serial == parallel)
        #expect(serial == kernel)
        #expect(parallel == testCase.expected)
    }

    /// A concurrency limit below one is treated as serial.
    @Test
    func nonPositiveConcurrencyIsSerial() async throws {
        let structure = try await makeStructure(.constrainedFailing)
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A G x = true}_{t < 2 us}"
        )!
        let outcome = await outcome(maxConcurrency: 0, structure: structure, specification: specification)
        #expect(outcome == "unsatisfied")
    }

    /// A kernel that sends leaf jobs to the kernel during a verification.
    @Test
    func kernelEvaluatesLeavesDuringVerification() async throws {
        let kernel = CountingKernel()
        let evaluator = LeafJobBatchEvaluator(kernel: kernel, preferredBatchSize: 8, minimumBatchSize: 1)
        let specification = Specification(rawValue: "// spec:language VHDL\n\nE x = true W y = true")!
        let result = await outcome(
            maxConcurrency: 1,
            structure: try await makeStructure(.weak),
            specification: specification,
            evaluator: evaluator
        )
        #expect(result == "passed")
        #expect(await kernel.launched > 0)
    }

    /// The evaluator reports how it split work between the kernel and the CPU.
    @Test
    func profileReportsKernelAndCPUSplit() async throws {
        let evaluator = LeafJobBatchEvaluator(
            kernel: ReferenceLeafKernel(),
            preferredBatchSize: Self.parallelism,
            minimumBatchSize: 1
        )
        let specification = Specification(rawValue: "// spec:language VHDL\n\nE x = true W y = true")!
        let checker = TCTLModelChecker(store: InMemoryDataStore(), evaluator: evaluator, profile: true)
        try await checker.check(structure: makeStructure(.weak), specification: specification)
        let report = try #require(await evaluator.statisticsReport(elapsed: .seconds(1)))
        #expect(report.contains("decided by the kernel"))
        #expect(report.contains("kernel: "))
        await evaluator.resetStatistics()
        let reset = try #require(await evaluator.statisticsReport(elapsed: .seconds(1)))
        #expect(reset.contains("0 calls"))
    }

    /// Run a verification and describe its outcome.
    private func outcome(
        maxConcurrency: Int,
        structure: KripkeStructureIterator<InMemoryStore>,
        specification: Specification,
        evaluator: (any JobBatchEvaluating)? = nil
    ) async -> String {
        let checker = TCTLModelChecker(
            store: InMemoryDataStore(),
            maxConcurrency: maxConcurrency,
            evaluator: evaluator
        )
        do {
            try await checker.check(structure: structure, specification: specification)
            return "passed"
        } catch {
            return Self.name(of: error)
        }
    }

    /// Create the structure for a fixture.
    private func makeStructure(_ fixture: Fixture) async throws -> KripkeStructureIterator<InMemoryStore> {
        switch fixture {
        case .generated:
            return try await KripkeStructureIterator(structure: KripkeStructureTestable.kripkeStructure)
        case .modeSelector:
            return try await KripkeStructureIterator(
                structure: KripkeStructureTestable.modeSelectorKripkeStructureOld
            )
        case .weak:
            return try await makeWeakStructure()
        case .constrainedPassing:
            return try await makeConstrainedStructure(failing: false)
        case .constrainedFailing:
            return try await makeConstrainedStructure(failing: true)
        }
    }

    /// Create a node.
    private func node(
        _ type: NodeType,
        entry: Bool,
        x: Bool,
        y: Bool,
        extra: [VariableName: SignalLiteral] = [:]
    ) -> Node {
        var properties: [VariableName: SignalLiteral] = [
            self.x: .boolean(value: x), self.y: .boolean(value: y),
        ]
        properties.merge(extra) { $1 }
        return Node(
            type: type,
            currentState: state,
            executeOnEntry: entry,
            nextState: state,
            properties: properties
        )
    }

    /// Create a structure with a cycle that cannot be reached from the initial state.
    private func makeWeakStructure() async throws -> KripkeStructureIterator<InMemoryStore> {
        let falseZ: [VariableName: SignalLiteral] = [z: .boolean(value: false)]
        let trueZ: [VariableName: SignalLiteral] = [z: .boolean(value: true)]
        let initial = node(.read, entry: true, x: true, y: false, extra: falseZ)
        let aNode = node(.write, entry: false, x: true, y: false, extra: falseZ)
        let bNode = node(.read, entry: false, x: true, y: false, extra: falseZ)
        let cNode = node(.read, entry: false, x: false, y: false, extra: falseZ)
        let dNode = node(.write, entry: false, x: true, y: false, extra: trueZ)
        return try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: bNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
    }

    /// Create a structure with time costs on its edges.
    private func makeConstrainedStructure(failing: Bool) async throws -> KripkeStructureIterator<
        InMemoryStore
    > {
        let aNode = node(.read, entry: true, x: true, y: false)
        let bNode = node(.write, entry: false, x: true, y: false)
        let cNode = node(.write, entry: false, x: !failing, y: true)
        let dNode = node(.read, entry: false, x: failing, y: false)
        return try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .oneus, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
    }

}

/// A kernel that counts the programs it runs.
private actor CountingKernel: LeafKernel {

    /// The kernel doing the work.
    private let base = ReferenceLeafKernel()

    /// The number of programs launched.
    private(set) var launched = 0

    /// Load the nodes.
    func load(table: LeafNodeTable) async throws {
        try await base.load(table: table)
    }

    /// Run the programs.
    func run(code: [Int32], requests: [Int32]) async throws -> [Int32] {
        launched += requests.count / 3
        return try await base.run(code: code, requests: requests)
    }

}

// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
