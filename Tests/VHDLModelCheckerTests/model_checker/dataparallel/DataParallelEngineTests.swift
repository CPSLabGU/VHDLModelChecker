import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
import VHDLKripkeStructureStorage
@testable import VHDLModelChecker
import VHDLParsing

// swiftlint:disable missing_docs
// swiftlint:disable force_unwrapping
// swiftlint:disable file_length
// swiftlint:disable type_body_length
// swiftlint:disable function_body_length

/// A deterministic random number generator.
private struct SeededGenerator: RandomNumberGenerator {

    /// The state of the generator.
    var state: UInt64

    /// Generate the next number.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

}

/// Tests the data-parallel engine against the job-based checker.
@Suite
struct DataParallelEngineTests {

    /// The outcome of verifying a requirement.
    enum Outcome: Equatable, CustomStringConvertible {

        /// The requirement holds.
        case passed

        /// The requirement does not hold.
        case failed

        /// Verification stopped with another error.
        case other

        /// A description of the outcome.
        var description: String {
            switch self {
            case .passed:
                return "passed"
            case .failed:
                return "failed"
            case .other:
                return "other"
            }
        }

    }

    /// The number of random structures checked per seed.
    private static let casesPerSeed = 10

    /// The number of seeds to check.
    ///
    /// Set `CTL_FUZZ_SEEDS` to check more.
    private static let seedCount = Int(ProcessInfo.processInfo.environment["CTL_FUZZ_SEEDS"] ?? "") ?? 300

    /// The nesting depth of the requirements.
    ///
    /// Set `CTL_FUZZ_DEPTH` to check deeper requirements.
    private static let depth = Int(ProcessInfo.processInfo.environment["CTL_FUZZ_DEPTH"] ?? "") ?? 3

    /// The largest number of nodes in a structure.
    ///
    /// Set `CTL_FUZZ_NODES` to check larger structures.
    private static let maxNodes = Int(ProcessInfo.processInfo.environment["CTL_FUZZ_NODES"] ?? "") ?? 8

    /// The properties of the nodes.
    private let names = ["x", "y", "z"].map { VariableName(rawValue: $0)! }

    /// Bit sets behave like sets of integers.
    @Test
    func bitSetOperations() {
        var set = BitSet(count: 70)
        #expect(set.isEmpty)
        set[3] = true
        set[69] = true
        #expect(set.population == 2)
        #expect(set[3] && set[69] && !set[4])
        let inverted = set.inverted()
        #expect(inverted.population == 68)
        #expect(!inverted[69])
        #expect((set & inverted).isEmpty)
        #expect((set | inverted).population == 70)
        set[3] = false
        #expect(set.population == 1)
        #expect(BitSet(count: 65, repeating: true).population == 65)
    }

    /// The reverse graph lists the sources of every edge.
    @Test
    func reverseGraph() {
        let structure = CompactKripkeStructure(
            offsets: [0, 2, 3, 4],
            targets: [1, 2, 2, 0],
            initialStates: [0]
        )
        #expect(structure.nodeCount == 3)
        #expect(structure.edgeCount == 4)
        #expect(Array(structure.predecessors(of: 2)) == [0, 1])
        #expect(Array(structure.predecessors(of: 0)) == [2])
        #expect(structure.reachableNodes().population == 3)
    }

    /// Plans share repeated subformulas and reject unsupported expressions.
    @Test
    func plans() throws {
        let supported = try #require(
            Specification(rawValue: "// spec:language VHDL\n\nA G (x = true) ^ A F (x = true)")
        )
        let plan = try #require(FormulaPlan(expression: supported.requirements[0].normalised))
        #expect(plan.leaves.count == 1)
        let constrained = try #require(
            Specification(rawValue: "// spec:language VHDL\n\n{A G x = true}_{t < 2 us}")
        )
        #expect(FormulaPlan(expression: constrained.requirements[0].normalised) == nil)
    }

    /// The engine finds deadlocks that can be reached.
    @Test
    func deadlocksAreReported() async throws {
        let structure = CompactKripkeStructure(offsets: [0, 1, 1], targets: [1], initialStates: [0])
        let spec = try #require(Specification(rawValue: "// spec:language VHDL\n\nA G x = true"))
        let plan = try #require(FormulaPlan(expression: spec.requirements[0].normalised))
        let engine = DataParallelEngine(
            structure: structure,
            leaves: NodeLeafTruth(nodes: []),
            backend: CPUFixpointBackend()
        )
        await #expect(throws: DataParallelError.self) {
            try await engine.satisfiedNodes(plan)
        }
    }

    /// The engine gives the same answers when language expressions are evaluated by a kernel.
    @Test(arguments: 0..<DataParallelEngineTests.seedCount)
    func kernelLeavesMatchNodeLeaves(seed: Int) async throws {
        var generator = SeededGenerator(state: UInt64(seed) &+ 1_000_003)
        for _ in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let expression = makeExpression(depth: Self.depth, &generator)
            guard
                let specification = Specification(
                    rawValue: "// spec:language VHDL\n\n\(expression.rawValue)"
                ),
                specification.requirements.count == 1
            else {
                continue
            }
            let requirement = specification.requirements[0]
            let expected = try await naiveOutcome(of: requirement, on: iterator)
            let actual = try await dataParallelOutcome(
                of: requirement,
                on: iterator,
                backend: CPUFixpointBackend(),
                kernelLeaves: true
            )
            let description = try await describe(iterator)
            #expect(actual == expected, "\(requirement.rawValue)\n\(description)")
        }
    }

    #if canImport(Metal)
    /// The Metal backend agrees with the naive fixpoint evaluation on random structures and requirements.
    @Test(arguments: 0..<DataParallelEngineTests.seedCount)
    func metalBackendMatchesNaiveFixpoints(seed: Int) async throws {
        guard let backend = MetalFixpointBackend() else {
            return
        }
        var generator = SeededGenerator(state: UInt64(seed) &+ 2_000_003)
        for _ in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let expression = makeExpression(depth: Self.depth, &generator)
            guard
                let specification = Specification(
                    rawValue: "// spec:language VHDL\n\n\(expression.rawValue)"
                ),
                specification.requirements.count == 1
            else {
                continue
            }
            let requirement = specification.requirements[0]
            let expected = try await naiveOutcome(of: requirement, on: iterator)
            let actual = try await dataParallelOutcome(of: requirement, on: iterator, backend: backend)
            let description = try await describe(iterator)
            #expect(actual == expected, "\(requirement.rawValue)\n\(description)")
        }
    }

    /// The Metal backend computes exactly the same set of nodes as the CPU backend.
    @Test(arguments: 0..<DataParallelEngineTests.seedCount)
    func metalBackendMatchesCPUBackend(seed: Int) async throws {
        guard let metal = MetalFixpointBackend() else {
            return
        }
        var generator = SeededGenerator(state: UInt64(seed) &+ 3_000_003)
        for _ in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let expression = makeExpression(depth: Self.depth, &generator)
            guard
                let specification = Specification(
                    rawValue: "// spec:language VHDL\n\n\(expression.rawValue)"
                ),
                let plan = FormulaPlan(expression: specification.requirements[0].normalised)
            else {
                continue
            }
            let table = try await LeafNodeTable(structure: iterator)
            let structure = try await CompactKripkeStructure(
                structure: iterator,
                nodeIndexes: table.nodeIndexes
            )
            let leaves = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
            let engine = DataParallelEngine(
                structure: structure,
                leaves: leaves,
                backend: CPUFixpointBackend()
            )
            let cpu = try await engine.satisfiedNodes(plan)
            let gpu = try await DataParallelEngine(structure: structure, leaves: leaves, backend: metal)
                .satisfiedNodes(plan)
            let description = try await describe(iterator)
            #expect(cpu == gpu, "\(specification.requirements[0].rawValue)\n\(description)")
        }
    }
    #endif

    /// The engine agrees with a naive fixpoint evaluation on random structures and requirements.
    ///
    /// The job-based checker is also run on every case, with and without parentheses, and must agree.
    @Test(arguments: 0..<DataParallelEngineTests.seedCount)
    func matchesNaiveFixpoints(seed: Int) async throws {
        var generator = SeededGenerator(state: UInt64(seed))
        var compared = 0
        for index in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let expression = makeExpression(depth: Self.depth, &generator)
            guard
                let specification = Specification(
                    rawValue: "// spec:language VHDL\n\n\(expression.rawValue)"
                ),
                specification.requirements.count == 1
            else {
                continue
            }
            let requirement = specification.requirements[0]
            let actual = try await dataParallelOutcome(of: requirement, on: iterator)
            let naive = try await naiveOutcome(of: requirement, on: iterator)
            compared += 1
            let structureDescription = try await describe(iterator)
            let description = """
                seed \(seed) case \(index)
                requirement: \(requirement.rawValue)
                structure: \(structureDescription)
                """
            #expect(actual == naive, "data-parallel \(actual) but naive \(naive)\n\(description)")
            let jobs = await outcome(of: specification, on: iterator)
            if jobs != .other {
                #expect(jobs == naive, "job checker \(jobs) but correct result \(naive)\n\(description)")
            }
            let canonical = Specification(
                configuration: specification.configuration,
                requirements: [withoutParentheses(requirement)]
            )
            let canonicalJobs = await outcome(of: canonical, on: iterator)
            if canonicalJobs != .other {
                #expect(
                    canonicalJobs == naive,
                    "job checker without parentheses \(canonicalJobs) but correct \(naive)\n\(description)"
                )
            }
        }
        #expect(compared > 0)
    }

    /// Remove every pair of parentheses from an expression, keeping its structure.
    private func withoutParentheses(_ expression: TCTLParser.Expression) -> TCTLParser.Expression {
        switch expression {
        case .precedence(let inner):
            return withoutParentheses(inner)
        case .not(let inner):
            return .not(expression: withoutParentheses(inner))
        case .conjunction(let lhs, let rhs):
            return .conjunction(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        case .disjunction(let lhs, let rhs):
            return .disjunction(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        case .implies(let lhs, let rhs):
            return .implies(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        case .equivalence(let lhs, let rhs):
            return .equivalence(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        case .quantified(let quantified):
            switch quantified {
            case .always(let path):
                return .quantified(expression: .always(expression: withoutParentheses(path)))
            case .eventually(let path):
                return .quantified(expression: .eventually(expression: withoutParentheses(path)))
            }
        case .language, .constrained:
            return expression
        }
    }

    /// Remove every pair of parentheses from a path expression.
    private func withoutParentheses(_ path: PathQuantifiedExpression) -> PathQuantifiedExpression {
        switch path {
        case .next(let inner):
            return .next(expression: withoutParentheses(inner))
        case .globally(let inner):
            return .globally(expression: withoutParentheses(inner))
        case .finally(let inner):
            return .finally(expression: withoutParentheses(inner))
        case .until(let lhs, let rhs):
            return .until(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        case .weak(let lhs, let rhs):
            return .weak(lhs: withoutParentheses(lhs), rhs: withoutParentheses(rhs))
        }
    }

    /// Evaluate a requirement with the textbook fixpoint equations.
    private func naiveOutcome(
        of requirement: TCTLParser.Expression,
        on iterator: KripkeStructureIterator<InMemoryStore>
    ) async throws -> Outcome {
        let table = try await LeafNodeTable(structure: iterator)
        let structure = try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let leaves = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
        let satisfied = try naiveNodes(requirement.normalised, structure: structure, leaves: leaves)
        return structure.initialStates.allSatisfy { satisfied.contains(Int($0)) } ? .passed : .failed
    }

    /// The nodes satisfying a normalised expression.
    private func naiveNodes(
        _ expression: TCTLParser.Expression,
        structure: CompactKripkeStructure,
        leaves: NodeLeafTruth
    ) throws -> Set<Int> {
        let all = Set(0..<structure.nodeCount)
        func nodes(_ expression: TCTLParser.Expression) throws -> Set<Int> {
            try naiveNodes(expression, structure: structure, leaves: leaves)
        }
        func allNext(_ set: Set<Int>) -> Set<Int> {
            all.filter { structure.successors(of: $0).allSatisfy { set.contains(Int($0)) } }
        }
        func fixpoint(from start: Set<Int>, _ step: (Set<Int>) -> Set<Int>) -> Set<Int> {
            var current = start
            while true {
                let next = step(current)
                if next == current {
                    return current
                }
                current = next
            }
        }
        switch expression {
        case .language(let expression):
            let truth = leaves.evaluate(expression)
            return all.filter { truth.satisfied[$0] }
        case .precedence(let expression):
            return try nodes(expression)
        case .not(let expression):
            return all.subtracting(try nodes(expression))
        case .conjunction(let lhs, let rhs):
            return try nodes(lhs).intersection(nodes(rhs))
        case .disjunction(let lhs, let rhs):
            return try nodes(lhs).union(nodes(rhs))
        case .implies(let lhs, let rhs):
            return all.subtracting(try nodes(lhs)).union(try nodes(rhs))
        case .equivalence(let lhs, let rhs):
            let lhs = try nodes(lhs)
            let rhs = try nodes(rhs)
            return lhs.intersection(rhs).union(all.subtracting(lhs).intersection(all.subtracting(rhs)))
        case .quantified(.always(.next(let expression))):
            return allNext(try nodes(expression))
        case .quantified(.always(.globally(let expression))):
            let operand = try nodes(expression)
            return fixpoint(from: all) { operand.intersection(allNext($0)) }
        case .quantified(.always(.finally(let expression))):
            let operand = try nodes(expression)
            return fixpoint(from: []) { operand.union(allNext($0)) }
        case .quantified(.always(.until(let lhs, let rhs))):
            let guarded = try nodes(lhs)
            let target = try nodes(rhs)
            return fixpoint(from: []) { target.union(guarded.intersection(allNext($0))) }
        case .quantified(.always(.weak(let lhs, let rhs))):
            let guarded = try nodes(lhs)
            let target = try nodes(rhs)
            return fixpoint(from: all) { target.union(guarded.intersection(allNext($0))) }
        default:
            throw DataParallelError.leaf(.notSupported)
        }
    }

    /// Verify a requirement using the job-based checker.
    private func outcome(of specification: Specification, on iterator: KripkeStructureIterator<InMemoryStore>)
        async
        -> Outcome
    {
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        do {
            try await checker.check(structure: iterator, specification: specification)
            return .passed
        } catch ModelCheckerError.unsatisfied {
            return .failed
        } catch {
            return .other
        }
    }

    /// Verify a requirement using the data-parallel engine.
    private func dataParallelOutcome(
        of requirement: TCTLParser.Expression,
        on iterator: KripkeStructureIterator<InMemoryStore>
    ) async throws -> Outcome {
        try await dataParallelOutcome(of: requirement, on: iterator, backend: CPUFixpointBackend())
    }

    /// Verify a requirement using the data-parallel engine and a backend.
    private func dataParallelOutcome<Backend: FixpointBackend>(
        of requirement: TCTLParser.Expression,
        on iterator: KripkeStructureIterator<InMemoryStore>,
        backend: Backend,
        kernelLeaves: Bool = false
    ) async throws -> Outcome {
        let table = try await LeafNodeTable(structure: iterator)
        let structure = try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let nodeLeaves = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
        let leaves: any LeafTruthProvider
        if kernelLeaves {
            let kernel = ReferenceLeafKernel()
            try await kernel.load(table: table)
            leaves = LeafTableTruth(table: table, kernel: kernel, fallback: nodeLeaves)
        } else {
            leaves = nodeLeaves
        }
        let engine = DataParallelEngine(structure: structure, leaves: leaves, backend: backend)
        guard let plan = FormulaPlan(expression: requirement.normalised) else {
            return .other
        }
        return try await engine.failingInitialStates(plan).isEmpty ? .passed : .failed
    }

    /// Create a random structure where every node has at least one successor.
    private func makeStructure(_ generator: inout SeededGenerator) async throws -> KripkeStructureIterator<
        InMemoryStore
    > {
        let count = Int.random(in: 2...Self.maxNodes, using: &generator)
        let nodes = (0..<count)
            .map { index in
                let state = VariableName(rawValue: "S\(index)")!
                var properties: [VariableName: SignalLiteral] = [:]
                for name in names {
                    properties[name] = .boolean(value: Bool.random(using: &generator))
                }
                return Node(
                    type: index == 0 || Bool.random(using: &generator) ? .read : .write,
                    currentState: state,
                    executeOnEntry: false,
                    nextState: state,
                    properties: properties
                )
            }
        var edges: [Node: [Edge]] = [:]
        for node in nodes {
            let degree = Int.random(in: 1...3, using: &generator)
            edges[node] = (0..<degree)
                .map { _ in
                    Edge(target: nodes[Int.random(in: 0..<count, using: &generator)], cost: .zero)
                }
        }
        var initial: Set<Node> = [nodes[0]]
        if let other = nodes.dropFirst().randomElement(using: &generator), Bool.random(using: &generator) {
            initial.insert(other)
        }
        return try await KripkeStructureIterator(
            structure: KripkeStructure(nodes: nodes, edges: edges, initialStates: initial)
        )
    }

    /// Create a random expression.
    private func makeExpression(depth: Int, _ generator: inout SeededGenerator) -> TCTLParser.Expression {
        guard depth > 0, Int.random(in: 0..<6, using: &generator) != 0 else {
            let name = names.randomElement(using: &generator)!.rawValue
            let value = Bool.random(using: &generator)
            return .language(expression: LanguageExpression(rawValue: "\(name) = \(value)")!)
        }
        func sub() -> TCTLParser.Expression {
            .precedence(expression: makeExpression(depth: depth - 1, &generator))
        }
        switch Int.random(in: 0..<7, using: &generator) {
        case 0:
            return .not(expression: sub())
        case 1:
            return .conjunction(lhs: sub(), rhs: sub())
        case 2:
            return .disjunction(lhs: sub(), rhs: sub())
        case 3:
            return .implies(lhs: sub(), rhs: sub())
        default:
            let path: PathQuantifiedExpression
            switch Int.random(in: 0..<5, using: &generator) {
            case 0:
                path = .next(expression: sub())
            case 1:
                path = .globally(expression: sub())
            case 2:
                path = .finally(expression: sub())
            case 3:
                path = .until(lhs: sub(), rhs: sub())
            default:
                path = .weak(lhs: sub(), rhs: sub())
            }
            return .quantified(
                expression: Bool.random(using: &generator)
                    ? .always(expression: path) : .eventually(expression: path)
            )
        }
    }

    /// Describe a structure so that a failing case can be reproduced.
    private func describe(_ iterator: KripkeStructureIterator<InMemoryStore>) async throws -> String {
        let table = try await LeafNodeTable(structure: iterator)
        let structure = try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        var nodes: [UUID: Node] = [:]
        for id in table.nodeIndexes.keys {
            nodes[id] = try await iterator.store.node(id: id)
        }
        let values = table.nodeIndexes.sorted { $0.value < $1.value }
            .map { id, index -> String in
                let node = nodes[id]!
                let properties = names.map { name -> String in
                    "\(name.rawValue)=\(node.properties[name]?.rawValue ?? "?")"
                }
                let successors = Array(structure.successors(of: index))
                return "\(index)[\(properties.joined(separator: ","))]->\(successors)"
            }
        return "initial \(structure.initialStates) " + values.joined(separator: " ")
    }

}

// swiftlint:enable function_body_length
// swiftlint:enable type_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
// swiftlint:enable file_length
