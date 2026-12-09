import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

/// Test class for ``VHDLModelChecker``.
@Suite
final class VHDLModelCheckerTests: KripkeStructureTestable {

    // swiftlint:disable line_length

    /// A raw specification to test again.
    let specRaw = """
        // spec:language VHDL

        A G operationalMode = '1' and currentState = WaitForFailureReset -> A F RecoveryModeMachine_failureCount = 0
        """

    // swiftlint:enable line_length

    // swiftlint:disable implicitly_unwrapped_optional

    /// The specification to test against.
    var specification: RequirementsSpecification

    // swiftlint:enable implicitly_unwrapped_optional

    /// The iteratore to use when verifying the specification.
    var iterator: KripkeStructureIterator

    /// The model checker to use when verifying the specification.
    let modelChecker = VHDLModelChecker()

    /// A specification that is always satisfied.
    var trueSpecification: RequirementsSpecification {
        // swiftlint:disable:next force_unwrapping
        .tctl(specification: Specification(rawValue: "// spec:language VHDL\n\ntrue")!)
    }

    /// A specification that is never satisfied.
    var falseSpecification: RequirementsSpecification {
        // swiftlint:disable:next force_unwrapping
        .tctl(specification: Specification(rawValue: "// spec:language VHDL\n\nfalse")!)
    }

    /// Initialise the test data before every test.
    override init() {
        // swiftlint:disable:next force_unwrapping
        specification = .tctl(specification: Specification(rawValue: specRaw)!)
        iterator = KripkeStructureIterator(structure: VHDLModelCheckerTests.kripkeStructure)
        super.init()
    }

    /// Test a satisfied specification passes using the default in-memory store.
    @Test
    func verifyPassesByDefault() async {
        await #expect(throws: Never.self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [trueSpecification]
            )
        }
    }

    /// Test satisfied specifications pass when the in-memory store is given explicitly.
    @Test
    func verifyPassesInMemory() async {
        await #expect(throws: Never.self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [trueSpecification, trueSpecification],
                store: .inMemory
            )
        }
    }

    /// Test an unsatisfied specification reports a counter example.
    @Test
    func verifyUnsatisfiedReportsCounterExample() async {
        let error = await #expect(throws: ModelCheckerError.self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [specification],
                store: .inMemory
            )
        }
        guard case .unsatisfied(let branch, _, _)? = error else {
            Issue.record("Expected an unsatisfied error, got \(String(describing: error)).")
            return
        }
        #expect(!branch.isEmpty)
    }

    /// Test an empty list of requirements passes.
    @Test
    func verifyEmptySpecificationPasses() async {
        await #expect(throws: Never.self) {
            try await modelChecker.verify(structure: VHDLModelCheckerTests.kripkeStructure, against: [])
        }
    }

    /// Test an unsatisfied specification throws.
    @Test
    func verifyUnsatisfiedThrows() async {
        await #expect(throws: (any Error).self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [falseSpecification]
            )
        }
    }

    /// Test an unsatisfied specification throws even when other specifications are satisfied.
    @Test
    func verifyAnyUnsatisfiedThrows() async {
        await #expect(throws: (any Error).self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [trueSpecification, falseSpecification, trueSpecification]
            )
        }
    }

    // MARK: Data-parallel algorithm

    /// The result of verifying specifications with an algorithm.
    private func outcome(
        of specifications: [RequirementsSpecification],
        algorithm: VerificationAlgorithm
    ) async -> String {
        do {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: specifications,
                algorithm: algorithm
            )
            return "passed"
        } catch ModelCheckerError.unsatisfied(let branch, let expression, let base) {
            return "unsatisfied \(branch.count) \(expression.rawValue) \(String(describing: base?.rawValue))"
        } catch {
            return "\(error)"
        }
    }

    /// Test the data-parallel algorithm passes a satisfied specification.
    @Test
    func verifyPassesWithDataParallelAlgorithm() async {
        await #expect(throws: Never.self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [trueSpecification, trueSpecification],
                algorithm: .dataParallel
            )
        }
    }

    /// Test the data-parallel algorithm reports the same counter example as the job-based algorithm.
    @Test
    func verifyUnsatisfiedWithDataParallelAlgorithmReportsCounterExample() async {
        let error = await #expect(throws: ModelCheckerError.self) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [specification],
                algorithm: .dataParallel
            )
        }
        guard case .unsatisfied(let branch, _, _)? = error else {
            Issue.record("Expected an unsatisfied error, got \(String(describing: error)).")
            return
        }
        #expect(!branch.isEmpty)
        let jobs = await outcome(of: [specification], algorithm: .jobs)
        let dataParallel = await outcome(of: [specification], algorithm: .dataParallel)
        #expect(jobs == dataParallel)
    }

    /// Test an unsatisfied specification throws with the data-parallel algorithm even when other
    /// specifications are satisfied.
    @Test
    func verifyAnyUnsatisfiedThrowsWithDataParallelAlgorithm() async {
        let result = await outcome(
            of: [trueSpecification, falseSpecification, trueSpecification],
            algorithm: .dataParallel
        )
        #expect(result.hasPrefix("unsatisfied"))
    }

    /// Test requirements that the data-parallel algorithm cannot evaluate are checked with jobs.
    @Test
    func verifyUnsupportedRequirementsFallBackToJobs() async throws {
        let raw = "// spec:language VHDL\n\n{A G true}_{t != 5 us}\n\ntrue"
        let unsupported = RequirementsSpecification.tctl(
            specification: try #require(Specification(rawValue: raw))
        )
        let jobs = await outcome(of: [unsupported], algorithm: .jobs)
        let dataParallel = await outcome(of: [unsupported], algorithm: .dataParallel)
        #expect(jobs == dataParallel)
    }

    /// Test the SQLite store is not supported.
    @Test
    func verifySQLiteNotSupported() async {
        await #expect(throws: UnrecoverableError.notSupported) {
            try await modelChecker.verify(
                structure: VHDLModelCheckerTests.kripkeStructure,
                against: [trueSpecification],
                store: .sqlite,
                path: "test.db"
            )
        }
    }

    /// Test verifying with a custom checker.
    @Test
    func verifyWithChecker() async {
        let checker = TCTLModelChecker(store: InMemoryDataStore())
        await #expect(throws: Never.self) {
            try await modelChecker.verify(
                checker: checker,
                structure: VHDLModelCheckerTests.kripkeStructure,
                specification: [trueSpecification]
            )
        }
        await #expect(throws: (any Error).self) {
            try await modelChecker.verify(
                checker: checker,
                structure: VHDLModelCheckerTests.kripkeStructure,
                specification: [falseSpecification]
            )
        }
    }

    // /// Test a basic verification.
    // func testBasicVerification() throws {
    //     let validStates = kripkeStructure.ringlets.flatMap {
    //         var states: [KripkeNode] = []
    //         if $0.read.properties[VariableName(rawValue: "RecoveryModeMachine_failureCount")!] ==
    //             .integer(value: 3) {
    //             states.append(KripkeNode.read(node: $0.read, currentState: $0.state))
    //         }
    //         if $0.write.properties[VariableName(rawValue: "RecoveryModeMachine_failureCount")!] ==
    //             .integer(value: 3) {
    //             states.append(KripkeNode.write(node: $0.write, currentState: $0.state))
    //         }
    //         return states
    //     }
    //     print("Valid States: \(validStates.count)")
    //     try modelChecker.verify(against: specification)
    // }

    // /// Test that the `validNodeExactly` method fetches the correct nodes.
    // func testLanguageValidNodesExactly() throws {
    //     let requirement = LanguageExpression.vhdl(expression: .conditional(expression: .comparison(
    //         value: .equality(
    //             lhs: .reference(variable: .variable(reference: .variable(name: .failureCount))),
    //             rhs: .literal(value: .integer(value: 3))
    //         )
    //     )))
    //     let validNodes = try modelChecker.validNodesExactly(for: requirement)
    //     var expected: [KripkeNode] = []
    //     kripkeStructure.ringlets.forEach {
    //         if $0.read.properties[.failureCount] == .integer(value: 3) {
    //             expected.append(KripkeNode.read(node: $0.read, currentState: $0.state))
    //         }
    //         if $0.write.properties[.failureCount] == .integer(value: 3) {
    //             expected.append(KripkeNode.write(node: $0.write, currentState: $0.state))
    //         }
    //     }
    //     let expectedSet = Set(expected)
    //     let result = Set(validNodes.compactMap { self.modelChecker.iterator.nodes[$0] })
    //     let validNodes2 = try modelChecker.validNodes(for: GloballyQuantifiedExpression.always(
    //         expression: .globally(expression: .implies(
    //             lhs: .language(expression: requirement),
    //             rhs: .language(expression: .vhdl(expression: .conditional(expression: .comparison(
    //                 value: .equality(
    //                     lhs: .reference(variable: .variable(reference: .variable(name: .recoveryMode))),
    //                     rhs: .literal(value: .bit(value: .high))
    //                 )
    //             ))))
    //         ))
    //     ))
    //     let result2 = Set(validNodes2.compactMap { self.modelChecker.iterator.nodes[$0] })
    // }
}
