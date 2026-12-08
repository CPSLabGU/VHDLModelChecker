import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

/// Test suite for `SignalLiteral` extensions.
@Suite
struct SignalLiteralTests {

    /// A vector of bits.
    let bits = VectorLiteral.bits(value: BitVector(values: [.high, .low]))

    /// A vector of logic values equivalent to `bits`.
    let logics = VectorLiteral.logics(value: LogicVector(values: [.high, .low]))

    /// A hexadecimal vector.
    let hex = VectorLiteral.hexademical(value: HexVector(values: [.ten, .one]))

    /// An octal vector.
    let octal = VectorLiteral.octal(value: OctalVector(values: [.one, .two]))

    /// An indexed vector.
    let indexed = VectorLiteral.indexed(
        values: IndexedVector(values: [IndexedValue(index: .others, value: .bit(value: .high))])
    )

    // MARK: Boolean

    /// Test the `boolean` property.
    @Test
    func booleanProperty() {
        #expect(SignalLiteral.boolean(value: true).boolean == true)
        #expect(SignalLiteral.boolean(value: false).boolean == false)
        #expect(SignalLiteral.integer(value: 1).boolean == nil)
        #expect(SignalLiteral.bit(value: .high).boolean == nil)
        #expect(SignalLiteral.decimal(value: 1.0).boolean == nil)
        #expect(SignalLiteral.logic(value: .high).boolean == nil)
        #expect(SignalLiteral.vector(value: bits).boolean == nil)
    }

    // MARK: Signal Literal Equality

    /// Compare two literals using the value-based `==` operator, via a `ComparisonOperation`.
    ///
    /// The operator cannot be called directly from the tests because it is ambiguous with the synthesized
    /// `Equatable` operator.
    private func isEqual(_ lhs: SignalLiteral, _ rhs: SignalLiteral) throws -> Bool {
        // swiftlint:disable:next force_unwrapping
        let name = VariableName(rawValue: "x")!
        let node = Node(
            type: .read,
            currentState: name,
            executeOnEntry: true,
            nextState: name,
            properties: [name: lhs]
        )
        do {
            try ComparisonOperation.equality(
                lhs: .reference(variable: .variable(reference: .variable(name: name))),
                rhs: .literal(value: rhs)
            )
            .verify(node: node)
            return true
        } catch is VerificationError {
            return false
        }
    }

    /// Test same-type equality.
    @Test
    func equalitySameType() throws {
        #expect(try isEqual(.bit(value: .high), .bit(value: .high)))
        #expect(try !isEqual(.bit(value: .high), .bit(value: .low)))
        #expect(try isEqual(.boolean(value: true), .boolean(value: true)))
        #expect(try !isEqual(.boolean(value: true), .boolean(value: false)))
        #expect(try isEqual(.decimal(value: 2.5), .decimal(value: 2.5)))
        #expect(try !isEqual(.decimal(value: 2.5), .decimal(value: 3.5)))
        #expect(try isEqual(.integer(value: 2), .integer(value: 2)))
        #expect(try !isEqual(.integer(value: 2), .integer(value: 3)))
        #expect(try isEqual(.logic(value: .high), .logic(value: .high)))
        #expect(try !isEqual(.logic(value: .high), .logic(value: .unknown)))
        #expect(try isEqual(.vector(value: bits), .vector(value: bits)))
        #expect(try !isEqual(.vector(value: bits), .vector(value: hex)))
    }

    /// Test integers and decimals are compared by value.
    @Test
    func equalityIntegerAndDecimal() throws {
        #expect(try isEqual(.integer(value: 2), .decimal(value: 2.0)))
        #expect(try isEqual(.decimal(value: 2.0), .integer(value: 2)))
        #expect(try !isEqual(.integer(value: 2), .decimal(value: 2.5)))
        #expect(try !isEqual(.decimal(value: 2.5), .integer(value: 2)))
    }

    /// Test bits and logic values are compared by value.
    @Test
    func equalityBitAndLogic() throws {
        #expect(try isEqual(.bit(value: .high), .logic(value: .high)))
        #expect(try isEqual(.logic(value: .low), .bit(value: .low)))
        #expect(try !isEqual(.bit(value: .high), .logic(value: .low)))
        #expect(try !isEqual(.logic(value: .unknown), .bit(value: .high)))
    }

    /// Test unrelated literal types are never equal.
    @Test
    func equalityDifferentTypes() throws {
        #expect(try !isEqual(.boolean(value: true), .integer(value: 1)))
        #expect(try !isEqual(.bit(value: .high), .integer(value: 1)))
        #expect(try !isEqual(.boolean(value: true), .bit(value: .high)))
        #expect(try !isEqual(.vector(value: bits), .bit(value: .high)))
        #expect(try !isEqual(.decimal(value: 1.0), .boolean(value: true)))
    }

    // MARK: Vector Literal Equality

    /// Compare two vector literals.
    private func isEqual(_ lhs: VectorLiteral, _ rhs: VectorLiteral) throws -> Bool {
        try isEqual(.vector(value: lhs), .vector(value: rhs))
    }

    /// Test same-type vector equality.
    @Test
    func vectorEqualitySameType() throws {
        #expect(try isEqual(bits, .bits(value: BitVector(values: [.high, .low]))))
        #expect(try !isEqual(bits, .bits(value: BitVector(values: [.low, .high]))))
        #expect(try isEqual(logics, .logics(value: LogicVector(values: [.high, .low]))))
        #expect(try !isEqual(logics, .logics(value: LogicVector(values: [.high, .unknown]))))
        #expect(try isEqual(hex, .hexademical(value: HexVector(values: [.ten, .one]))))
        #expect(try !isEqual(hex, .hexademical(value: HexVector(values: [.one, .ten]))))
        #expect(try isEqual(octal, .octal(value: OctalVector(values: [.one, .two]))))
        #expect(try !isEqual(octal, .octal(value: OctalVector(values: [.two, .one]))))
        let sameIndexed = IndexedVector(values: [IndexedValue(index: .others, value: .bit(value: .high))])
        let otherIndexed = IndexedVector(values: [IndexedValue(index: .others, value: .bit(value: .low))])
        #expect(try isEqual(indexed, .indexed(values: sameIndexed)))
        #expect(try !isEqual(indexed, .indexed(values: otherIndexed)))
    }

    /// Test bit vectors and logic vectors are compared by value.
    @Test
    func vectorEqualityBitsAndLogics() throws {
        #expect(try isEqual(bits, logics))
        #expect(try isEqual(logics, bits))
        #expect(try !isEqual(bits, .logics(value: LogicVector(values: [.high, .high]))))
        #expect(try !isEqual(.logics(value: LogicVector(values: [.high, .unknown])), bits))
    }

    /// Test different vector kinds are not equal.
    @Test
    func vectorEqualityDifferentKinds() throws {
        #expect(try !isEqual(bits, hex))
        #expect(try !isEqual(hex, octal))
        #expect(try !isEqual(octal, indexed))
        #expect(try !isEqual(indexed, bits))
        #expect(try !isEqual(logics, hex))
    }

    // MARK: Comparable

    /// Test integers are ordered.
    @Test
    func comparableIntegers() {
        #expect(SignalLiteral.integer(value: 1) < .integer(value: 2))
        #expect(!(SignalLiteral.integer(value: 2) < .integer(value: 1)))
        #expect(!(SignalLiteral.integer(value: 2) < .integer(value: 2)))
        #expect(SignalLiteral.integer(value: 2) > .integer(value: 1))
    }

    /// Test decimals are ordered.
    @Test
    func comparableDecimals() {
        #expect(SignalLiteral.decimal(value: 1.5) < .decimal(value: 2.5))
        #expect(!(SignalLiteral.decimal(value: 2.5) < .decimal(value: 1.5)))
        #expect(!(SignalLiteral.decimal(value: 2.5) < .decimal(value: 2.5)))
        #expect(SignalLiteral.decimal(value: 2.5) > .decimal(value: 1.5))
    }

    /// Test other combinations are never less than each other.
    @Test
    func comparableOthers() {
        #expect(!(SignalLiteral.integer(value: 1) < .decimal(value: 2.5)))
        #expect(!(SignalLiteral.decimal(value: 1.5) < .integer(value: 2)))
        #expect(!(SignalLiteral.boolean(value: false) < .boolean(value: true)))
        #expect(!(SignalLiteral.bit(value: .low) < .bit(value: .high)))
        #expect(!(SignalLiteral.logic(value: .low) < .logic(value: .high)))
    }

}
