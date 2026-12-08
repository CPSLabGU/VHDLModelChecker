import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker

// swiftlint:disable type_body_length

/// Test class for `Expression` extensions.
@Suite
final class TCTLExpressionTests: KripkeStructureTestable {

    /// An expression that is always satisfied.
    let trueExp = Expression.language(expression: .vhdl(expression: .true))

    /// An expression that is never satisfied.
    let falseExp = Expression.language(
        expression: .vhdl(expression: .conditional(expression: .literal(value: false)))
    )

    /// An expression that is satisfied by `failureCount2Node`.
    let failureCountIs2 = Expression.language(
        expression: .vhdl(
            expression: .conditional(
                expression: .comparison(
                    value: .equality(
                        lhs: .reference(variable: .variable(reference: .variable(name: .failureCount))),
                        rhs: .literal(value: .integer(value: 2))
                    )
                )
            )
        )
    )

    /// An expression that is not satisfied by `failureCount2Node`.
    let failureCountIs3 = Expression.language(
        expression: .vhdl(
            expression: .conditional(
                expression: .comparison(
                    value: .equality(
                        lhs: .reference(variable: .variable(reference: .variable(name: .failureCount))),
                        rhs: .literal(value: .integer(value: 3))
                    )
                )
            )
        )
    )

    /// Some constraints.
    let constraints = [
        ConstrainedStatement.lessThan(constraint: Constraint.time(amount: 10, unit: .us)),
        ConstrainedStatement.greaterThan(constraint: Constraint.energy(amount: 15, unit: .uJ)),
    ]

    /// Call parent initialiser.
    override init() {
        super.init()
    }

    /// Create a constrained expression.
    private func constrained(_ expression: GloballyQuantifiedExpression) -> Expression {
        .constrained(expression: ConstrainedExpression(expression: expression, constraints: constraints))
    }

    /// Create a quantified expression.
    private func quantified(_ expression: GloballyQuantifiedExpression) -> Expression {
        .quantified(expression: expression)
    }

    // MARK: History Expression

    /// Test the history expression of quantified expressions.
    @Test
    func historyExpressionQuantified() {
        let globally = GloballyQuantifiedExpression.always(expression: .globally(expression: trueExp))
        #expect(quantified(globally).historyExpression == quantified(globally))
        let finally = GloballyQuantifiedExpression.always(expression: .finally(expression: trueExp))
        #expect(quantified(finally).historyExpression == quantified(finally))
        let until = GloballyQuantifiedExpression.always(expression: .until(lhs: trueExp, rhs: falseExp))
        #expect(quantified(until).historyExpression == quantified(until))
        let weak = GloballyQuantifiedExpression.always(expression: .weak(lhs: trueExp, rhs: falseExp))
        #expect(quantified(weak).historyExpression == quantified(weak))
        let next = GloballyQuantifiedExpression.always(expression: .next(expression: falseExp))
        #expect(quantified(next).historyExpression == falseExp)
    }

    /// Test the history expression of constrained expressions.
    @Test
    func historyExpressionConstrained() {
        let next = GloballyQuantifiedExpression.always(expression: .next(expression: falseExp))
        #expect(constrained(next).historyExpression == falseExp)
        let globally = GloballyQuantifiedExpression.always(expression: .globally(expression: trueExp))
        #expect(constrained(globally).historyExpression == .quantified(expression: globally))
    }

    /// Test the history expression is `nil` for other expressions.
    @Test
    func historyExpressionOthers() {
        let others: [Expression] = [
            trueExp,
            .precedence(expression: trueExp),
            .not(expression: trueExp),
            .conjunction(lhs: trueExp, rhs: falseExp),
            .disjunction(lhs: trueExp, rhs: falseExp),
            .implies(lhs: trueExp, rhs: falseExp),
            .equivalence(lhs: trueExp, rhs: falseExp),
        ]
        for expression in others {
            #expect(expression.historyExpression == nil)
        }
    }

    // MARK: Constraints

    /// Test the constraints of a constrained expression.
    @Test
    func constraintsConstrained() {
        let expression = constrained(.always(expression: .globally(expression: trueExp)))
        #expect(expression.constraints == constraints)
    }

    /// Test the constraints are `nil` for other expressions.
    @Test
    func constraintsOthers() {
        let others: [Expression] = [
            trueExp,
            .precedence(expression: trueExp),
            .not(expression: trueExp),
            .conjunction(lhs: trueExp, rhs: falseExp),
            .quantified(expression: .always(expression: .globally(expression: trueExp))),
        ]
        for expression in others {
            #expect(expression.constraints == nil)
        }
    }

    // MARK: Normalised

    /// Test normalising language expressions.
    @Test
    func normalisedLanguage() {
        #expect(trueExp.normalised == trueExp)
        #expect(failureCountIs2.normalised == failureCountIs2)
    }

    /// Test normalising logical operators normalises their operands.
    @Test
    func normalisedLogicalOperators() {
        let eventually = quantified(.eventually(expression: .finally(expression: trueExp)))
        let normalised = eventually.normalised
        #expect(
            normalised
                == .not(
                    expression: .quantified(
                        expression: .always(expression: .globally(expression: .not(expression: trueExp)))
                    )
                )
        )
        let binaryOperators: [(Expression, Expression) -> Expression] = [
            { .conjunction(lhs: $0, rhs: $1) },
            { .disjunction(lhs: $0, rhs: $1) },
            { .implies(lhs: $0, rhs: $1) },
            { .equivalence(lhs: $0, rhs: $1) },
        ]
        for make in binaryOperators {
            #expect(make(eventually, falseExp).normalised == make(normalised, falseExp))
            #expect(make(falseExp, eventually).normalised == make(falseExp, normalised))
        }
        #expect(Expression.not(expression: eventually).normalised == .not(expression: normalised))
        #expect(
            Expression.precedence(expression: eventually).normalised == .precedence(expression: normalised)
        )
    }

    /// Test normalising `always` expressions normalises the nested path expression.
    @Test
    func normalisedAlways() {
        let always = Expression.quantified(expression: .always(expression: .globally(expression: trueExp)))
        #expect(always.normalised == always)
        let nested = Expression.quantified(
            expression: .always(
                expression: .globally(
                    expression: .quantified(expression: .eventually(expression: .next(expression: trueExp)))
                )
            )
        )
        #expect(
            nested.normalised
                == .quantified(
                    expression: .always(
                        expression: .globally(
                            expression: .not(
                                expression: .quantified(
                                    expression: .always(
                                        expression: .next(expression: .not(expression: trueExp))
                                    )
                                )
                            )
                        )
                    )
                )
        )
    }

    // swiftlint:disable function_body_length

    /// Test normalising `eventually` expressions into `always` expressions.
    @Test
    func normalisedEventually() {
        let globally = quantified(.eventually(expression: .globally(expression: trueExp)))
        #expect(
            globally.normalised
                == .not(
                    expression: .quantified(
                        expression: .always(expression: .finally(expression: .not(expression: trueExp)))
                    )
                )
        )
        let next = Expression.quantified(expression: .eventually(expression: .next(expression: trueExp)))
        #expect(
            next.normalised
                == .not(
                    expression: .quantified(
                        expression: .always(expression: .next(expression: .not(expression: trueExp)))
                    )
                )
        )
        let until = Expression.quantified(
            expression: .eventually(expression: .until(lhs: trueExp, rhs: falseExp))
        )
        #expect(
            until.normalised
                == .not(
                    expression: .quantified(
                        expression: .always(
                            expression: .weak(
                                lhs: .not(expression: falseExp),
                                rhs: .conjunction(
                                    lhs: .not(expression: falseExp),
                                    rhs: .not(expression: trueExp)
                                )
                            )
                        )
                    )
                )
        )
        let weak = quantified(.eventually(expression: .weak(lhs: trueExp, rhs: falseExp)))
        #expect(
            weak.normalised
                == .disjunction(
                    lhs: .not(
                        expression: .quantified(
                            expression: .always(
                                expression: .weak(
                                    lhs: .not(expression: falseExp),
                                    rhs: .conjunction(
                                        lhs: .not(expression: falseExp),
                                        rhs: .not(expression: trueExp)
                                    )
                                )
                            )
                        )
                    ),
                    rhs: .not(
                        expression: .quantified(
                            expression: .always(expression: .finally(expression: .not(expression: trueExp)))
                        )
                    )
                )
        )
    }

    // swiftlint:enable function_body_length

    /// Test normalising constrained expressions that are already `always` expressions.
    @Test
    func normalisedConstrainedAlways() {
        let expression = GloballyQuantifiedExpression.always(expression: .globally(expression: trueExp))
        #expect(constrained(expression).normalised == constrained(expression))
    }

    /// Test normalising constrained `eventually` expressions.
    @Test
    func normalisedConstrainedEventually() {
        let finally = constrained(.eventually(expression: .finally(expression: trueExp)))
        #expect(
            finally.normalised
                == .not(
                    expression: constrained(
                        .always(expression: .globally(expression: .not(expression: trueExp)))
                    )
                )
        )
        let globally = constrained(.eventually(expression: .globally(expression: trueExp)))
        #expect(
            globally.normalised
                == .not(
                    expression: constrained(
                        .always(expression: .finally(expression: .not(expression: trueExp)))
                    )
                )
        )
        let until = constrained(.eventually(expression: .until(lhs: trueExp, rhs: falseExp)))
        #expect(
            until.normalised
                == .not(
                    expression: constrained(
                        .always(
                            expression: .weak(
                                lhs: .not(expression: falseExp),
                                rhs: .conjunction(
                                    lhs: .not(expression: falseExp),
                                    rhs: .not(expression: trueExp)
                                )
                            )
                        )
                    )
                )
        )
    }

    /// Test normalising constrained weak `eventually` expressions.
    @Test
    func normalisedConstrainedWeak() {
        let weak = constrained(.eventually(expression: .weak(lhs: trueExp, rhs: falseExp)))
        #expect(
            weak.normalised
                == .disjunction(
                    lhs: .not(
                        expression: constrained(
                            .always(
                                expression: .weak(
                                    lhs: .not(expression: falseExp),
                                    rhs: .conjunction(
                                        lhs: .not(expression: falseExp),
                                        rhs: .not(expression: trueExp)
                                    )
                                )
                            )
                        )
                    ),
                    rhs: .not(
                        expression: constrained(
                            .always(expression: .finally(expression: .not(expression: trueExp)))
                        )
                    )
                )
        )
    }

    // MARK: Verify

    /// Test verifying language expressions.
    @Test
    func verifyLanguage() throws {
        #expect(try trueExp.verify(currentNode: failureCount2Node, inCycle: false).isEmpty)
        #expect(try failureCountIs2.verify(currentNode: failureCount2Node, inCycle: true).isEmpty)
        #expect(throws: VerificationError.self) {
            try falseExp.verify(currentNode: failureCount2Node, inCycle: false)
        }
        #expect(throws: VerificationError.self) {
            try failureCountIs3.verify(currentNode: failureCount2Node, inCycle: false)
        }
    }

    /// Test verifying precedence expressions delegates to the inner expression.
    @Test
    func verifyPrecedence() throws {
        #expect(
            try Expression.precedence(expression: trueExp)
                .verify(currentNode: failureCount2Node, inCycle: false).isEmpty
        )
        #expect(throws: VerificationError.self) {
            try Expression.precedence(expression: falseExp)
                .verify(currentNode: failureCount2Node, inCycle: false)
        }
        #expect(
            try Expression.precedence(expression: .conjunction(lhs: trueExp, rhs: falseExp))
                .verify(currentNode: failureCount2Node, inCycle: false)
                == [.revisitting(expression: falseExp, precondition: .required(expression: trueExp))]
        )
    }

    /// Test verifying quantified expressions delegates to the quantified expression.
    @Test
    func verifyQuantified() throws {
        let next = Expression.quantified(expression: .always(expression: .next(expression: falseExp)))
        for inCycle in [false, true] {
            #expect(
                try next.verify(currentNode: failureCount2Node, inCycle: inCycle)
                    == [.successor(expression: falseExp)]
            )
        }
        let path = PathQuantifiedExpression.globally(expression: trueExp)
        let globally = Expression.quantified(expression: .always(expression: path))
        #expect(
            try globally.verify(currentNode: failureCount2Node, inCycle: false)
                == [
                    .revisitting(
                        expression: .quantified(
                            expression: .always(
                                expression: .next(
                                    expression: .quantified(expression: .always(expression: path))
                                )
                            )
                        ),
                        precondition: .required(expression: trueExp)
                    )
                ]
        )
        #expect(
            try globally.verify(currentNode: failureCount2Node, inCycle: true)
                == [.revisitting(expression: trueExp, precondition: .required(expression: trueExp))]
        )
    }

    /// Test verifying conjunctions.
    @Test
    func verifyConjunction() throws {
        #expect(
            try Expression.conjunction(lhs: trueExp, rhs: falseExp)
                .verify(currentNode: failureCount2Node, inCycle: false)
                == [.revisitting(expression: falseExp, precondition: .required(expression: trueExp))]
        )
    }

    /// Test verifying disjunctions.
    @Test
    func verifyDisjunction() throws {
        #expect(
            try Expression.disjunction(lhs: trueExp, rhs: falseExp)
                .verify(currentNode: failureCount2Node, inCycle: false)
                == [.revisitting(expression: falseExp, precondition: .skip(expression: trueExp))]
        )
    }

    /// Test verifying negations.
    @Test
    func verifyNot() throws {
        #expect(
            try Expression.not(expression: trueExp).verify(currentNode: failureCount2Node, inCycle: false)
                == [.revisitting(expression: falseExp, precondition: .ignored(expression: trueExp))]
        )
    }

    /// Test verifying implications.
    @Test
    func verifyImplies() throws {
        #expect(
            try Expression.implies(lhs: trueExp, rhs: falseExp)
                .verify(currentNode: failureCount2Node, inCycle: false)
                == [.revisitting(expression: falseExp, precondition: .ignored(expression: trueExp))]
        )
    }

    /// Test verifying equivalences.
    @Test
    func verifyEquivalence() throws {
        #expect(
            try Expression.equivalence(lhs: trueExp, rhs: falseExp)
                .verify(currentNode: failureCount2Node, inCycle: false)
                == [
                    .revisitting(
                        expression: .conjunction(
                            lhs: .not(expression: trueExp),
                            rhs: .not(expression: falseExp)
                        ),
                        precondition: .skip(expression: .conjunction(lhs: trueExp, rhs: falseExp))
                    )
                ]
        )
    }

    /// Test verifying constrained expressions.
    @Test
    func verifyConstrained() throws {
        let inner = GloballyQuantifiedExpression.always(expression: .globally(expression: trueExp))
        #expect(
            try constrained(inner).verify(currentNode: failureCount2Node, inCycle: false)
                == [.addConstraints(expression: .quantified(expression: inner), constraints: constraints)]
        )
    }

}

// swiftlint:enable type_body_length
