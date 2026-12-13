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
// swiftlint:disable cyclomatic_complexity

/// A deterministic random number generator.
private struct WindowGenerator: RandomNumberGenerator {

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

/// Something that the explicit-state evaluation cannot do.
private struct UnsupportedExpression: Error {}

private struct ExplicitStructure {
    let nodes: [UUID: Node]
    let edges: [UUID: [NodeEdge]]
    let initialStates: [UUID]
    let granularities: [ConstraintSymbol: ScientificQuantity]

    init(iterator: KripkeStructureIterator<InMemoryStore>) async throws {
        var nodes: [UUID: Node] = [:]
        var edges: [UUID: [NodeEdge]] = [:]
        var cursor: StoreCursor?
        repeat {
            let page = try await iterator.store.nodes(after: cursor, limit: 1024)
            for view in page.items {
                nodes[view.id] = view.node
                var outgoing: [NodeEdge] = []
                for edge in try await iterator.store.edges(node: view.id) {
                    let target = try #require(try await iterator.store.id(node: edge.target))
                    outgoing.append(NodeEdge(cost: edge.cost, destination: target))
                }
                edges[view.id] = outgoing
            }
            cursor = page.nextCursor
        } while cursor != nil
        var initialStates: [UUID] = []
        cursor = nil
        repeat {
            let page = try await iterator.store.initialNodes(after: cursor, limit: 1024)
            initialStates.append(contentsOf: page.items.map(\.id))
            cursor = page.nextCursor
        } while cursor != nil
        self.nodes = nodes
        self.edges = edges
        self.initialStates = initialStates
        self.granularities = await iterator.granularities
    }
}

/// Evaluates expressions that are not constrained over the nodes of a structure with explicit sets.
private final class ExplicitStates {

    /// The structure.
    let iterator: ExplicitStructure

    /// The nodes that satisfy expressions that have already been evaluated.
    private var cache: [TCTLParser.Expression: Set<UUID>] = [:]

    /// Every node.
    private var everything: Set<UUID> {
        Set(iterator.nodes.keys)
    }

    /// Create the evaluator.
    init(iterator: ExplicitStructure) {
        self.iterator = iterator
    }

    /// Whether a node satisfies an expression.
    func holds(_ expression: TCTLParser.Expression, at node: UUID) throws -> Bool {
        try nodes(satisfying: expression).contains(node)
    }

    /// The nodes that satisfy an expression, where quantified expressions are not constrained.
    func nodes(satisfying expression: TCTLParser.Expression) throws -> Set<UUID> {
        if let cached = cache[expression] {
            return cached
        }
        let result: Set<UUID>
        switch expression {
        case .language(let language):
            result = Set(iterator.nodes.filter { (try? language.verify(node: $0.value)) != nil }.keys)
        case .precedence(let inner):
            result = try nodes(satisfying: inner)
        case .not(let inner):
            result = everything.subtracting(try nodes(satisfying: inner))
        case .conjunction(let lhs, let rhs):
            result = try nodes(satisfying: lhs).intersection(try nodes(satisfying: rhs))
        case .disjunction(let lhs, let rhs):
            result = try nodes(satisfying: lhs).union(try nodes(satisfying: rhs))
        case .quantified(.always(let path)):
            result = try nodes(satisfying: path)
        default:
            throw UnsupportedExpression()
        }
        cache[expression] = result
        return result
    }

    /// The nodes whose successors are all in a set.
    private func allSuccessors(in set: Set<UUID>) -> Set<UUID> {
        Set(
            iterator.nodes.keys.filter { node in
                (iterator.edges[node] ?? []).allSatisfy { set.contains($0.destination) }
            }
        )
    }

    /// The nodes that satisfy a path quantified over all paths, as a fixpoint.
    private func nodes(satisfying path: PathQuantifiedExpression) throws -> Set<UUID> {
        func iterate(from start: Set<UUID>, _ step: (Set<UUID>) -> Set<UUID>) -> Set<UUID> {
            var current = start
            while true {
                let next = step(current)
                if next == current {
                    return current
                }
                current = next
            }
        }
        switch path {
        case .next(let operand):
            return allSuccessors(in: try nodes(satisfying: operand))
        case .globally(let operand):
            let set = try nodes(satisfying: operand)
            return iterate(from: everything) { set.intersection(allSuccessors(in: $0)) }
        case .finally(let operand):
            let set = try nodes(satisfying: operand)
            return iterate(from: []) { set.union(allSuccessors(in: $0)) }
        case .until(let lhs, let rhs):
            let (left, right) = (try nodes(satisfying: lhs), try nodes(satisfying: rhs))
            return iterate(from: []) { right.union(left.intersection(allSuccessors(in: $0))) }
        case .weak(let lhs, let rhs):
            let (left, right) = (try nodes(satisfying: lhs), try nodes(satisfying: rhs))
            return iterate(from: everything) { right.union(left.intersection(allSuccessors(in: $0))) }
        }
    }

}

/// Tests the evaluation of windows of time and energy against an explicit-state implementation and the
/// job-based checker.
@Suite
struct WindowedEngineTests {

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

    /// The kinds of cost that a window can constrain.
    enum ConstrainedCosts: Sendable {

        /// Only time.
        case time

        /// Only energy.
        case energy

        /// Both time and energy.
        case both

    }

    /// The features that random requirements use.
    struct Configuration: Sendable, CustomStringConvertible {

        /// The name of the configuration.
        let name: String

        /// Whether the operands of a quantified expression can be quantified expressions.
        let nested: Bool

        /// Whether the constrained expression can be quantified over some paths.
        let existential: Bool

        /// The kinds of cost that the windows constrain.
        let costs: [ConstrainedCosts]

        /// Distinguishes the random numbers of this configuration.
        let salt: UInt64

        /// A description of the configuration.
        var description: String {
            name
        }

    }

    /// A node together with the cost accumulated since the window opened.
    private struct State: Hashable {

        /// The node.
        let node: UUID

        /// The window, which contains the accumulated cost.
        let window: ConstrainedWindow

    }

    /// The configurations that are checked.
    static let configurations = [
        Configuration(name: "time", nested: false, existential: false, costs: [.time], salt: 0),
        Configuration(name: "nested operands", nested: true, existential: false, costs: [.time], salt: 1),
        Configuration(name: "existential", nested: false, existential: true, costs: [.time], salt: 2),
        Configuration(name: "energy", nested: false, existential: false, costs: [.energy], salt: 3),
        Configuration(name: "time and energy", nested: false, existential: false, costs: [.both], salt: 4),
        Configuration(
            name: "everything",
            nested: true,
            existential: true,
            costs: [.time, .energy, .both],
            salt: 5
        ),
    ]

    /// The number of seeds to check.
    ///
    /// Set `CTL_FUZZ_SEEDS` to check more.
    private static let seedCount = Int(ProcessInfo.processInfo.environment["CTL_FUZZ_SEEDS"] ?? "") ?? 200

    #if canImport(Metal)
    /// The number of seeds to check on the GPU, which has more overhead for each set it computes.
    private static let metalSeedCount =
        Int(ProcessInfo.processInfo.environment["CTL_METAL_SEEDS"] ?? "") ?? 50
    #endif

    /// The number of random structures checked per seed.
    private static let casesPerSeed = 10

    /// The properties of the nodes.
    private let names = ["x", "y"].map { VariableName(rawValue: $0)! }

    /// The engine agrees with an explicit-state evaluation of windows.
    @Test(arguments: WindowedEngineTests.configurations, 0..<WindowedEngineTests.seedCount)
    func engineMatchesExplicitStates(configuration: Configuration, seed: Int) async throws {
        var generator = WindowGenerator(state: UInt64(seed) &+ (configuration.salt << 40))
        for index in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let snapshot = try await ExplicitStructure(iterator: iterator)
            let requirement = makeRequirement(&generator, configuration: configuration)
            let expected = try oracle(requirement: requirement, on: snapshot)
            let actual = try await dataParallelOutcome(of: requirement, on: iterator)
            let description = try await describe(iterator, snapshot: snapshot)
            #expect(
                actual == expected,
                "\(configuration) seed \(seed) case \(index): \(requirement.rawValue)\n\(description)"
            )
            let jobs = await jobOutcome(of: requirement, on: iterator)
            if jobs != .other {
                #expect(
                    jobs == expected,
                    """
                    job checker, \(configuration) seed \(seed) case \(index): \(requirement.rawValue)
                    \(description)
                    """
                )
            }
        }
    }

    /// Verify a requirement using the job-based checker.
    private func jobOutcome(
        of requirement: TCTLParser.Expression,
        on iterator: KripkeStructureIterator<InMemoryStore>
    ) async -> Outcome {
        let configuration = Specification(rawValue: "// spec:language VHDL\n\nx = true")!.configuration
        let specification = Specification(configuration: configuration, requirements: [requirement])
        let checker = TCTLModelChecker(store: InMemoryDataStore(), maxConcurrency: 1)
        do {
            try await checker.check(structure: iterator, specification: specification)
            return .passed
        } catch ModelCheckerError.unsatisfied {
            return .failed
        } catch ModelCheckerError.mismatchedConstraints {
            return .failed
        } catch ModelCheckerError.constraintViolation {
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
        let engine = try await makeEngine(on: iterator, backend: CPUFixpointBackend())
        let granularities = await iterator.granularities
        let plan = try #require(
            FormulaPlan(expression: requirement.normalised, granularities: granularities)
        )
        return try await engine.failingInitialStates(plan).isEmpty ? .passed : .failed
    }

    /// Create an engine that evaluates requirements on a structure with a backend.
    private func makeEngine<Backend: FixpointBackend>(
        on iterator: KripkeStructureIterator<InMemoryStore>,
        backend: Backend
    ) async throws -> DataParallelEngine<Backend> {
        let table = try await LeafNodeTable(structure: iterator)
        var costs: [ConstraintSymbol: NodeCosts] = [:]
        for symbol in [ConstraintSymbol.timeSymbol, .energySymbol] {
            let nodeCosts = try await NodeCosts(
                structure: iterator,
                nodeIndexes: table.nodeIndexes,
                symbol: symbol
            )
            if let nodeCosts {
                costs[symbol] = nodeCosts
            }
        }
        return DataParallelEngine(
            structure: try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes),
            leaves: try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes),
            backend: backend,
            costs: costs
        )
    }

    /// Check that a backend finds exactly the same nodes as the CPU backend for random requirements.
    ///
    /// The sets of every node are compared, not only the outcome at the initial states, so that a
    /// difference cannot be hidden by nodes that are not reachable from them.
    private func expectBackendMatchesCPU<Backend: FixpointBackend>(
        _ backend: Backend,
        configuration: Configuration,
        seed: Int
    ) async throws {
        var generator = WindowGenerator(state: UInt64(seed) &+ (configuration.salt << 40) &+ 7_000_003)
        for index in 0..<Self.casesPerSeed {
            let iterator = try await makeStructure(&generator)
            let requirement = makeRequirement(&generator, configuration: configuration)
            let granularities = await iterator.granularities
            let plan = try #require(
                FormulaPlan(expression: requirement.normalised, granularities: granularities)
            )
            let (cpuEngine, testEngine) = try await makeEngines(on: iterator, backend: backend)
            let expected = try await cpuEngine.satisfiedNodes(plan)
            let actual = try await testEngine.satisfiedNodes(plan)
            let snapshot = try await ExplicitStructure(iterator: iterator)
            let description = try await describe(iterator, snapshot: snapshot)
            #expect(
                actual == expected,
                "\(configuration) seed \(seed) case \(index): \(requirement.rawValue)\n\(description)"
            )
        }
    }

    /// Create CPU and alternate engines over the same node index mapping.
    private func makeEngines<Backend: FixpointBackend>(
        on iterator: KripkeStructureIterator<InMemoryStore>,
        backend: Backend
    ) async throws -> (DataParallelEngine<CPUFixpointBackend>, DataParallelEngine<Backend>) {
        let table = try await LeafNodeTable(structure: iterator)
        let structure = try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let leaves = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
        var costs: [ConstraintSymbol: NodeCosts] = [:]
        for symbol in [ConstraintSymbol.timeSymbol, .energySymbol] {
            if let nodeCosts = try await NodeCosts(
                structure: iterator,
                nodeIndexes: table.nodeIndexes,
                symbol: symbol
            ) {
                costs[symbol] = nodeCosts
            }
        }
        return (
            DataParallelEngine(
                structure: structure,
                leaves: leaves,
                backend: CPUFixpointBackend(),
                costs: costs
            ),
            DataParallelEngine(structure: structure, leaves: leaves, backend: backend, costs: costs)
        )
    }

    #if canImport(Metal)
    /// The Metal backend computes the same nodes as the CPU backend for windows of time and energy.
    ///
    /// Set `CTL_METAL_SEEDS` to check more.
    @Test(arguments: WindowedEngineTests.configurations, 0..<WindowedEngineTests.metalSeedCount)
    func metalBackendMatchesCPUBackend(configuration: Configuration, seed: Int) async throws {
        guard let metal = MetalFixpointBackend() else {
            return
        }
        try await expectBackendMatchesCPU(metal, configuration: configuration, seed: seed)
    }
    #endif

    // MARK: Random structures and requirements

    /// Create a random structure where every node has at least one successor and costs the same time and
    /// energy to leave along each of its edges.
    private func makeStructure(_ generator: inout WindowGenerator) async throws -> KripkeStructureIterator<
        InMemoryStore
    > {
        let count = Int.random(in: 2...7, using: &generator)
        func randomCosts(_ generator: inout WindowGenerator) -> [Int] {
            var costs = (0..<count).map { _ in [0, 0, 1, 1, 2, 3].randomElement(using: &generator)! }
            if !costs.contains(where: { $0 > 0 }) {
                costs[0] = 1
            }
            return costs
        }
        let times = randomCosts(&generator)
        let energies = randomCosts(&generator)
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
        func quantity(_ amount: Int) -> ScientificQuantity {
            amount == 0 ? .zero : ScientificQuantity(coefficient: UInt(amount), exponent: -6)
        }
        var edges: [Node: [Edge]] = [:]
        for (index, node) in nodes.enumerated() {
            let cost = Cost(time: quantity(times[index]), energy: quantity(energies[index]))
            let degree = Int.random(in: 1...3, using: &generator)
            edges[node] = (0..<degree)
                .map { _ in
                    Edge(target: nodes[Int.random(in: 0..<count, using: &generator)], cost: cost)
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

    /// Create an operand that is not quantified.
    private func makeSimpleOperand(_ generator: inout WindowGenerator) -> TCTLParser.Expression {
        let name = names.randomElement(using: &generator)!.rawValue
        let leaf = TCTLParser.Expression.language(
            expression: LanguageExpression(rawValue: "\(name) = \(Bool.random(using: &generator))")!
        )
        switch Int.random(in: 0..<5, using: &generator) {
        case 0:
            return .not(expression: .precedence(expression: leaf))
        case 1:
            let other = names.randomElement(using: &generator)!.rawValue
            return .conjunction(
                lhs: leaf,
                rhs: .language(expression: LanguageExpression(rawValue: "\(other) = true")!)
            )
        default:
            return leaf
        }
    }

    /// Create a path expression from operands.
    private func makePath(
        _ generator: inout WindowGenerator,
        operand: (inout WindowGenerator) -> TCTLParser.Expression
    ) -> PathQuantifiedExpression {
        switch Int.random(in: 0..<5, using: &generator) {
        case 0:
            return .next(expression: operand(&generator))
        case 1:
            return .globally(expression: operand(&generator))
        case 2:
            return .finally(expression: operand(&generator))
        case 3:
            return .until(lhs: operand(&generator), rhs: operand(&generator))
        default:
            return .weak(lhs: operand(&generator), rhs: operand(&generator))
        }
    }

    /// Create an operand of a windowed expression, which is quantified when the configuration allows it.
    private func makeOperand(
        _ generator: inout WindowGenerator,
        configuration: Configuration
    ) -> TCTLParser.Expression {
        guard configuration.nested, Int.random(in: 0..<3, using: &generator) == 0 else {
            return makeSimpleOperand(&generator)
        }
        let path = makePath(&generator) { makeSimpleOperand(&$0) }
        let quantified: GloballyQuantifiedExpression =
            configuration.existential && Bool.random(using: &generator)
            ? .eventually(expression: path) : .always(expression: path)
        let expression = TCTLParser.Expression.quantified(expression: quantified)
        switch Int.random(in: 0..<3, using: &generator) {
        case 0:
            return .precedence(expression: expression)
        case 1:
            return .not(expression: .precedence(expression: expression))
        default:
            return expression
        }
    }

    /// Create a random constrained requirement, optionally negated.
    private func makeRequirement(
        _ generator: inout WindowGenerator,
        configuration: Configuration
    ) -> TCTLParser.Expression {
        let path = makePath(&generator) { makeOperand(&$0, configuration: configuration) }
        let quantified: GloballyQuantifiedExpression =
            configuration.existential && Bool.random(using: &generator)
            ? .eventually(expression: path) : .always(expression: path)
        let constrained = TCTLParser.Expression.constrained(
            expression: ConstrainedExpression(
                expression: quantified,
                constraints: makeConstraints(&generator, configuration: configuration)
            )
        )
        return Bool.random(using: &generator) ? .not(expression: constrained) : constrained
    }

    /// Create random constraints on one kind of cost.
    private func makeConstraints(
        _ generator: inout WindowGenerator,
        constraint: (Int) -> Constraint
    ) -> [ConstrainedStatement] {
        let low = Int.random(in: 1...4, using: &generator)
        let high = low + Int.random(in: 0...3, using: &generator)
        switch Int.random(in: 0..<8, using: &generator) {
        case 0:
            return [.lessThan(constraint: constraint(low))]
        case 1:
            return [.lessThanOrEqual(constraint: constraint(low))]
        case 2:
            return [.greaterThan(constraint: constraint(low))]
        case 3:
            return [.greaterThanOrEqual(constraint: constraint(low))]
        case 4:
            return [.equal(constraint: constraint(low))]
        case 5:
            return [
                .greaterThanOrEqual(constraint: constraint(low)),
                .lessThanOrEqual(constraint: constraint(high)),
            ]
        case 6:
            return [.greaterThan(constraint: constraint(low)), .lessThan(constraint: constraint(high + 1))]
        default:
            return [.lessThanOrEqual(constraint: constraint(high))]
        }
    }

    /// Create random constraints on the kinds of cost that a configuration constrains.
    private func makeConstraints(
        _ generator: inout WindowGenerator,
        configuration: Configuration
    ) -> [ConstrainedStatement] {
        let time = { (amount: Int) in Constraint.time(amount: UInt(amount), unit: .us) }
        let energy = { (amount: Int) in Constraint.energy(amount: UInt(amount), unit: .uJ) }
        switch configuration.costs.randomElement(using: &generator)! {
        case .time:
            return makeConstraints(&generator, constraint: time)
        case .energy:
            return makeConstraints(&generator, constraint: energy)
        case .both:
            let times = makeConstraints(&generator, constraint: time)
            return times + makeConstraints(&generator, constraint: energy)
        }
    }

    // MARK: Explicit-state oracle

    /// Evaluate a requirement at the initial states of a structure.
    ///
    /// Existential quantifiers are evaluated as the negations of universal ones, as the checker normalises
    /// them. Quantified expressions that are not constrained are evaluated as fixpoints over the nodes, and
    /// constrained expressions with the semantics of the windows written out over explicit states.
    private func oracle(
        requirement: TCTLParser.Expression,
        on iterator: ExplicitStructure
    ) throws -> Outcome {
        let normalised = requirement.normalised
        let states = ExplicitStates(iterator: iterator)
        let holds = try iterator.initialStates.allSatisfy {
            try evaluate(normalised, at: $0, states: states)
        }
        return holds ? .passed : .failed
    }

    /// Evaluate a normalised expression at a node.
    private func evaluate(
        _ expression: TCTLParser.Expression,
        at node: UUID,
        states: ExplicitStates
    ) throws -> Bool {
        switch expression {
        case .precedence(let inner):
            return try evaluate(inner, at: node, states: states)
        case .not(let inner):
            return try !evaluate(inner, at: node, states: states)
        case .conjunction(let lhs, let rhs):
            return try evaluate(lhs, at: node, states: states) && evaluate(rhs, at: node, states: states)
        case .disjunction(let lhs, let rhs):
            return try evaluate(lhs, at: node, states: states) || evaluate(rhs, at: node, states: states)
        case .constrained(let constrained):
            let minimums = try constrained.minimums(granularities: states.iterator.granularities)
            let maximums = try constrained.maximums(granularities: states.iterator.granularities)
            guard !minimums.contains(where: { $0.value > (maximums[$0.key] ?? .max) }) else {
                return false
            }
            let base = ConstrainedWindow(minimums: minimums, maximums: maximums)
            return try value(of: constrained, from: State(node: node, window: base), states: states)
        default:
            return try states.holds(expression, at: node)
        }
    }

    /// The value of a constrained expression at a state.
    private func value(
        of constrained: ConstrainedExpression,
        from start: State,
        states: ExplicitStates
    ) throws -> Bool {
        guard case .always(let path) = constrained.expression else {
            return false
        }
        let iterator = states.iterator
        // Without a maximum the cost no longer matters once the window is open, so those states are merged.
        func settled(_ window: ConstrainedWindow) -> ConstrainedWindow {
            var costs: [ConstraintSymbol: ScientificQuantity] = [:]
            var changed = false
            for symbol in [ConstraintSymbol.timeSymbol, .energySymbol] {
                let cost = window.currentCost(constraint: symbol)
                let minimum = window.minimum(constraint: symbol)
                if window.maximum(constraint: symbol) == .max && cost >= minimum {
                    costs[symbol] = minimum
                    changed = changed || cost != minimum
                } else {
                    costs[symbol] = cost
                }
            }
            guard changed else {
                return window
            }
            return ConstrainedWindow(
                costs: costs,
                minimums: [
                    .timeSymbol: window.minimum(constraint: .timeSymbol),
                    .energySymbol: window.minimum(constraint: .energySymbol),
                ],
                maximums: [
                    .timeSymbol: window.maximum(constraint: .timeSymbol),
                    .energySymbol: window.maximum(constraint: .energySymbol),
                ]
            )
        }
        // Explore every state that can be reached before the window closes.
        var successors: [State: [State]] = [:]
        var pending = [start]
        while let state = pending.popLast() {
            guard successors[state] == nil, !state.window.isAboveWindow else {
                continue
            }
            let next = (iterator.edges[state.node] ?? [])
                .map {
                    State(node: $0.destination, window: settled(state.window.addCost(cost: $0.cost)))
                }
            successors[state] = next
            pending.append(contentsOf: next)
        }
        func holdsAt(_ expression: TCTLParser.Expression, _ state: State) throws -> Bool {
            try states.holds(expression, at: state.node)
        }
        func inside(_ state: State) -> Bool {
            !state.window.isAboveWindow && !state.window.isBelowWindow
        }
        var values: [State: Bool] = [:]
        let insideStates = successors.keys.filter(inside)
        let greatest: Bool
        switch path {
        case .globally, .weak:
            greatest = true
        default:
            greatest = false
        }
        for state in insideStates {
            values[state] = greatest
        }
        func current(_ state: State) -> Bool {
            state.window.isAboveWindow ? false : (values[state] ?? false)
        }
        // The expression at the states inside the window, as a fixpoint.
        var changed = true
        while changed {
            changed = false
            for state in insideStates {
                let next = successors[state] ?? []
                let inWindow = next.filter(inside)
                let leaving = next.filter { $0.window.isAboveWindow }
                let all = inWindow.allSatisfy(current)
                let result: Bool
                switch path {
                case .next(let operand):
                    result = try !inWindow.isEmpty && inWindow.allSatisfy { try holdsAt(operand, $0) }
                case .globally(let operand):
                    result = try holdsAt(operand, state) && all
                case .finally(let operand):
                    result = try holdsAt(operand, state) || (!inWindow.isEmpty && leaving.isEmpty && all)
                case .until(let lhs, let rhs):
                    result =
                        try holdsAt(rhs, state)
                        || (!inWindow.isEmpty && holdsAt(lhs, state) && leaving.isEmpty && all)
                case .weak(let lhs, let rhs):
                    result = try holdsAt(rhs, state) || (holdsAt(lhs, state) && all)
                }
                if values[state] != result {
                    values[state] = result
                    changed = true
                }
            }
        }
        // The states before the window opens only pass through, and a path that jumps over the window fails.
        let belowStates = successors.keys.filter { $0.window.isBelowWindow }
        var below: [State: Bool] = [:]
        for state in belowStates {
            below[state] = true
        }
        changed = true
        while changed {
            changed = false
            for state in belowStates {
                let result = (successors[state] ?? [])
                    .allSatisfy { next in
                        if next.window.isAboveWindow {
                            return false
                        }
                        return next.window.isBelowWindow ? (below[next] ?? true) : (values[next] ?? false)
                    }
                if below[state] != result {
                    below[state] = result
                    changed = true
                }
            }
        }
        if start.window.isAboveWindow {
            return false
        }
        return start.window.isBelowWindow ? (below[start] ?? false) : (values[start] ?? false)
    }

    /// Describe a structure so that a failing case can be reproduced.
    private func describe(_ iterator: KripkeStructureIterator<InMemoryStore>, snapshot: ExplicitStructure)
        async throws -> String
    {
        let table = try await LeafNodeTable(structure: iterator)
        let structure = try await CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let times = try await NodeCosts(
            structure: iterator,
            nodeIndexes: table.nodeIndexes,
            symbol: .timeSymbol
        )
        let energies = try await NodeCosts(
            structure: iterator,
            nodeIndexes: table.nodeIndexes,
            symbol: .energySymbol
        )
        let values = table.nodeIndexes.sorted { $0.value < $1.value }
            .map { id, index -> String in
                let node = snapshot.nodes[id]!
                let properties = names.map { "\($0.rawValue)=\(node.properties[$0]?.rawValue ?? "?")" }
                    .joined(separator: ",")
                let successors = Array(structure.successors(of: index))
                let time = times?.costs[index] ?? 0
                let energy = energies?.costs[index] ?? 0
                return "\(index)[\(properties)]time \(time) energy \(energy)->\(successors)"
            }
        return "initial \(structure.initialStates) granularities \(snapshot.granularities) "
            + values.joined(separator: " ")
    }

}

// swiftlint:enable cyclomatic_complexity
// swiftlint:enable function_body_length
// swiftlint:enable type_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
// swiftlint:enable file_length
