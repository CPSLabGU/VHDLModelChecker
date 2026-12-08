import Foundation
import TCTLParser
import Testing
@testable import VHDLModelChecker

/// Test suite for `RevisitExpression`.
@Suite
struct RevisitExpressionTests {

    /// A revisit expression and its expected computed values.
    private struct Sample {

        /// The revisit expression.
        let value: RevisitExpression

        /// The expected description.
        let expectedDescription: String

        /// The expected associated expression.
        let expectedExpression: TCTLParser.Expression

        /// Whether the expression is required.
        let isRequired: Bool

    }

    /// The revisit cases and their expected computed values.
    private var samples: [Sample] {
        let trueExpression = TCTLParser.Expression.language(expression: .vhdl(expression: .true))
        let falseExpression = TCTLParser.Expression.language(expression: .vhdl(expression: .false))
        return [
            Sample(
                value: .required(expression: trueExpression),
                expectedDescription: ".required(\(trueExpression.rawValue))",
                expectedExpression: trueExpression,
                isRequired: true
            ),
            Sample(
                value: .skip(expression: falseExpression),
                expectedDescription: ".skip(\(falseExpression.rawValue))",
                expectedExpression: falseExpression,
                isRequired: false
            ),
            Sample(
                value: .ignored(expression: trueExpression),
                expectedDescription: ".ignore(\(trueExpression.rawValue))",
                expectedExpression: trueExpression,
                isRequired: false
            ),
        ]
    }

    /// Test descriptions and expressions for each revisit case.
    @Test
    func descriptionsAndExpressionsMatchEachCase() {
        for sample in self.samples {
            #expect(sample.value.description == sample.expectedDescription)
            #expect(sample.value.expression == sample.expectedExpression)
        }
    }

    /// Test that only required revisit expressions are marked required.
    @Test
    func requiredStateMatchesEachCase() {
        for sample in self.samples {
            #expect(sample.value.isRequired == sample.isRequired)
        }
    }

    /// Test equality, hashing, and Codable behavior for revisit expressions.
    @Test
    func equalityHashingAndCodableRoundTrip() throws {
        let values = self.samples.map(\.value)
        #expect(values[0] == .required(expression: self.samples[0].expectedExpression))
        #expect(values[0] != values[1])
        let uniqueValues: Set<RevisitExpression> = Set(values)
        #expect(uniqueValues.count == values.count)

        let encodedValues = try JSONEncoder().encode(values)
        let decodedValues = try JSONDecoder().decode([RevisitExpression].self, from: encodedValues)
        #expect(decodedValues == values)
    }

}
