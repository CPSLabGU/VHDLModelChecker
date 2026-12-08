import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

/// Test suite for `Expression` extensions.
@Suite
final class ExpressionTests: KripkeStructureTestable {

    // swiftlint:disable force_unwrapping

    /// A variable name.
    let variableName = VariableName(rawValue: "x")!

    /// A boolean variable name.
    let booleanName = VariableName(rawValue: "flag")!

    /// A variable name that is not in any node.
    let missingName = VariableName(rawValue: "missing")!

    // swiftlint:enable force_unwrapping

    /// Call parent initialiser.
    override init() {
        super.init()
    }

    /// A reference to a variable.
    private func reference(_ name: VariableName) -> VHDLParsing.Expression {
        .reference(variable: .variable(reference: .variable(name: name)))
    }

    /// Create a node with the given `executeOnEntry` and properties.
    private func node(
        executeOnEntry: Bool = true,
        properties: [VariableName: SignalLiteral] = [:]
    ) -> Node {
        Node(
            type: .read,
            currentState: variableName,
            executeOnEntry: executeOnEntry,
            nextState: variableName,
            properties: properties
        )
    }

    // MARK: Accessors

    /// Test the `variable` property.
    @Test
    func variableProperty() {
        #expect(reference(variableName).variable == variableName)
        #expect(VHDLParsing.Expression.literal(value: .integer(value: 1)).variable == nil)
        #expect(VHDLParsing.Expression.precedence(value: reference(variableName)).variable == nil)
    }

    /// Test the `literal` property.
    @Test
    func literalProperty() {
        #expect(VHDLParsing.Expression.literal(value: .integer(value: 1)).literal == .integer(value: 1))
        #expect(VHDLParsing.Expression.literal(value: .boolean(value: true)).literal == .boolean(value: true))
        #expect(reference(variableName).literal == nil)
    }

    /// Test the `conditional` property.
    @Test
    func conditionalProperty() {
        let condition = ConditionalExpression.literal(value: true)
        #expect(VHDLParsing.Expression.conditional(condition: condition).conditional == condition)
        #expect(reference(variableName).conditional == nil)
    }

    /// Test the `boolean` property.
    @Test
    func booleanProperty() {
        let operation = BooleanExpression.not(value: .conditional(condition: .literal(value: true)))
        #expect(VHDLParsing.Expression.logical(operation: operation).boolean == operation)
        #expect(reference(variableName).boolean == nil)
    }

    // MARK: Verify

    /// Test verifying conditional expressions.
    @Test
    func verifyConditional() {
        #expect(throws: Never.self) {
            try VHDLParsing.Expression.conditional(condition: .literal(value: true))
                .verify(node: failureCount2Node)
        }
        #expect(throws: VerificationError.self) {
            try VHDLParsing.Expression.conditional(condition: .literal(value: false))
                .verify(node: failureCount2Node)
        }
    }

    /// Test verifying logical expressions.
    @Test
    func verifyLogical() {
        let trueExp = VHDLParsing.Expression.conditional(condition: .literal(value: true))
        let falseExp = VHDLParsing.Expression.conditional(condition: .literal(value: false))
        #expect(throws: Never.self) {
            try VHDLParsing.Expression.logical(operation: .or(lhs: trueExp, rhs: falseExp))
                .verify(node: failureCount2Node)
        }
        #expect(throws: VerificationError.self) {
            try VHDLParsing.Expression.logical(operation: .and(lhs: trueExp, rhs: falseExp))
                .verify(node: failureCount2Node)
        }
    }

    /// Test verifying precedence expressions.
    @Test
    func verifyPrecedence() {
        #expect(throws: Never.self) {
            try VHDLParsing.Expression.precedence(value: .conditional(condition: .literal(value: true)))
                .verify(node: failureCount2Node)
        }
        #expect(throws: VerificationError.self) {
            try VHDLParsing.Expression.precedence(value: .conditional(condition: .literal(value: false)))
                .verify(node: failureCount2Node)
        }
    }

    /// Test verifying references to `executeOnEntry`.
    @Test
    func verifyExecuteOnEntry() {
        #expect(throws: Never.self) {
            try reference(.executeOnEntry).verify(node: node(executeOnEntry: true))
        }
        #expect(throws: VerificationError.self) {
            try reference(.executeOnEntry).verify(node: node(executeOnEntry: false))
        }
    }

    /// Test verifying references to boolean properties.
    @Test
    func verifyBooleanProperty() {
        #expect(throws: Never.self) {
            try reference(booleanName).verify(node: node(properties: [booleanName: .boolean(value: true)]))
        }
        #expect(throws: VerificationError.self) {
            try reference(booleanName).verify(node: node(properties: [booleanName: .boolean(value: false)]))
        }
    }

    /// Test verifying references to missing or non-boolean properties.
    @Test
    func verifyNonBooleanProperty() {
        #expect(throws: VerificationError.self) {
            try reference(missingName).verify(node: node(properties: [booleanName: .boolean(value: true)]))
        }
        #expect(throws: VerificationError.self) {
            try reference(variableName).verify(node: node(properties: [variableName: .integer(value: 1)]))
        }
    }

    /// Test the verification error contains the node that failed.
    @Test
    func verifyErrorContainsNode() {
        let failingNode = node(executeOnEntry: false)
        let error = #expect(throws: VerificationError.self) {
            try reference(.executeOnEntry).verify(node: failingNode)
        }
        guard case .unsatisfied(let errorNode)? = error else {
            Issue.record("Expected an unsatisfied error, got \(String(describing: error)).")
            return
        }
        #expect(errorNode == failingNode)
    }

    /// Test verifying unsupported expressions.
    @Test
    func verifyUnsupported() {
        let one = VHDLParsing.Expression.literal(value: .integer(value: 1))
        let unsupported: [VHDLParsing.Expression] = [
            .literal(value: .boolean(value: true)),
            .binary(operation: .addition(lhs: one, rhs: one)),
            .cast(operation: .boolean(expression: one)),
            .reference(variable: .indexed(name: reference(variableName), index: .index(value: one))),
        ]
        for expression in unsupported {
            #expect(throws: UnrecoverableError.notSupported) {
                try expression.verify(node: failureCount2Node)
            }
        }
    }

}
