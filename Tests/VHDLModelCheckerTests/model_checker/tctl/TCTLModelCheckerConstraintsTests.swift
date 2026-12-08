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
    func testConstraintsAlwaysFutureGlobalPassesSimple() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureGlobalPassesOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureGlobalFails() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureGlobalFailsOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureFinallyPasses() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFailsBadBranch() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureFinallyPassesOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureFinallyFailsBadBranchOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureFinallyFails() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureFinallyFailsOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextPasses() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureNextFailsWithBadBranch() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextPassesOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextFailsUnsatisfiedOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextFailsBadBranchOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextFails() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureNextFailsOverlappingWindow() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureUntilPasses() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFailsUnsatisfied() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureUntilFailsBadBranch() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureUntilFailsBadSubBranch() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsLowerAlwaysFutureUntilPasses() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureUntilFails() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsAlwaysFutureWeakPasses() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConstraintsAlwaysFutureWeakFails() async {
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
        let iterator = KripkeStructureIterator(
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
    func testConstraintsEventuallyFutureNextPassesWithBadBranch() async {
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
        let iterator = KripkeStructureIterator(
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
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

}

// swiftlint:enable function_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable implicitly_unwrapped_optional
// swiftlint:enable line_length
// swiftlint:enable missing_docs
// swiftlint:enable type_body_length
// swiftlint:enable file_length
