import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

/// Test suite for ``ModelCheckerError``.
@Suite
struct ModelCheckerErrorTests {

    // swiftlint:disable force_unwrapping

    /// A state name.
    let state = VariableName(rawValue: "A")!

    /// A node used in the tests.
    var node: Node {
        Node(
            type: .read,
            currentState: state,
            executeOnEntry: true,
            nextState: state,
            properties: [VariableName(rawValue: "x")!: .boolean(value: true)]
        )
    }

    /// Another node used in the tests.
    var otherNode: Node {
        Node(
            type: .write,
            currentState: state,
            executeOnEntry: false,
            nextState: state,
            properties: [VariableName(rawValue: "x")!: .boolean(value: false)]
        )
    }

    /// An expression used in the tests.
    let expression = TCTLParser.Expression(rawValue: "A G x = true")!

    /// A base expression used in the tests.
    let base = TCTLParser.Expression(rawValue: "E F y = true")!

    // swiftlint:enable force_unwrapping

    /// A cost used in the tests.
    let cost = Cost(time: .oneus, energy: .tenuJ)

    /// A constraint used in the tests.
    let constraint = ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 10, unit: .us))

    /// Another constraint used in the tests.
    let otherConstraint = ConstrainedStatement.greaterThan(
        constraint: Constraint.energy(amount: 15, unit: .uJ)
    )

    /// Test the description of `notSupported`.
    @Test
    func notSupportedDescription() {
        let error = ModelCheckerError.notSupported(expression: expression)
        #expect(error.description == "The following expression is not supported:\n\(expression.rawValue)")
    }

    /// Test the description of `internalError`.
    @Test
    func internalErrorDescription() {
        #expect(
            ModelCheckerError.internalError.description
                == "The model checker encountered an internal error."
        )
    }

    /// Test the description of `unsatisfied` without a base expression.
    @Test
    func unsatisfiedDescriptionWithoutBase() {
        let error = ModelCheckerError.unsatisfied(
            branch: [node, otherNode],
            expression: expression,
            base: nil
        )
        let expected =
            "The following expression was unsatisfied:\n\(expression.rawValue)\n\n"
            + "Counter Example:\n\(node.description)\n\(otherNode.description)"
        #expect(error.description == expected)
    }

    /// Test the description of `unsatisfied` with a base expression.
    @Test
    func unsatisfiedDescriptionWithBase() {
        let error = ModelCheckerError.unsatisfied(branch: [node], expression: expression, base: base)
        let expected =
            "The following expression was unsatisfied:\n\(expression.rawValue)\n"
            + "Base Expression:\n\(base.rawValue)\n"
            + "Counter Example:\n\(node.description)"
        #expect(error.description == expected)
    }

    /// Test the description of `constraintViolation`.
    @Test
    func constraintViolationDescription() {
        let error = ModelCheckerError.constraintViolation(
            branch: [node, otherNode],
            cost: cost,
            constraint: constraint
        )
        let expected =
            "The following constraint was violated by the current cost (\(cost)):\n"
            + "\(constraint.rawValue)\n"
            + "Counter Example:\n\(node.description)\n\(otherNode.description)"
        #expect(error.description == expected)
    }

    /// Test the description of `mismatchedConstraints`.
    @Test
    func mismatchedConstraintsDescription() {
        let error = ModelCheckerError.mismatchedConstraints(constraints: [constraint, otherConstraint])
        let expected =
            "The following constraints are mismatched:\n\(constraint.rawValue)\n\(otherConstraint.rawValue)"
        #expect(error.description == expected)
    }

    /// Test the description of `corruptKripkeStructure`.
    @Test
    func corruptKripkeStructureDescription() {
        let error = ModelCheckerError.corruptKripkeStructure(node: node, edges: 3)
        #expect(error.description == "The following node is corrupt:\n\(node.description)\nEdges: 3")
    }

    /// Test creating an error from a verification error.
    @Test
    func initFromVerificationError() {
        let unsatisfied = ModelCheckerError(
            error: .unsatisfied(node: otherNode),
            currentBranch: [node],
            expression: expression
        )
        #expect(
            unsatisfied
                == .unsatisfied(branch: [node, otherNode], expression: expression, base: nil)
        )
        let withBase = ModelCheckerError(
            error: .unsatisfied(node: otherNode),
            currentBranch: [node],
            expression: expression,
            base: base
        )
        #expect(
            withBase
                == .unsatisfied(branch: [node, otherNode], expression: expression, base: base)
        )
        let violation = ModelCheckerError(
            error: .costViolation(node: otherNode, cost: cost, constraint: constraint),
            currentBranch: [node],
            expression: expression
        )
        #expect(
            violation
                == .constraintViolation(branch: [node, otherNode], cost: cost, constraint: constraint)
        )
    }

    /// Test creating an error from an unrecoverable error.
    @Test
    func initFromUnrecoverableError() {
        #expect(
            ModelCheckerError(error: .notSupported, expression: expression)
                == .notSupported(expression: expression)
        )
        #expect(ModelCheckerError(error: .internalError, expression: expression) == .internalError)
    }

    /// Test equality and hashing.
    @Test
    func equalityAndHashing() {
        let errors: [ModelCheckerError] = [
            .unsatisfied(branch: [node], expression: expression, base: nil),
            .unsatisfied(branch: [node], expression: expression, base: base),
            .constraintViolation(branch: [node], cost: cost, constraint: constraint),
            .internalError,
            .notSupported(expression: expression),
            .mismatchedConstraints(constraints: [constraint]),
            .corruptKripkeStructure(node: node, edges: 1),
        ]
        for (index, error) in errors.enumerated() {
            #expect(error == errors[index])
            #expect(Set([error, errors[index]]).count == 1)
            for (otherIndex, other) in errors.enumerated() where otherIndex != index {
                #expect(error != other)
            }
        }
        #expect(
            ModelCheckerError.corruptKripkeStructure(node: node, edges: 1)
                != .corruptKripkeStructure(node: node, edges: 2)
        )
        #expect(
            ModelCheckerError.mismatchedConstraints(constraints: [constraint])
                != .mismatchedConstraints(constraints: [otherConstraint])
        )
    }

    /// Test all cases survive an encode/decode round trip.
    @Test
    func codableRoundTrip() throws {
        let errors: [ModelCheckerError] = [
            .unsatisfied(branch: [node, otherNode], expression: expression, base: base),
            .unsatisfied(branch: [node], expression: expression, base: nil),
            .constraintViolation(branch: [node], cost: cost, constraint: constraint),
            .internalError,
            .notSupported(expression: expression),
            .mismatchedConstraints(constraints: [constraint, otherConstraint]),
            .corruptKripkeStructure(node: node, edges: 2),
        ]
        for error in errors {
            let data = try JSONEncoder().encode(error)
            #expect(try JSONDecoder().decode(ModelCheckerError.self, from: data) == error)
        }
    }

}
