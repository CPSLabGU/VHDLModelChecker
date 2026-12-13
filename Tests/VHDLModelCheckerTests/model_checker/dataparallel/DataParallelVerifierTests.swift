import Foundation
import TCTLParser
import Testing
import VHDLArrangementStructures
import VHDLKripkeStructures
import VHDLKripkeStructureStorage
@testable import VHDLModelChecker
import VHDLParsing

// swiftlint:disable force_unwrapping
// swiftlint:disable missing_docs

/// Tests for ``DataParallelVerifier``.
@Suite
struct DataParallelVerifierTests {

    /// The name of the state of every node.
    let state = VariableName(rawValue: "S")!

    /// The property of the nodes.
    let x = VariableName(rawValue: "x")!

    /// Create a structure with a node that loops to itself.
    /// - Parameters:
    ///   - holds: Whether `x` holds in the node.
    ///   - energy: The energy that the loop costs.
    private func loop(holds: Bool, energy: ScientificQuantity = .zero) async throws
        -> KripkeStructureIterator<InMemoryStore>
    {
        let node = Node(
            type: .read,
            currentState: state,
            executeOnEntry: false,
            nextState: state,
            properties: [x: .boolean(value: holds)]
        )
        return try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: [node],
                edges: [node: [Edge(target: node, cost: Cost(time: .oneus, energy: energy))]],
                initialStates: [node]
            )
        )
    }

    /// Create a verifier that runs on the CPU.
    private func cpuVerifier(_ structure: KripkeStructureIterator<InMemoryStore>) async throws
        -> DataParallelVerifier
    {
        try await DataParallelVerifier(structure: structure, engine: .CPU)
    }

    /// Parse a requirement.
    private func requirement(_ raw: String) throws -> TCTLParser.Expression {
        try #require(Specification(rawValue: "// spec:language VHDL\n\n\(raw)")).requirements[0]
    }

    /// A requirement that holds at every initial state is satisfied.
    @Test
    func satisfiedRequirement() async throws {
        let verifier = try await cpuVerifier(loop(holds: true))
        #expect(await verifier.check(try requirement("A G x = true")) == .satisfied)
        #expect(await verifier.check(try requirement("{A G x = true}_{t >= 2 us}")) == .satisfied)
    }

    /// A requirement that fails at an initial state is violated.
    @Test
    func violatedRequirement() async throws {
        let verifier = try await cpuVerifier(loop(holds: false))
        #expect(await verifier.check(try requirement("A G x = true")) == .violated)
        #expect(await verifier.check(try requirement("{A F x = true}_{t <= 3 us}")) == .violated)
    }

    /// A verifier checks several requirements of the same structure.
    @Test
    func severalRequirements() async throws {
        let verifier = try await cpuVerifier(loop(holds: true))
        #expect(await verifier.check(try requirement("A F x = true")) == .satisfied)
        #expect(await verifier.check(try requirement("A G x = false")) == .violated)
        #expect(await verifier.check(try requirement("A G x = true")) == .satisfied)
    }

    /// A constraint that is not equal to a value is not supported.
    @Test
    func notEqualConstraintIsUnsupported() async throws {
        let verifier = try await cpuVerifier(loop(holds: true))
        guard case .unsupported = await verifier.check(try requirement("{A G x = true}_{t != 2 us}")) else {
            Issue.record("Expected the requirement to be unsupported.")
            return
        }
    }

    /// A constraint on a cost that the structure does not have is not supported.
    @Test
    func constraintOnMissingCostIsUnsupported() async throws {
        let verifier = try await cpuVerifier(loop(holds: true))
        guard case .unsupported = await verifier.check(try requirement("{A G x = true}_{E < 5 uJ}")) else {
            Issue.record("Expected the requirement to be unsupported.")
            return
        }
    }

    /// A constraint on a cost that the structure has is supported.
    @Test
    func constraintOnEnergyIsSupported() async throws {
        let verifier = try await cpuVerifier(loop(holds: true, energy: .tenuJ))
        #expect(await verifier.check(try requirement("{A G x = true}_{E < 50 uJ}")) == .satisfied)
    }

    /// A node that can be reached without successors is not supported.
    @Test
    func deadlockIsUnsupported() async throws {
        let node = Node(
            type: .read,
            currentState: state,
            executeOnEntry: false,
            nextState: state,
            properties: [x: .boolean(value: true)]
        )
        let structure = try await KripkeStructureIterator(
            structure: KripkeStructure(nodes: [node], edges: [node: []], initialStates: [node])
        )
        let verifier = try await cpuVerifier(structure)
        guard case .unsupported = await verifier.check(try requirement("A G x = true")) else {
            Issue.record("Expected the requirement to be unsupported.")
            return
        }
    }

    /// The CPU is used when it is requested.
    @Test
    func cpuBackendNames() async throws {
        let verifier = try await cpuVerifier(loop(holds: true))
        #expect(verifier.backendName == "CPU")
        #expect(verifier.leafBackendName == "CPU")
    }

}

// swiftlint:enable missing_docs
// swiftlint:enable force_unwrapping
