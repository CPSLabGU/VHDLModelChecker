import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

/// Test suite for `ConditionalExpression` extensions.
@Suite
final class ConditionalExpressionTests: KripkeStructureTestable {

    /// The `failureCount` variable.
    let failureCount = VHDLParsing.Expression.reference(
        variable: .variable(reference: .variable(name: .failureCount))
    )

    /// Call parent initialiser.
    override init() {
        super.init()
    }

    /// A comparison of the failure count with an integer.
    private func failureCountEquals(_ value: Int) -> ConditionalExpression {
        .comparison(value: .equality(lhs: failureCount, rhs: .literal(value: .integer(value: value))))
    }

    /// Test a true literal passes.
    @Test
    func trueLiteralPasses() {
        #expect(throws: Never.self) {
            try ConditionalExpression.literal(value: true).verify(node: failureCount2Node)
        }
    }

    /// Test a false literal fails with the node that was verified.
    @Test
    func falseLiteralFails() {
        let error = #expect(throws: VerificationError.self) {
            try ConditionalExpression.literal(value: false).verify(node: failureCount2Node)
        }
        guard case .unsatisfied(let node)? = error else {
            Issue.record("Expected an unsatisfied error, got \(String(describing: error)).")
            return
        }
        #expect(node == failureCount2Node)
    }

    /// Test edge conditions are not supported.
    @Test
    func edgesAreNotSupported() {
        #expect(throws: UnrecoverableError.notSupported) {
            try ConditionalExpression.edge(value: .rising(expression: failureCount))
                .verify(node: failureCount2Node)
        }
        #expect(throws: UnrecoverableError.notSupported) {
            try ConditionalExpression.edge(value: .falling(expression: failureCount))
                .verify(node: failureCount2Node)
        }
    }

    /// Test a satisfied comparison passes.
    @Test
    func satisfiedComparisonPasses() {
        #expect(throws: Never.self) {
            try failureCountEquals(2).verify(node: failureCount2Node)
        }
    }

    /// Test an unsatisfied comparison fails.
    @Test
    func unsatisfiedComparisonFails() {
        #expect(throws: VerificationError.self) {
            try failureCountEquals(3).verify(node: failureCount2Node)
        }
    }

}
