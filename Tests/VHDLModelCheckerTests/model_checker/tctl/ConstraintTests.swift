import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

/// Test suite for `Constraint` extensions.
@Suite
struct ConstraintTests {

    /// Test that time constraints correctly expose their SI values.
    @Test
    func timeConstraintsExposeSIValues() {
        let cases: [(TimeUnit, Int)] = [
            (.s, 0),
            (.ms, -3),
            (.us, -6),
            (.ns, -9),
            (.ps, -12),
            (.fs, -15),
        ]

        for (unit, expectedExponent) in cases {
            let constraint = Constraint.time(amount: 37, unit: unit)
            let quantity = constraint.quantity
            #expect(constraint.coefficient == 37)
            #expect(constraint.exponent == expectedExponent)
            #expect(quantity.coefficient == 37)
            #expect(quantity.exponent == expectedExponent)
        }
    }

    /// Test that energy constraints correctly expose their SI values.
    @Test
    func energyConstraintsExposeSIValues() {
        let cases: [(EnergyUnit, Int)] = [
            (.J, 0),
            (.mJ, -3),
            (.uJ, -6),
            (.nJ, -9),
            (.pJ, -12),
            (.fJ, -15),
        ]

        for (unit, expectedExponent) in cases {
            let constraint = Constraint.energy(amount: 37, unit: unit)
            let quantity = constraint.quantity
            #expect(constraint.coefficient == 37)
            #expect(constraint.exponent == expectedExponent)
            #expect(quantity.coefficient == 37)
            #expect(quantity.exponent == expectedExponent)
        }
    }

}
