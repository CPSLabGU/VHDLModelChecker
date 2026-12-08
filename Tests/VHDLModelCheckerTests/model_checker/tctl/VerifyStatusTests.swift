// // VerifyStatusTests.swift
// // VHDLModelChecker
// //
// // Created by Morgan McColl.
// // Copyright © 2024 Morgan McColl. All rights reserved.
// //
// // Redistribution and use in source and binary forms, with or without
// // modification, are permitted provided that the following conditions
// // are met:
// //
// // 1. Redistributions of source code must retain the above copyright
// //    notice, this list of conditions and the following disclaimer.
// //
// // 2. Redistributions in binary form must reproduce the above
// //    copyright notice, this list of conditions and the following
// //    disclaimer in the documentation and/or other materials
// //    provided with the distribution.
// //
// // 3. All advertising materials mentioning features or use of this
// //    software must display the following acknowledgement:
// //
// //    This product includes software developed by Morgan McColl.
// //
// // 4. Neither the name of the author nor the names of contributors
// //    may be used to endorse or promote products derived from this
// //    software without specific prior written permission.
// //
// // THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
// // "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
// // LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
// // A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER
// // OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// // EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
// // PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
// // PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
// // LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
// // NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// // SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
// //
// // -----------------------------------------------------------------------
// // This program is free software; you can redistribute it and/or
// // modify it under the above terms or under the terms of the GNU
// // General Public License as published by the Free Software Foundation;
// // either version 2 of the License, or (at your option) any later version.
// //
// // This program is distributed in the hope that it will be useful,
// // but WITHOUT ANY WARRANTY; without even the implied warranty of
// // MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// // GNU General Public License for more details.
// //
// // You should have received a copy of the GNU General Public License
// // along with this program; if not, see http://www.gnu.org/licenses/
// // or write to the Free Software Foundation, Inc., 51 Franklin Street,
// // Fifth Floor, Boston, MA  02110-1301, USA.

import Foundation
import TCTLParser
import Testing
@testable import VHDLModelChecker
import VHDLParsing

/// Test suite for ``VerifyStatus``.
@Suite
struct VerifyStatusTests {

    // swiftlint:disable force_unwrapping

    /// An expression used in the tests.
    let expression = TCTLParser.Expression(rawValue: "A G x = true")!

    /// A revisit expression used in the tests.
    let revisit = RevisitExpression.required(
        expression: TCTLParser.Expression(rawValue: "y = true")!
    )

    // swiftlint:enable force_unwrapping

    /// A constraint used in the tests.
    let constraints = [
        ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 10, unit: .us)),
        ConstrainedStatement.greaterThan(constraint: Constraint.energy(amount: 15, unit: .uJ)),
    ]

    /// All statuses under test.
    var statuses: [VerifyStatus] {
        [
            .successor(expression: expression),
            .revisitting(expression: expression, precondition: revisit),
            .addConstraints(expression: expression, constraints: constraints),
        ]
    }

    /// Test the description of a successor.
    @Test
    func successorDescription() {
        let status = VerifyStatus.successor(expression: expression)
        #expect(status.description == "successor(" + expression.rawValue + ")")
    }

    /// Test the description of a revisitting status.
    @Test
    func revisittingDescription() {
        let status = VerifyStatus.revisitting(expression: expression, precondition: revisit)
        #expect(status.description == "revisitting(" + expression.rawValue + ", " + revisit.description + ")")
    }

    /// Test the description of an addConstraints status.
    @Test
    func addConstraintsDescription() {
        let status = VerifyStatus.addConstraints(expression: expression, constraints: constraints)
        #expect(
            status.description
                == ("addConstraints(" + expression.rawValue + ", " + constraints.description
                    + ")")
        )
    }

    /// Test the description of an addConstraints status with no constraints.
    @Test
    func addConstraintsEmptyDescription() {
        let status = VerifyStatus.addConstraints(expression: expression, constraints: [])
        #expect(status.description == "addConstraints(" + expression.rawValue + ", [])")
    }

    /// Test that `isSuccessor` is only true for successors.
    @Test
    func isSuccessor() {
        #expect(statuses.map(\.isSuccessor) == [true, false, false])
    }

    /// Test that `isRevisitting` is only true for revisitting statuses.
    @Test
    func isRevisitting() {
        #expect(statuses.map(\.isRevisitting) == [false, true, false])
    }

    /// Test equality and hashing.
    @Test
    func equalityAndHashing() {
        // swiftlint:disable:next force_unwrapping
        let other = TCTLParser.Expression(rawValue: "E F y = true")!
        for (index, status) in statuses.enumerated() {
            #expect(status == statuses[index])
            #expect(Set([status, statuses[index]]).count == 1)
            for (otherIndex, otherStatus) in statuses.enumerated() where otherIndex != index {
                #expect(status != otherStatus)
            }
        }
        #expect(VerifyStatus.successor(expression: expression) != .successor(expression: other))
        #expect(
            VerifyStatus.revisitting(expression: expression, precondition: revisit)
                != .revisitting(expression: expression, precondition: .skip(expression: other))
        )
        #expect(
            VerifyStatus.addConstraints(expression: expression, constraints: constraints)
                != .addConstraints(expression: expression, constraints: [])
        )
    }

    /// Test that all statuses survive an encode/decode round trip.
    @Test
    func codableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for status in statuses {
            let data = try encoder.encode(status)
            #expect(try decoder.decode(VerifyStatus.self, from: data) == status)
        }
    }

}
