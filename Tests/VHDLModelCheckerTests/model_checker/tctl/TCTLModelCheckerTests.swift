// TCTLModelCheckerTests.swift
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

/// Test class for ``TCTLModelChecker``.
@Suite
struct TCTLModelCheckerTests {

    /// The iterator for the kripke structure.
    var iterator: KripkeStructureIterator<InMemoryStore>

    /// The model checker to use when verifying the specification.
    var checker: TCTLModelChecker<InMemoryDataStore>!

    /// Initialise the test data before every test.
    init() async throws {
        self.iterator = try await KripkeStructureIterator(structure: VHDLModelCheckerTests.kripkeStructure)
        // checker = TCTLModelChecker(store: try! SQLiteJobStore())
        // checker = TCTLModelChecker(store: try! SQLiteJobStore(path: FileManager.default.currentDirectoryPath + "/test.db"))
        self.checker = TCTLModelChecker(store: InMemoryDataStore())
    }

    // override func tearDown() {
    //     super.tearDown()
    //     let manager = FileManager.default
    //     _ = try? manager.removeItem(atPath: manager.currentDirectoryPath + "/test.db")
    // }

    @Test
    func testSimpleAlwaysNext() async throws {
        let specRaw = """
            // spec:language VHDL

            A X (currentState /= Initial)
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleAlwaysGlobal() async throws {
        let specRaw = """
            // spec:language VHDL

            A G failureCount < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard let error = rawError as? ModelCheckerError, case .internalError = error else {
            Issue.record("Got incorrect error!")
            return
        }
    }

    @Test
    func testIncorrectFailureCountAlwaysGlobal() async throws {
        let specRaw = """
            // spec:language VHDL

            A G \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleAlwaysFinally() async throws {
        let specRaw = """
            // spec:language VHDL

            A F failureCount < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard let error = rawError as? ModelCheckerError, case .internalError = error else {
            Issue.record("Got incorrect error!")
            return
        }
    }

    @Test
    func testSimpleAlwaysGlobalTrue() async throws {
        let specRaw = """
            // spec:language VHDL

            A G failureCount >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard let error = rawError as? ModelCheckerError, case .internalError = error else {
            Issue.record("Got incorrect error!")
            return
        }
    }

    @Test
    func testSimpleAlwaysFinallyTrue() async throws {
        let specRaw = """
            // spec:language VHDL

            A F failureCount >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard let error = rawError as? ModelCheckerError, case .internalError = error else {
            Issue.record("Got incorrect error!")
            return
        }
    }

    @Test
    func testSimpleAlwaysFinallyFailure() async throws {
        let specRaw = """
            // spec:language VHDL

            A F \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleAlwaysNextFailure() async throws {
        let specRaw = """
            // spec:language VHDL

            A X \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleAlwaysGlobalSuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            A G \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleAlwaysFinallySuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            A F \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleAlwaysNextSuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            A X \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleExistsGlobalSuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            E G \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleExistsFinallySuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            E F \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleExistsNextSuccess() async throws {
        let specRaw = """
            // spec:language VHDL

            E X \(VariableName.failureCount.rawValue) >= 0
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testSimpleExistsGlobalFailure() async throws {
        let specRaw = """
            // spec:language VHDL

            E G \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleExistsFinallyFailure() async throws {
        let specRaw = """
            // spec:language VHDL

            E F \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testSimpleExistsNextFailure() async throws {
        let specRaw = """
            // spec:language VHDL

            E X \(VariableName.failureCount.rawValue) < 0
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testModelCheckerBounds() async throws {
        let specRaw = """
            // spec:language VHDL

            {A X recoveryMode /= '1'}_{t < 1 ns}
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError, case .mismatchedConstraints = error
        else {
            Issue.record("Got incorrect error! \(rawError)")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testImplicationFails() async throws {
        let specRaw = """
            // spec:language VHDL

            A G recoveryMode = '1' -> A X recoveryMode /= '1'
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testImplication() async throws {
        let specRaw = """
            // spec:language VHDL

            A G recoveryMode = '1' -> A G recoveryMode = '1'
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testModelCheckerFails() async throws {
        let specRaw = """
            // spec:language VHDL

            A G recoveryMode = '1' -> {A X recoveryMode /= '1'}_{t < 2 us}
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .unsatisfied = error
            // case .unsatisfied(let branches, let expression, let base) = error
        else {
            if let error = rawError as? ModelCheckerError {
                Issue.record("Got incorrect error! Received \(error)")
            } else {
                Issue.record("Got incorrect error!")
            }
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed expression: \(expression.rawValue)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testModelCheckerFailsForTimeConstraint() async throws {
        let specRaw = """
            // spec:language VHDL

            {A X recoveryMode /= '1'}_{t < 100 ns}
            """
        let spec = Specification(rawValue: specRaw)!
        let rawError = await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }
        guard
            let error = rawError as? ModelCheckerError,
            case .mismatchedConstraints = error
        else {
            Issue.record("Got incorrect error!")
            return
        }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed constraint: \(constraint.rawValue)")
        // print("Current cost: \(cost)")
        // print("Branch nodes: \(branches.count)")
    }

    @Test
    func testModelCheckerFailsForImpliesTimeConstraint() async throws {
        let specRaw = """
            // spec:language VHDL

            A G (recoveryMode = '1' -> {A X recoveryMode = '1'}_{t < 100 ns})
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: (any Error).self) {
            try await checker.check(structure: iterator, specification: spec)
        }  //
        // guard
        //     let error = $0 as? ModelCheckerError,
        //     case .constraintViolation(let branches, let cost, let constraint) = error
        // else {
        //     XCTFail("Got incorrect error!")
        //     return
        // }
        // branches.forEach {
        //     print($0.description)
        // }
        // print("Failed constraint: \(constraint.rawValue)")
        // print("Current cost: \(cost)")
        // print("Branch nodes: \(branches.count)")
        // }
    }

    @Test
    func testModelCheckerSucceedsWithTimeConstraint() async throws {
        let specRaw = """
            // spec:language VHDL

            A G (recoveryMode = '1' -> {A X recoveryMode = '1'}_{t <= 1 us})
            """
        let spec = Specification(rawValue: specRaw)!
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testImpliesCycle() async throws {
        let specRaw = """
            // spec:language VHDL

            A G bootMode = '1' and bootSuccess = '1' -> {A F operationalMode = '1'}_{t <= 2 us}
            """
        let spec = Specification(rawValue: specRaw)!
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructureTestable.modeSelectorKripkeStructure
        )
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    @Test
    func testExistsUntil() async throws {
        let specRaw = """
            // spec:language VHDL

            A G operationalMode = '1' -> E operationalMode = '1' U bootMode = '1'
            """
        let spec = Specification(rawValue: specRaw)!
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructureTestable.modeSelectorKripkeStructureOld
        )
        await #expect(throws: Never.self) {
            try await checker.check(structure: iterator, specification: spec)
        }
    }

    // func testImpliesAnd() throws {
    //     let specRaw = """
    //     // spec:language VHDL

    //     A G operationalMode = '1' and operationFailure = '1' -> {A F timerOn = '1'}_{t <= 2 us}
    //     """
    //     let spec = Specification(rawValue: specRaw)!
    //     let iterator = KripkeStructureIterator(structure: KripkeStructureTestable.modeSelectorKripkeStructure)
    // }

    // func testLargeImpliesAnd() throws {
    //     let specRaw = """
    //     // spec:language VHDL

    //     A G (((bootMode = '1' and bootFailure = '1') and bootSuccess /= '1') -> {A F timerOn = '1'}_{t <= 2 us})
    //     """
    //     let spec = Specification(rawValue: specRaw)!
    //     let iterator = KripkeStructureIterator(structure: KripkeStructureTestable.modeSelectorKripkeStructure)
    // }

}

// swiftlint:enable function_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable implicitly_unwrapped_optional
// swiftlint:enable line_length
// swiftlint:enable missing_docs
// swiftlint:enable type_body_length
// swiftlint:enable file_length
