import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
@testable import VHDLModelChecker
import VHDLParsing

// swiftlint:disable missing_docs
// swiftlint:disable force_unwrapping

/// Regression tests for requirements that contain nested quantified expressions.
///
/// Every case is small enough to be checked by hand. The expected outcome is written next to each case.
@Suite
struct TCTLModelCheckerNestedSessionTests {

    /// Verify a requirement over a structure of nodes with a boolean `x`.
    /// - Parameters:
    ///   - values: The value of `x` in each node.
    ///   - edges: The successors of each node.
    ///   - initial: The initial nodes.
    ///   - requirement: The requirement to verify.
    /// - Returns: Whether the requirement holds.
    private func holds(
        values: [Bool],
        edges: [[Int]],
        initial: [Int] = [0],
        requirement: String
    ) async throws -> Bool {
        let x = VariableName(rawValue: "x")!
        let nodes = values.enumerated().map { index, value in
            let state = VariableName(rawValue: "S\(index)")!
            return Node(
                type: .read,
                currentState: state,
                executeOnEntry: false,
                nextState: state,
                properties: [x: .boolean(value: value)]
            )
        }
        var graph: [Node: [Edge]] = [:]
        for (index, targets) in edges.enumerated() {
            graph[nodes[index]] = targets.map { Edge(target: nodes[$0], cost: .zero) }
        }
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(
                nodes: nodes,
                edges: graph,
                initialStates: Set(initial.map { nodes[$0] })
            )
        )
        let specification = try #require(
            Specification(rawValue: "// spec:language VHDL\n\n\(requirement)")
        )
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        do {
            try await checker.check(structure: iterator, specification: specification)
            return true
        } catch ModelCheckerError.unsatisfied {
            return false
        }
    }

    /// Parentheses around a quantified expression do not change its meaning.
    ///
    /// Node 0 has `x` and goes to nodes 1 and 2. Node 1 has no `x` and node 2 does, so `A X (x = false)`
    /// is false at node 0 and its negation holds.
    @Test(arguments: ["!(A X (x = false))", "!A X (x = false)", "!A X x = false"])
    func parenthesesDoNotChangeMeaning(requirement: String) async throws {
        let result = try await holds(
            values: [true, false, true],
            edges: [[1, 2], [1], [2]],
            requirement: requirement
        )
        #expect(result)
    }

    /// A failure in a nested quantified expression does not let the enclosing one succeed as well.
    ///
    /// Every node has `x`, so `A F (x = false)` is false, and so is `A F (A F (x = false))`.
    @Test(arguments: ["!(A F (A F (x = false)))", "!A F A F x = false"])
    func nestedFailureFailsTheEnclosingExpression(requirement: String) async throws {
        let result = try await holds(
            values: [true, true],
            edges: [[1], [1, 0]],
            initial: [1],
            requirement: requirement
        )
        #expect(result)
    }

    /// A nested quantified expression finishing does not finish the expression that contains it.
    ///
    /// `A X (A X x)` needs both successors of node 0 to pass. Node 3 leads back to node 0, which has no
    /// `x`, so it fails. Node 1 passes, which must not be enough. No node satisfies it, so
    /// `E F (A X (A X x))` is false.
    @Test
    func nestedSessionDoesNotCompleteItsParent() async throws {
        let result = try await holds(
            values: [false, false, true, false],
            edges: [[3, 1], [2], [0], [0]],
            requirement: "E F (A X (A X (!(x = false))))"
        )
        #expect(!result)
    }

    /// Requirements that are violated still fail.
    @Test
    func violatedRequirementsStillFail() async throws {
        let result = try await holds(
            values: [true, false],
            edges: [[1], [0, 1]],
            requirement: "!(A X (x = false))"
        )
        #expect(!result)
    }

}

// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
