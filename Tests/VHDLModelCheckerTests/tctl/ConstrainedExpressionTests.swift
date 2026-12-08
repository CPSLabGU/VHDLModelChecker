import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test suite for `ConstrainedExpression` extensions.
@Suite
final class ConstrainedExpressionTests: KripkeStructureTestable {

    /// The granularity for time constraints.
    let timeGranularity = ScientificQuantity(amount: 1, unit: .us)

    /// The granularity for energy constraints.
    let energyGranularity = ScientificQuantity(amount: 1, unit: .uJ)

    /// The granularities for all constraints.
    var granularities: [ConstraintSymbol: ScientificQuantity] {
        [.timeSymbol: timeGranularity, .energySymbol: energyGranularity]
    }

    /// Call parent initialiser.
    override init() {
        super.init()
    }

    /// Create a constrained expression from a raw value.
    private func constrainedExpression(_ rawValue: String) -> ConstrainedExpression {
        // swiftlint:disable:next force_unwrapping
        ConstrainedExpression(rawValue: rawValue)!
    }

    // MARK: Maximums

    /// Test the maximum of a single time constraint.
    @Test
    func maximumsSingleConstraint() throws {
        let expression = constrainedExpression("{A G x = true}_{t <= 10 us}")
        let maximums = try expression.maximums(granularities: granularities)
        #expect(maximums == [.timeSymbol: constraint10us.quantity])
    }

    /// Test the maximum uses the granularity for strict constraints.
    @Test
    func maximumsStrictConstraint() throws {
        let expression = constrainedExpression("{A G x = true}_{t < 10 us}")
        let maximums = try expression.maximums(granularities: granularities)
        #expect(maximums == [.timeSymbol: constraint10us.quantity - timeGranularity])
    }

    /// Test the smallest maximum is chosen for constraints with the same symbol.
    @Test
    func maximumsChoosesSmallest() throws {
        let first = constrainedExpression("{A G x = true}_{t <= 100 us, t <= 10 us}")
        #expect(try first.maximums(granularities: granularities) == [.timeSymbol: constraint10us.quantity])
        let second = constrainedExpression("{A G x = true}_{t <= 10 us, t <= 100 us}")
        #expect(try second.maximums(granularities: granularities) == [.timeSymbol: constraint10us.quantity])
    }

    /// Test the maximums are tracked separately for each symbol.
    @Test
    func maximumsMultipleSymbols() throws {
        let expression = constrainedExpression("{A G x = true}_{t <= 10 us, E <= 20 mJ}")
        let maximums = try expression.maximums(granularities: granularities)
        #expect(
            maximums == [.timeSymbol: constraint10us.quantity, .energySymbol: constraint20mJ.quantity]
        )
    }

    /// Test lower bound constraints have no maximum.
    @Test
    func maximumsLowerBound() throws {
        let expression = constrainedExpression("{A G x = true}_{t > 10 us}")
        #expect(try expression.maximums(granularities: granularities) == [.timeSymbol: .max])
    }

    /// Test `maximums` does not crash for `notEqual` constraints.
    @Test
    func maximumsNotEqual() throws {
        let expression = constrainedExpression("{A G x = true}_{t != 10 us}")
        #expect(try expression.maximums(granularities: granularities) == [.timeSymbol: .max])
    }

    /// Test the maximums throw when a granularity is missing.
    @Test
    func maximumsMissingGranularity() {
        let expression = constrainedExpression("{A G x = true}_{t <= 10 us, E <= 20 mJ}")
        #expect(throws: ModelCheckerError.internalError) {
            try expression.maximums(granularities: [.timeSymbol: timeGranularity])
        }
    }

    /// Test the maximums throw when a strict constraint has a zero amount.
    @Test
    func maximumsZeroStrictConstraint() {
        let expression = constrainedExpression("{A G x = true}_{t < 0 us}")
        #expect(throws: ModelCheckerError.internalError) {
            try expression.maximums(granularities: granularities)
        }
    }

    // MARK: Minimums

    /// Test the minimum of a single time constraint.
    @Test
    func minimumsSingleConstraint() throws {
        let expression = constrainedExpression("{A G x = true}_{t >= 10 us}")
        let minimums = try expression.minimums(granularities: granularities)
        #expect(minimums == [.timeSymbol: constraint10us.quantity])
    }

    /// Test the minimum uses the granularity for strict constraints.
    @Test
    func minimumsStrictConstraint() throws {
        let expression = constrainedExpression("{A G x = true}_{t > 10 us}")
        let minimums = try expression.minimums(granularities: granularities)
        #expect(minimums == [.timeSymbol: constraint10us.quantity + timeGranularity])
    }

    /// Test the largest minimum is chosen for constraints with the same symbol.
    @Test
    func minimumsChoosesLargest() throws {
        let first = constrainedExpression("{A G x = true}_{t >= 10 us, t >= 100 us}")
        #expect(try first.minimums(granularities: granularities) == [.timeSymbol: constraint100us.quantity])
        let second = constrainedExpression("{A G x = true}_{t >= 100 us, t >= 10 us}")
        #expect(try second.minimums(granularities: granularities) == [.timeSymbol: constraint100us.quantity])
    }

    /// Test the minimums are tracked separately for each symbol.
    @Test
    func minimumsMultipleSymbols() throws {
        let expression = constrainedExpression("{A G x = true}_{t >= 10 us, E >= 20 mJ}")
        let minimums = try expression.minimums(granularities: granularities)
        #expect(
            minimums == [.timeSymbol: constraint10us.quantity, .energySymbol: constraint20mJ.quantity]
        )
    }

    /// Test upper bound constraints have a zero minimum.
    @Test
    func minimumsUpperBound() throws {
        let expression = constrainedExpression("{A G x = true}_{t < 10 us}")
        #expect(try expression.minimums(granularities: granularities) == [.timeSymbol: .zero])
    }

    /// Test the minimums throw when a granularity is missing.
    @Test
    func minimumsMissingGranularity() {
        let expression = constrainedExpression("{A G x = true}_{t >= 10 us, E >= 20 mJ}")
        #expect(throws: ModelCheckerError.internalError) {
            try expression.minimums(granularities: [.energySymbol: energyGranularity])
        }
    }

    // MARK: Verify

    /// Test verifying a node adds the constraints to the expression.
    @Test
    func verifyAddsConstraints() throws {
        let expression = constrainedExpression("{A G x = true}_{t < 10 us, E > 20 mJ}")
        let expected = [
            VerifyStatus.addConstraints(
                expression: .quantified(expression: expression.expression),
                constraints: expression.constraints
            )
        ]
        #expect(try expression.verify(currentNode: failureCount2Node, inCycle: false) == expected)
        #expect(try expression.verify(currentNode: failureCount2Node, inCycle: true) == expected)
    }

}
