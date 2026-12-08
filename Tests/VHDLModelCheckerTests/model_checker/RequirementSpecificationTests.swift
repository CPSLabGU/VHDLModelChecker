import Foundation
import TCTLParser
import Testing
@testable import VHDLModelChecker

/// Test suite for ``RequirementsSpecification``.
@Suite
struct RequirementSpecificationTests {

    /// A valid TCTL specification.
    let rawValue = """
        // spec:language VHDL

        A G x = true
        """

    /// The parsed specification.
    var specification: TCTLParser.Specification {
        // swiftlint:disable:next force_unwrapping
        TCTLParser.Specification(rawValue: rawValue)!
    }

    /// Test the `tctl` case initialises from a valid raw value.
    @Test
    func initFromValidRawValue() {
        let requirements = RequirementsSpecification(rawValue: rawValue)
        #expect(requirements == .tctl(specification: specification))
    }

    /// Test the raw value initialiser fails for an invalid specification.
    @Test
    func initFromInvalidRawValue() {
        #expect(RequirementsSpecification(rawValue: "") == nil)
        #expect(RequirementsSpecification(rawValue: "not a specification") == nil)
    }

    /// Test the raw value matches the underlying specification.
    @Test
    func testRawValue() {
        let requirements = RequirementsSpecification.tctl(specification: specification)
        #expect(requirements.rawValue == specification.rawValue)
    }

    /// Test the raw value round trips.
    @Test
    func rawValueRoundTrip() {
        let requirements = RequirementsSpecification.tctl(specification: specification)
        #expect(RequirementsSpecification(rawValue: requirements.rawValue) == requirements)
    }

    /// Test equality and hashing.
    @Test
    func equalityAndHashing() {
        let requirements = RequirementsSpecification.tctl(specification: specification)
        let same = RequirementsSpecification.tctl(specification: specification)
        let other = RequirementsSpecification(
            rawValue: """
                // spec:language VHDL

                E F y = true
                """
            // swiftlint:disable:next force_unwrapping
        )!
        #expect(requirements == same)
        #expect(Set([requirements, same]).count == 1)
        #expect(requirements != other)
        #expect(Set([requirements, other]).count == 2)
    }

    /// Test the specification survives an encode/decode round trip.
    @Test
    func codableRoundTrip() throws {
        let requirements = RequirementsSpecification.tctl(specification: specification)
        let data = try JSONEncoder().encode(requirements)
        #expect(try JSONDecoder().decode(RequirementsSpecification.self, from: data) == requirements)
    }

}
