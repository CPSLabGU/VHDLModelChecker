// TCTLModelCheckerGlobalTests.swift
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
struct TCTLModelCheckerGlobalTests {

    let a = VariableName(rawValue: "A")!

    let x = VariableName(rawValue: "x")!

    let y = VariableName(rawValue: "y")!

    let z = VariableName(rawValue: "z")!

    // MARK: Always Global.

    @Test
    func testAlwaysFutureGlobalPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testAlwaysFutureGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Always Finally.

    @Test
    func testAlwaysFutureFinallyPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFinallyPassesWithoutNegation() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A F x = false
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFinallyPassesWithNegation() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A F x = false
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFutureFinallyFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Always Next.

    @Test
    func testAlwaysFutureNextPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysNextGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFutureNextNextPasses() async throws {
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
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: cNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                    dNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A X A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysNextNextGlobalFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: cNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                    dNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A X A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Always Until.

    @Test
    func testAlwaysFutureUntilPasses() async throws {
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
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Always Weak.

    @Test
    func testAlwaysFutureWeakPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testAlwaysFutureWeakFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            A x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Global.

    @Test
    func testEventuallyFutureGlobalPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testEventuallyFutureGlobalFails() async throws {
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
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                    dNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Finally.

    @Test
    func testEventuallyFutureFinallyPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testEventuallyFutureFinallyFails() async throws {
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
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Next.

    @Test
    func testEventuallyFutureNextPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testEventuallyFutureNextFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Weak.

    @Test
    func testEventuallyFutureWeakPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            E x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testEventuallyFutureWeakFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Eventually Until.

    @Test
    func testEventuallyFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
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
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: bNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testEventuallyFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            E x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Negation.

    @Test
    func testNegationOnAlwaysFutureGlobalPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureFinallyPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureFinallyFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureNextPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysNextGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureUntilPasses() async throws {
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
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureWeakPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnAlwaysFutureWeakFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! A x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }
    @Test
    func testNegationOnEventuallyFutureGlobalPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureGlobalFails() async throws {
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
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E G x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureFinallyPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureFinallyFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E F x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureNextPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureNextFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E X x = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureWeakPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            ! E x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureWeakFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E x = true W y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: bNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testNegationOnEventuallyFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            ! E x = true U y = true
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Disjunction.

    @Test
    func testDisjunctionOnAlwaysFutureGlobalPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A G x = true) V (A G x = true)

            (A G x = false) V (A G x = true)

            (A G x = true) V (A G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A G x = false) V (A G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureFinallyPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A F x = true) V (A F x = true)

            (A F x = true) V (A F x = false)

            (A F x = false) V (A F x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureFinallyFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A F x = false) V (A F x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureNextPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A X x = true) V (A X x = true)

            (A X x = false) V (A X x = true)

            (A X x = true) V (A X x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysNextGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A X x = false) V (A X x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureUntilPasses() async throws {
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
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = true U y = true) V (A x = true U y = true)

            (A x = false U y = true) V (A x = true U y = true)

            (A x = true U y = true) V (A x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = false U y = true) V (A x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureWeakPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = true W y = true) V (A x = true W y = true)

            (A x = false W y = true) V (A x = true W y = true)

            (A x = true W y = true) V (A x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnAlwaysFutureWeakFails() async throws {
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
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = false W y = true) V (A x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Disjunction - Eventually.

    @Test
    func testDisjunctionOnEventuallyFutureGlobalPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E G x = true) V (E G x = true)

            (E G x = false) V (E G x = true)

            (E G x = true) V (E G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureGlobalFails() async throws {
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
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E G x = false) V (E G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureFinallyPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E F x = true) V (E F x = true)

            (E F x = false) V (E F x = true)

            (E F x = true) V (E F x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureFinallyFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E F x = false) V (E F x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureWeakPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            (E x = true W y = true) V (E x = true W y = true)

            (E x = false W y = true) V (E x = true W y = true)

            (E x = true W y = true) V (E x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureWeakFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = false W y = true) V (E x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: bNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = true U y = true) V (E x = true U y = true)

            (E x = false U y = true) V (E x = true U y = true)

            (E x = true U y = true) V (E x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testDisjunctionOnEventuallyFutureUntilFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = false U y = true) V (E x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Conjunction.

    @Test
    func testConjunctionOnAlwaysFutureGlobalPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A G x = true) ^ (A G x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A G x = false) ^ (A G x = true)

            (A G x = true) ^ (A G x = false)

            (A G x = false) ^ (A G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureFinallyPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A F x = true) ^ (A F x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureFinallyFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A F x = true) ^ (A F x = false)

            (A F x = false) ^ (A F x = true)

            (A F x = false) ^ (A F x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureNextPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A X x = true) ^ (A X x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysNextGlobalFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A X x = false) ^ (A X x = true)

            (A X x = true) ^ (A X x = false)

            (A X x = false) ^ (A X x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureUntilPasses() async throws {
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
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let cNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = true U y = true) ^ (A x = true U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureUntilFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = false U y = true) V (A x = true U y = true)

            (A x = true U y = true) V (A x = false U y = true)

            (A x = false U y = true) V (A x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnAlwaysFutureWeakPasses() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = true W y = true) ^ (A x = true W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConjunctionOnAlwaysFutureWeakFails() async throws {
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (A x = false W y = true) ^ (A x = true W y = true)

            (A x = true W y = true) ^ (A x = false W y = true)

            (A x = false W y = true) ^ (A x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    // MARK: Conjunction - Eventually.

    @Test
    func testConjunctionOnEventuallyFutureGlobalPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E G x = true) ^ (E G x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConjunctionOnEventuallyFutureGlobalFails() async throws {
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
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode, dNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [aNode, dNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E G x = false) ^ (E G x = true)

            (E G x = true) ^ (E G x = false)

            (E G x = false) ^ (E G x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnEventuallyFutureFinallyPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E F x = true) ^ (E F x = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConjunctionOnEventuallyFutureFinallyFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: true)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode, cNode, dNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: dNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: dNode, cost: .zero)],
                    dNode: [Edge(target: cNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E F x = false) ^ (E F x = true)

            (E F x = true) ^ (E F x = false)

            (E F x = false) ^ (E F x = false)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnEventuallyFutureWeakPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let cNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
        )
        let dNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false), z: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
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
        let specRaw = """
            // spec:language VHDL

            (E x = true W y = true) ^ (E x = true W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConjunctionOnEventuallyFutureWeakFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = true W y = true) ^ (E x = false W y = true)

            (E x = false W y = true) ^ (E x = true W y = true)

            (E x = false W y = true) ^ (E x = false W y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
        }
    }

    @Test
    func testConjunctionOnEventuallyFutureUntilPasses() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let initial = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let aNode = Node(
            type: .write,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: true), y: .boolean(value: false)]
        )
        let bNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: false,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: true)]
        )
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [initial, aNode, bNode],
                edges: [
                    initial: [Edge(target: aNode, cost: .zero), Edge(target: bNode, cost: .zero)],
                    aNode: [Edge(target: bNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [initial]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = true U y = true) ^ (E x = true U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) { try await checker.check(structure: iterator, specification: specification) }
    }

    @Test
    func testConjunctionOnEventuallyFutureUntilFails() async throws {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        let aNode = Node(
            type: .read,
            currentState: a,
            executeOnEntry: true,
            nextState: a,
            properties: [x: .boolean(value: false), y: .boolean(value: false), z: .boolean(value: false)]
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
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [aNode, bNode, cNode],
                edges: [
                    aNode: [Edge(target: bNode, cost: .zero), Edge(target: cNode, cost: .zero)],
                    bNode: [Edge(target: aNode, cost: .zero)],
                    cNode: [Edge(target: aNode, cost: .zero)],
                ],
                initialStates: [aNode]
            )
        )
        let specRaw = """
            // spec:language VHDL

            (E x = false U y = true) ^ (E x = true U y = true)

            (E x = true U y = true) ^ (E x = false U y = true)

            (E x = false U y = true) ^ (E x = false U y = true)
            """
        let specification = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: specification)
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
