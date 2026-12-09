// FormulaPlan.swift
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
import VHDLKripkeStructures

/// The bounds on one kind of accumulated cost.
struct PlanBound: Hashable, Sendable {

    /// The symbol of the cost, such as `t` for time.
    let symbol: ConstraintSymbol

    /// The smallest accumulated cost at which the expression is evaluated.
    let minimum: ScientificQuantity

    /// The largest accumulated cost at which the expression is evaluated.
    ///
    /// This is `ScientificQuantity.max` when there is no upper bound.
    let maximum: ScientificQuantity

}

/// The window of accumulated cost in which a quantified expression is evaluated.
///
/// An expression is evaluated where every kind of cost is within its bounds.
struct PlanWindow: Hashable, Sendable {

    /// The bounds of every kind of cost that is constrained, ordered by symbol.
    let bounds: [PlanBound]

}

/// A quantified expression evaluated within a window of accumulated cost.
///
/// Operands are indexes of earlier operations in the plan. The operands are not themselves constrained.
struct WindowedOperation: Hashable, Sendable {

    /// The kind of quantified expression.
    enum Kind: Hashable, Sendable {

        /// `A X`.
        case next(Int)

        /// `A G`.
        case globally(Int)

        /// `A F`.
        case finally(Int)

        /// `A [lhs U rhs]`.
        case until(Int, Int)

        /// `A [lhs W rhs]`.
        case weak(Int, Int)

    }

    /// The kind of quantified expression.
    let kind: Kind

    /// The window.
    let window: PlanWindow

}

/// An operation in a ``FormulaPlan``.
///
/// Operands are indexes of earlier operations in the plan.
enum PlanOperation: Hashable, Sendable {

    /// A set that is either empty or contains every node.
    case constant(Bool)

    /// A quantified expression evaluated within a window.
    case windowed(WindowedOperation)

    /// The set of nodes satisfying a language expression.
    case leaf(LanguageExpression)

    /// Negation.
    case not(Int)

    /// Conjunction.
    case and(Int, Int)

    /// Disjunction.
    case or(Int, Int)

    /// Implication.
    case implies(Int, Int)

    /// Equivalence.
    case equivalence(Int, Int)

    /// `A X`: every successor satisfies the operand.
    case allNext(Int)

    /// `A G`: every node on every path satisfies the operand.
    case allGlobally(Int)

    /// `A F`: every path reaches a node satisfying the operand.
    case allFinally(Int)

    /// `A [lhs U rhs]`: every path reaches `rhs`, and `lhs` holds until it does.
    case allUntil(Int, Int)

    /// `A [lhs W rhs]`: `lhs` holds until `rhs` does, or forever.
    case allWeak(Int, Int)

    /// The indexes of the operations this operation depends on.
    var operands: [Int] {
        switch self {
        case .leaf, .constant:
            return []
        case .windowed(let operation):
            switch operation.kind {
            case .next(let operand), .globally(let operand), .finally(let operand):
                return [operand]
            case .until(let lhs, let rhs), .weak(let lhs, let rhs):
                return [lhs, rhs]
            }
        case .not(let operand), .allNext(let operand), .allGlobally(let operand),
            .allFinally(let operand):
            return [operand]
        case .and(let lhs, let rhs), .or(let lhs, let rhs), .implies(let lhs, let rhs),
            .equivalence(let lhs, let rhs), .allUntil(let lhs, let rhs), .allWeak(let lhs, let rhs):
            return [lhs, rhs]
        }
    }

}

/// A normalised TCTL expression flattened into a list of shared subformulas.
///
/// Every operation appears once, after its operands, so that a plan can be evaluated by a single pass
/// that computes the set of nodes satisfying each operation. Only unconstrained expressions that have been
/// normalised into `A` form are supported.
struct FormulaPlan: Sendable {

    /// The operations, in evaluation order.
    private(set) var operations: [PlanOperation] = []

    /// The index of the operation computing the whole expression.
    private(set) var root = 0

    /// The indexes of each operation.
    private var indexes: [PlanOperation: Int] = [:]

    /// The language expressions that the plan evaluates.
    var leaves: [LanguageExpression] {
        operations.compactMap {
            if case .leaf(let expression) = $0 {
                return expression
            }
            return nil
        }
    }

    /// The granularity of every kind of cost, used to turn constraints into bounds.
    private var granularities: [ConstraintSymbol: ScientificQuantity] = [:]

    /// Create a plan.
    /// - Parameters:
    ///   - expression: A normalised expression.
    ///   - granularities: The granularity of every kind of cost in the structure being verified. These
    ///     are required to evaluate constrained expressions.
    /// - Returns: `nil` if the expression uses features that are not supported yet, such as a constraint
    ///   that is not equal to a value.
    init?(expression: TCTLParser.Expression, granularities: [ConstraintSymbol: ScientificQuantity] = [:]) {
        self.granularities = granularities
        guard let root = index(of: expression) else {
            return nil
        }
        self.root = root
    }

    /// Add the operations of an expression.
    private mutating func index(of expression: TCTLParser.Expression) -> Int? {
        switch expression {
        case .language(let expression):
            return add(.leaf(expression))
        case .precedence(let expression):
            return index(of: expression)
        case .not(let expression):
            return index(of: expression).map { add(.not($0)) }
        case .conjunction(let lhs, let rhs):
            return binary(lhs, rhs) { .and($0, $1) }
        case .disjunction(let lhs, let rhs):
            return binary(lhs, rhs) { .or($0, $1) }
        case .implies(let lhs, let rhs):
            return binary(lhs, rhs) { .implies($0, $1) }
        case .equivalence(let lhs, let rhs):
            return binary(lhs, rhs) { .equivalence($0, $1) }
        case .quantified(let expression):
            guard case .always(let path) = expression else {
                return nil
            }
            return index(of: path)
        case .constrained(let constrained):
            return index(of: constrained)
        }
    }

    /// Add the operations of a constrained expression.
    private mutating func index(of constrained: ConstrainedExpression) -> Int? {
        guard
            case .always(let path) = constrained.expression,
            !constrained.constraints.contains(where: { $0.isNotEqual }),
            let minimums = try? constrained.minimums(granularities: granularities),
            let maximums = try? constrained.maximums(granularities: granularities)
        else {
            return nil
        }
        let symbols = Set(minimums.keys).union(maximums.keys)
        guard !symbols.isEmpty else {
            return nil
        }
        let bounds = symbols.sorted()
            .map {
                PlanBound(symbol: $0, minimum: minimums[$0] ?? .zero, maximum: maximums[$0] ?? .max)
            }
        guard bounds.allSatisfy({ $0.minimum <= $0.maximum }) else {
            return add(.constant(false))
        }
        let window = PlanWindow(bounds: bounds)
        let kind: WindowedOperation.Kind
        switch path {
        case .next(let expression):
            guard let operand = index(of: expression) else {
                return nil
            }
            kind = .next(operand)
        case .globally(let expression):
            guard let operand = index(of: expression) else {
                return nil
            }
            kind = .globally(operand)
        case .finally(let expression):
            guard let operand = index(of: expression) else {
                return nil
            }
            kind = .finally(operand)
        case .until(let lhs, let rhs):
            guard let lhs = index(of: lhs), let rhs = index(of: rhs) else {
                return nil
            }
            kind = .until(lhs, rhs)
        case .weak(let lhs, let rhs):
            guard let lhs = index(of: lhs), let rhs = index(of: rhs) else {
                return nil
            }
            kind = .weak(lhs, rhs)
        }
        return add(.windowed(WindowedOperation(kind: kind, window: window)))
    }

    /// Add the operations of a path expression that is quantified over all paths.
    private mutating func index(of path: PathQuantifiedExpression) -> Int? {
        switch path {
        case .next(let expression):
            return index(of: expression).map { add(.allNext($0)) }
        case .globally(let expression):
            return index(of: expression).map { add(.allGlobally($0)) }
        case .finally(let expression):
            return index(of: expression).map { add(.allFinally($0)) }
        case .until(let lhs, let rhs):
            return binary(lhs, rhs) { .allUntil($0, $1) }
        case .weak(let lhs, let rhs):
            return binary(lhs, rhs) { .allWeak($0, $1) }
        }
    }

    /// Add the operations of a binary operation.
    private mutating func binary(
        _ lhs: TCTLParser.Expression,
        _ rhs: TCTLParser.Expression,
        _ operation: (Int, Int) -> PlanOperation
    ) -> Int? {
        guard let lhs = index(of: lhs), let rhs = index(of: rhs) else {
            return nil
        }
        return add(operation(lhs, rhs))
    }

    /// Add an operation, reusing an identical earlier operation.
    private mutating func add(_ operation: PlanOperation) -> Int {
        if let existing = indexes[operation] {
            return existing
        }
        operations.append(operation)
        indexes[operation] = operations.count - 1
        return operations.count - 1
    }

}

/// Add a helper to constraints.
extension ConstrainedStatement {

    /// Whether the constraint is `!=`, which is not supported by the data-parallel engine.
    fileprivate var isNotEqual: Bool {
        if case .notEqual = self {
            return true
        }
        return false
    }

}
