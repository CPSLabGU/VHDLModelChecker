// TCTLModelCheckerConstraintsTests.swift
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

// swiftlint:disable file_length
// swiftlint:disable type_body_length
// swiftlint:disable missing_docs
// swiftlint:disable line_length
// swiftlint:disable implicitly_unwrapped_optional
// swiftlint:disable force_unwrapping
// swiftlint:disable function_body_length

@Suite
struct TCTLModelCheckerConstraintsTests {

    let a = VariableName(rawValue: "A")!

    let x = VariableName(rawValue: "x")!

    let y = VariableName(rawValue: "y")!

    let z = VariableName(rawValue: "z")!

    // MARK: Always Global

    @Test
    func testConstraintsAlwaysFutureGlobalPassesSimple() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            {A G x = true}_{t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureGlobalPassesOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A G x = true}_{E > 5 uJ, t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureGlobalFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            {A G x = true}_{t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureGlobalFailsOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A G x = true}_{E > 15 uJ, t <= 10 us, t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
        guard let error = rawError as? ModelCheckerError else {
            Issue.record("Expected ModelCheckerError")
            return
        }
        guard case .mismatchedConstraints(let constraints) = error else {
            Issue.record("Expected mismatchedConstraints ModelCheckerError, got \(error)")
            return
        }
        #expect(constraints.isEmpty)  // == [
        // ConstrainedStatement.greaterThan(constraint: Constraint.energy(amount: 15, unit: .uJ)),
        // ConstrainedStatement.lessThanOrEqual(constraint: Constraint.time(amount: 10, unit: .us)),
        // ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 2, unit: .us))
        // ]
    }

    // MARK: Always Finally

    @Test
    func testConstraintsAlwaysFutureFinallyPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFailsBadBranch() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyPassesOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .tenuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{E > 5 uJ, t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFailsBadBranchOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .tenuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{E > 5 uJ, t <= 1 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFailsOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .tenuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .tenuJ))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A F x = true}_{t < 10 us, E > 15 uJ, t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
        guard let error = rawError as? ModelCheckerError else {
            Issue.record("Expected ModelCheckerError")
            return
        }
        guard case .mismatchedConstraints(let constraints) = error else {
            Issue.record("Expected mismatchedConstraints ModelCheckerError, got \(error)")
            return
        }
        #expect(constraints.isEmpty)  // ==
        // [
        // ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 10, unit: .us)),
        // ConstrainedStatement.greaterThan(constraint: Constraint.energy(amount: 15, unit: .uJ)),
        // ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 2, unit: .us))
        // ]
    }

    // MARK: Always Next

    @Test
    func testConstraintsAlwaysFutureNextPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t >= 0 us, t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextFailsWithBadBranch() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t < 1500 ns}

            {A X x = true}_{t >= 0 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextPassesOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .twentyuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t <= 2 us, E > 5 uJ, E <= 20 uJ}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextFailsUnsatisfiedOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .twentyuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t <= 2 us, E > 5 uJ, E <= 20 uJ}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextFailsBadBranchOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .twentyuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t <= 2 us, E > 5 uJ, E < 20 uJ}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t < 1500 ns}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureNextFailsOverlappingWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .tenuJ)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .twentyuJ)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A X x = true}_{t <= 2 us, E > 20 uJ}
            """
        let specification = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
        guard let error = rawError as? ModelCheckerError else {
            Issue.record("Expected ModelCheckerError")
            return
        }
        guard case .mismatchedConstraints(let constraints) = error else {
            Issue.record("Expected mismatchedConstraints ModelCheckerError, got \(error)")
            return
        }
        #expect(constraints.isEmpty)  // ==
        // [
        // ConstrainedStatement.lessThanOrEqual(constraint: Constraint.time(amount: 2, unit: .us)),
        // ConstrainedStatement.greaterThan(constraint: Constraint.energy(amount: 20, unit: .uJ))
        // ]
    }

    // MARK: Always Until

    @Test
    func testConstraintsAlwaysFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL
            {A x = true U y = true}_{t <= 3 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFailsUnsatisfied() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL
            {A x = true U y = true}_{t <= 3 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFailsBadBranch() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true U y = true}_{t < 1500 ns}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFailsBadSubBranch() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true), z: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .zero, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true U y = true}_{t < 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
        guard let error = rawError as? ModelCheckerError else {
            Issue.record("Expected ModelCheckerError")
            return
        }
        guard case .unsatisfied(let branch, let expression, let base) = error else {
            Issue.record("Expected unsatisfied ModelCheckerError, got \(error)")
            return
        }
        #expect(branch == [aNode])
        #expect(expression == Expression(rawValue: "y = true"))
        #expect(base == Expression(rawValue: "A x = true U y = true"))
    }

    @Test
    func testConstraintsLowerAlwaysFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true U y = true}_{t >= 3 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true U y = true}_{t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Always Weak

    @Test
    func testConstraintsAlwaysFutureWeakPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true W y = true}_{t < 1500 ns}

            {A x = true W y = true}_{t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConstraintsAlwaysFutureWeakFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {A x = true W y = true}_{t <= 2 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Next

    @Test
    func testConstraintsEventuallyFutureNextPassesWithBadBranch() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [
                        Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero)),
                        Edge(target: cNode, cost: Cost(time: .twous, energy: .zero)),
                    ],
                    bNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    cNode: [Edge(target: dNode, cost: Cost(time: .twous, energy: .zero))],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            {E X x = true}_{t < 1500 ns}

            {E X x = true}_{t >= 0 us}
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Zero-cost cycles below a window

    /// A structure where a zero-cost cycle is reachable before the window opens.
    ///
    /// - Parameters:
    ///   - hasExit: Whether the cycle can leave into the window.
    ///   - exitHolds: Whether `x` holds in the node that the cycle leaves into.
    private func zeroCostCycleStructure(
        hasExit: Bool = true,
        exitHolds: Bool = true
    ) async throws -> KripkeStructureIterator<InMemoryStore> {
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: exitHolds), y: .boolean(value: false)]
        )
        var bEdges = [Edge(target: bNode, cost: .zero)]
        if hasExit {
            bEdges.append(
                Edge(target: cNode, cost: Cost(time: ScientificQuantity(amount: 3, unit: .us), energy: .zero))
            )
        }
        return try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: Cost(time: .oneus, energy: .zero))],
                    bNode: bEdges,
                    cNode: [Edge(target: cNode, cost: Cost(time: .oneus, energy: .zero))],
                ],
                initialStates: [aNode]
            )
        )
    }

    @Test
    func testZeroCostCycleBelowWindowPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A G x = true}_{t >= 4 us}"
        )!
        await #expect(throws: Never.self) {
            try await checker.check(
                structure: self.zeroCostCycleStructure(),
                specification: specification
            )
        }
    }

    @Test
    func testZeroCostCycleBelowWindowStillChecksTheWindow() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A G x = true}_{t >= 4 us}"
        )!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(
                structure: self.zeroCostCycleStructure(exitHolds: false),
                specification: specification
            )
        }
        guard case .unsatisfied = rawError as? ModelCheckerError else {
            Issue.record("Expected unsatisfied ModelCheckerError, got \(String(describing: rawError))")
            return
        }
    }

    // MARK: Quantified operands in a window

    /// A structure where `x` holds until two steps after the start.
    ///
    /// The first node costs `3 us` to leave and the second `1 us`, so only the second node is within
    /// `3 us` of the start and the third node is outside the window.
    private func quantifiedOperandStructure() async throws -> KripkeStructureIterator<InMemoryStore> {
        func node(_ state: String, x: Bool) -> Node {
            let name = VariableName(rawValue: state)!
            return Node(
                type: .read,
                currentState: name,
                executeOnEntry: false,
                nextState: name,
                properties: [self.x: .boolean(value: x), y: .boolean(value: true)]
            )
        }
        let first = node("S0", x: true)
        let second = node("S1", x: true)
        let third = node("S2", x: false)
        let threeus = Cost(time: ScientificQuantity(amount: 3, unit: .us), energy: .zero)
        let oneus = Cost(time: .oneus, energy: .zero)
        return try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [first, second, third],
                edges: [
                    first: [Edge(target: second, cost: threeus)],
                    second: [Edge(target: third, cost: oneus)],
                    third: [Edge(target: third, cost: oneus)],
                ],
                initialStates: [first]
            )
        )
    }

    /// The constraint only applies to the `A X`, so the operand is checked beyond the window.
    ///
    /// Every node within `3 us` of the start is followed by a node where `A G x = true` must hold. That
    /// does not hold at the second node because the path leaves the window and reaches a node without `x`.
    @Test
    func testQuantifiedOperandOfNextIsNotConstrained() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A X A G x = true}_{t <= 3 us}"
        )!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(
                structure: self.quantifiedOperandStructure(),
                specification: specification
            )
        }
        guard case .unsatisfied = rawError as? ModelCheckerError else {
            Issue.record("Expected unsatisfied ModelCheckerError, got \(String(describing: rawError))")
            return
        }
    }

    /// The operand of the `A X` holds when the path stays within the property.
    @Test
    func testQuantifiedOperandOfNextHolds() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A X A F x = false}_{t <= 3 us}"
        )!
        await #expect(throws: Never.self) {
            try await checker.check(
                structure: self.quantifiedOperandStructure(),
                specification: specification
            )
        }
    }

    // MARK: Unconstrained costs in a window

    /// A cost that is not constrained does not make the same state look new each time it is reached.
    ///
    /// The node can only loop and the loop costs energy but no time, so the time window never opens. The
    /// energy is not constrained, so the energy accumulated by the loop has to be ignored when recognising
    /// that the node has been visited.
    @Test
    func testUnconstrainedCostDoesNotPreventCycleDetection() async throws {
        let node = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [node],
                edges: [node: [Edge(target: node, cost: Cost(time: .zero, energy: .tenuJ))]],
                initialStates: [node]
            )
        )
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A G x = true}_{t >= 2 us}"
        )!
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Negated operands inside a window

    /// A negated operand of a quantifier in a window is evaluated at the same node for several costs.
    ///
    /// The nodes cost `3 us` and `1 us` to leave, so the operand `!(x = true)` is reached at the same node
    /// at different accumulated costs. Every path satisfies the `A U`, so its negation must fail.
    @Test
    func testNegatedOperandInWindowCompletesTheSession() async throws {
        let n0 = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let n1 = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let threeus = Cost(time: ScientificQuantity(amount: 3, unit: .us), energy: .zero)
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [n0, n1],
                edges: [
                    n0: [Edge(target: n1, cost: threeus), Edge(target: n0, cost: threeus)],
                    n1: [Edge(target: n0, cost: Cost(time: .oneus, energy: .zero))],
                ],
                initialStates: [n0, n1]
            )
        )
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n!{A x = true U !(x = true)}_{t > 4 us}"
        )!
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
        guard case .unsatisfied = rawError as? ModelCheckerError else {
            Issue.record("Expected unsatisfied ModelCheckerError, got \(String(describing: rawError))")
            return
        }
    }

    @Test
    func testZeroCostCycleThatNeverReachesWindowPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let specification = Specification(
            rawValue: "// spec:language VHDL\n\n{A F y = false}_{t >= 4 us}"
        )!
        await #expect(throws: Never.self) {
            try await checker.check(
                structure: self.zeroCostCycleStructure(hasExit: false),
                specification: specification
            )
        }
    }

}

// swiftlint:enable function_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable implicitly_unwrapped_optional
// swiftlint:enable line_length
// swiftlint:enable missing_docs
// swiftlint:enable type_body_length
// swiftlint:enable file_length
