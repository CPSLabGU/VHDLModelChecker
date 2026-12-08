// ConstrainedStatementVerifyTests.swift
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

import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test class for `verify` function in `ConstrainedStatement` extensions.
@Suite
final class ConstrainedStatementVerifyTests: KripkeStructureTestable {

    /// Expected results for the relations `[lhs > rhs, lhs == rhs, lhs < rhs]`.
    private typealias Relations = [Bool]

    /// The details of a cost violation.
    private struct Violation {

        /// The node that caused the violation.
        let node: Node

        /// The cost that violated the constraint.
        let cost: Cost

        /// The constraint that was violated.
        let constraint: ConstrainedStatement

    }

    /// The kinds of statements ordered as `equal, greaterThan, greaterThanOrEqual, lessThan,
    /// lessThanOrEqual, notEqual`.
    private let builders: [(Constraint) -> ConstrainedStatement] = [
        { .equal(constraint: $0) },
        { .greaterThan(constraint: $0) },
        { .greaterThanOrEqual(constraint: $0) },
        { .lessThan(constraint: $0) },
        { .lessThanOrEqual(constraint: $0) },
        { .notEqual(constraint: $0) },
    ]

    /// The result is always false.
    private let never: Relations = [false, false, false]

    /// The result is always true.
    private let always: Relations = [true, true, true]

    /// The result is true when `lhs > rhs`.
    private let greater: Relations = [true, false, false]

    /// The result is true when `lhs >= rhs`.
    private let greaterOrEqual: Relations = [true, true, false]

    /// The result is true when `lhs < rhs`.
    private let less: Relations = [false, false, true]

    /// The result is true when `lhs <= rhs`.
    private let lessOrEqual: Relations = [false, true, true]

    /// The granularity used for the max and min tests.
    private let granularity = ScientificQuantity(amount: 1, unit: .us)

    /// Call parent initialiser.
    override init() {
        super.init()
    }

    /// Test the `constraint` computed property.
    @Test
    func testConstraint() {
        #expect(ConstrainedStatement.equal(constraint: constraint10us).constraint == constraint10us)
        #expect(ConstrainedStatement.greaterThan(constraint: constraint10us).constraint == constraint10us)
        #expect(ConstrainedStatement.lessThan(constraint: constraint10us).constraint == constraint10us)
        #expect(
            ConstrainedStatement.greaterThanOrEqual(constraint: constraint10us).constraint == constraint10us
        )
        #expect(ConstrainedStatement.lessThanOrEqual(constraint: constraint10us).constraint == constraint10us)
        #expect(ConstrainedStatement.notEqual(constraint: constraint10us).constraint == constraint10us)
    }

    /// Test that `verify` fails correctly for time.
    @Test
    func testFailingTime() {
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.lessThan(constraint: constraint10us)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.lessThanOrEqual(constraint: constraint10us)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.equal(constraint: constraint10us)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.notEqual(constraint: constraint100us)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.greaterThan(constraint: constraint200us)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.greaterThanOrEqual(constraint: constraint200us)
                .verify(node: failureCount2Node, cost: cost)
        }
    }

    /// Tests that `verify` fails correctly for energy.
    @Test
    func testFailingEnergy() {
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.lessThan(constraint: constraint10mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.lessThanOrEqual(constraint: constraint10mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.equal(constraint: constraint10mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.notEqual(constraint: constraint20mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.greaterThan(constraint: constraint200mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
        #expect(throws: (any Error).self) {
            try ConstrainedStatement.greaterThanOrEqual(constraint: constraint200mJ)
                .verify(node: failureCount2Node, cost: cost)
        }
    }

    /// Test that `verify` succeeds correctly for time.
    @Test
    func testSuccessTime() throws {
        try ConstrainedStatement.lessThan(constraint: constraint200us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.lessThanOrEqual(constraint: constraint200us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.equal(constraint: constraint100us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.notEqual(constraint: constraint10us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.greaterThan(constraint: constraint10us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.greaterThanOrEqual(constraint: constraint10us)
            .verify(node: failureCount2Node, cost: cost)
    }

    /// Test that `verify` succeeds correctly for energy.
    @Test
    func testSuccessEnergy() throws {
        try ConstrainedStatement.lessThan(constraint: constraint200mJ)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.lessThanOrEqual(constraint: constraint200mJ)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.equal(constraint: constraint20mJ)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.notEqual(constraint: constraint10mJ)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.greaterThan(constraint: constraint10mJ)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.greaterThanOrEqual(constraint: constraint10mJ)
            .verify(node: failureCount2Node, cost: cost)
    }

    /// Test `isTime` and `isEnergy`.
    @Test
    func testIsTimeAndIsEnergy() {
        for builder in builders {
            #expect(builder(constraint10us).isTime)
            #expect(!builder(constraint10us).isEnergy)
            #expect(!builder(constraint10mJ).isTime)
            #expect(builder(constraint10mJ).isEnergy)
        }
    }

    /// Test `isMaxGreaterThan` for every combination of statements.
    @Test
    func testIsMaxGreaterThan() {
        let expected: [[Relations]] = [
            [greater, never, never, greaterOrEqual, greater, never],
            [greater, never, never, greater, greaterOrEqual, never],
            [greater, never, never, greaterOrEqual, greater, never],
            [greater, never, never, greater, greater, never],
            [greater, never, never, greaterOrEqual, greater, never],
            [never, never, never, never, never, never],
        ]
        for (row, lhs) in builders.enumerated() {
            for (column, rhs) in builders.enumerated() {
                let result = relations({ $0.isMaxGreaterThan(value: $1) }, lhs: lhs, rhs: rhs)
                #expect(result == expected[row][column], "row \(row), column \(column)")
            }
        }
    }

    /// Test `isMinLessThan` for every combination of statements.
    @Test
    func testIsMinLessThan() {
        let expected: [[Relations]] = [
            [less, lessOrEqual, less, never, never, never],
            [less, less, less, never, never, never],
            [less, lessOrEqual, less, never, never, never],
            [always, always, always, never, never, never],
            [always, always, always, never, never, never],
            [always, always, always, always, always, always],
        ]
        for (row, lhs) in builders.enumerated() {
            for (column, rhs) in builders.enumerated() {
                let result = relations({ $0.isMinLessThan(value: $1) }, lhs: lhs, rhs: rhs)
                #expect(result == expected[row][column], "row \(row), column \(column)")
            }
        }
    }

    /// Test `max` for each type of statement.
    @Test
    func testMax() throws {
        let quantity = constraint10us.quantity
        // Order: equal, greaterThan, greaterThanOrEqual, lessThan, lessThanOrEqual, notEqual.
        let expected: [ScientificQuantity] = [quantity, .max, .max, quantity - granularity, quantity, .max]
        for (builder, value) in zip(builders, expected) {
            #expect(try builder(constraint10us).max(granularity: granularity) == value)
        }
    }

    /// Test `max` for a strict constraint that is smaller than or equal to the granularity.
    @Test
    func testMaxLessThanSmallerThanGranularity() throws {
        let one = Constraint.time(amount: 1, unit: .us)
        let statement = ConstrainedStatement.lessThan(constraint: one)
        #expect(try statement.max(granularity: granularity) == .zero)
        #expect(try statement.max(granularity: ScientificQuantity(amount: 10, unit: .us)) == .zero)
    }

    /// Test `max` throws for a strict constraint of zero.
    @Test
    func testMaxLessThanZeroThrows() {
        let zero = Constraint.time(amount: 0, unit: .us)
        #expect(throws: ModelCheckerError.internalError) {
            try ConstrainedStatement.lessThan(constraint: zero).max(granularity: granularity)
        }
    }

    /// Test `min` for each type of statement.
    @Test
    func testMin() throws {
        let quantity = constraint10us.quantity
        // Order: equal, greaterThan, greaterThanOrEqual, lessThan, lessThanOrEqual, notEqual.
        let expected: [ScientificQuantity] = [
            quantity, quantity + granularity, quantity, .zero, .zero, .zero,
        ]
        for (builder, value) in zip(builders, expected) {
            #expect(try builder(constraint10us).min(granularity: granularity) == value)
        }
    }

    /// Test `min` for `notEqual` constraints.
    @Test
    func testMinNotEqual() throws {
        let zero = Constraint.time(amount: 0, unit: .us)
        let notEqualZero = ConstrainedStatement.notEqual(constraint: zero)
        let notEqual10us = ConstrainedStatement.notEqual(constraint: constraint10us)
        #expect(try notEqualZero.min(granularity: granularity) == granularity)
        #expect(try notEqual10us.min(granularity: granularity) == .zero)
    }

    /// Test the boundaries of `verify` for time.
    @Test
    func testVerifyBoundaries() throws {
        try ConstrainedStatement.lessThanOrEqual(constraint: constraint100us)
            .verify(node: failureCount2Node, cost: cost)
        try ConstrainedStatement.greaterThanOrEqual(constraint: constraint100us)
            .verify(node: failureCount2Node, cost: cost)
        #expect(violation(of: .lessThan(constraint: constraint100us)) != nil)
        #expect(violation(of: .greaterThan(constraint: constraint100us)) != nil)
        #expect(violation(of: .notEqual(constraint: constraint100us)) != nil)
    }

    /// Test `verify` reports the node, cost and constraint that caused the violation.
    @Test
    func testVerifyViolationDetails() {
        let timeStatement = ConstrainedStatement.lessThan(constraint: constraint10us)
        let timeViolation = violation(of: timeStatement)
        #expect(timeViolation?.node == failureCount2Node)
        #expect(timeViolation?.cost == cost)
        #expect(timeViolation?.constraint == timeStatement)
        let energyStatement = ConstrainedStatement.greaterThan(constraint: constraint200mJ)
        let energyViolation = violation(of: energyStatement)
        #expect(energyViolation?.node == failureCount2Node)
        #expect(energyViolation?.cost == cost)
        #expect(energyViolation?.constraint == energyStatement)
    }

    /// Evaluate a comparison for the three relations of `lhs` to `rhs`.
    private func relations(
        _ compare: (ConstrainedStatement, ConstrainedStatement) -> Bool,
        lhs: (Constraint) -> ConstrainedStatement,
        rhs: (Constraint) -> ConstrainedStatement
    ) -> Relations {
        [
            compare(lhs(constraint100us), rhs(constraint10us)),
            compare(lhs(constraint10us), rhs(constraint10us)),
            compare(lhs(constraint10us), rhs(constraint100us)),
        ]
    }

    /// Get the violation from verifying a statement, if there is one.
    private func violation(of statement: ConstrainedStatement) -> Violation? {
        do {
            try statement.verify(node: failureCount2Node, cost: cost)
            return nil
        } catch VerificationError.costViolation(let node, let cost, let constraint) {
            return Violation(node: node, cost: cost, constraint: constraint)
        } catch {
            return nil
        }
    }

}
