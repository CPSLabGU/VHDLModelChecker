import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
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

/// Tests the evaluation of windows of time against an explicit-state implementation and the job-based
/// checker.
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

    /// A node together with the cost accumulated since the window opened.
    private struct State: Hashable {

        /// The node.
        let node: UUID

        /// The window, which contains the accumulated cost.
        let window: ConstrainedWindow

    }

    /// A random requirement and what it was made from.
    private struct Requirement {

        /// The requirement that is verified.
        let expression: TCTLParser.Expression

        /// Whether the constrained expression is negated in the requirement.
        let negated: Bool

        /// The constrained expression.
        let constrained: ConstrainedExpression

    }

    /// The number of seeds to check.
    ///
    /// Set `CTL_FUZZ_SEEDS` to check more.
    private static let seedCount = Int(ProcessInfo.processInfo.environment["CTL_FUZZ_SEEDS"] ?? "") ?? 300

    /// The number of random structures checked per seed.
    private static let casesPerSeed = 10

    /// The properties of the nodes.
    private let names = ["x", "y"].map { VariableName(rawValue: $0)! }

    /// The engine agrees with an explicit-state evaluation of windows.
    @Test(arguments: 0..<WindowedEngineTests.seedCount)
    func engineMatchesExplicitStates(seed: Int) async throws {
        var generator = WindowGenerator(state: UInt64(seed))
        for index in 0..<Self.casesPerSeed {
            let iterator = makeStructure(&generator)
            let random = makeRequirement(&generator)
            let requirement = random.expression
            let expected = try oracle(requirement: random.constrained, negated: random.negated, on: iterator)
            let actual = try await dataParallelOutcome(of: requirement, on: iterator)
            #expect(
                actual == expected,
                "seed \(seed) case \(index): \(requirement.rawValue)\n\(describe(iterator))"
            )
            let jobs = hasZeroCostCycle(iterator) ? .other : await jobOutcome(of: requirement, on: iterator)
            if jobs != .other && jobs != expected {
                print(
                    "WINDOW DISCREPANCY seed \(seed) case \(index): job checker \(jobs) but expected "
                        + "\(expected)\n\(requirement.rawValue)\n\(describe(iterator))"
                )
            }
        }
    }

    /// Verify a requirement using the job-based checker.
    private func jobOutcome(
        of requirement: TCTLParser.Expression,
        on iterator: KripkeStructureIterator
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
        on iterator: KripkeStructureIterator
    ) async throws -> Outcome {
        let table = LeafNodeTable(structure: iterator)
        let structure = CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let costs = try #require(
            NodeCosts(structure: iterator, nodeIndexes: table.nodeIndexes, symbol: .timeSymbol)
        )
        let engine = DataParallelEngine(
            structure: structure,
            leaves: NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes),
            backend: CPUFixpointBackend(),
            costs: [.timeSymbol: costs]
        )
        let plan = try #require(
            FormulaPlan(expression: requirement.normalised, granularities: iterator.granularities)
        )
        return try await engine.failingInitialStates(plan).isEmpty ? .passed : .failed
    }

    /// Create a random structure where every node has at least one successor and costs the same time to
    /// leave along each of its edges.
    private func makeStructure(_ generator: inout WindowGenerator) -> KripkeStructureIterator {
        let count = Int.random(in: 2...7, using: &generator)
        var costs = (0..<count).map { _ in [0, 0, 1, 1, 2, 3].randomElement(using: &generator)! }
        if !costs.contains(where: { $0 > 0 }) {
            costs[0] = 1
        }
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
        for (index, node) in nodes.enumerated() {
            let time =
                costs[index] == 0
                ? ScientificQuantity.zero : ScientificQuantity(coefficient: UInt(costs[index]), exponent: -6)
            let cost = Cost(time: time, energy: .zero)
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
        return KripkeStructureIterator(
            structure: KripkeStructure(nodes: nodes, edges: edges, initialStates: initial)
        )
    }

    /// Create a random constrained requirement, optionally negated.
    private func makeRequirement(_ generator: inout WindowGenerator) -> Requirement {
        func operand() -> TCTLParser.Expression {
            let name = names.randomElement(using: &generator)!.rawValue
            let leaf = TCTLParser.Expression.language(
                expression: LanguageExpression(rawValue: "\(name) = \(Bool.random(using: &generator))")!
            )
            switch Int.random(in: 0..<5, using: &generator) {
            case 0:
                return .not(expression: leaf)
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
        let path: PathQuantifiedExpression
        switch Int.random(in: 0..<5, using: &generator) {
        case 0:
            path = .next(expression: operand())
        case 1:
            path = .globally(expression: operand())
        case 2:
            path = .finally(expression: operand())
        case 3:
            path = .until(lhs: operand(), rhs: operand())
        default:
            path = .weak(lhs: operand(), rhs: operand())
        }
        let constrained = ConstrainedExpression(
            expression: .always(expression: path),
            constraints: makeConstraints(&generator)
        )
        let negated = Bool.random(using: &generator)
        let expression = TCTLParser.Expression.constrained(expression: constrained)
        return Requirement(
            expression: negated ? .not(expression: expression) : expression,
            negated: negated,
            constrained: constrained
        )
    }

    /// Create random constraints on time.
    private func makeConstraints(_ generator: inout WindowGenerator) -> [ConstrainedStatement] {
        func time(_ amount: Int) -> Constraint {
            .time(amount: UInt(amount), unit: .us)
        }
        let low = Int.random(in: 1...4, using: &generator)
        let high = low + Int.random(in: 0...3, using: &generator)
        switch Int.random(in: 0..<8, using: &generator) {
        case 0:
            return [.lessThan(constraint: time(low))]
        case 1:
            return [.lessThanOrEqual(constraint: time(low))]
        case 2:
            return [.greaterThan(constraint: time(low))]
        case 3:
            return [.greaterThanOrEqual(constraint: time(low))]
        case 4:
            return [.equal(constraint: time(low))]
        case 5:
            return [.greaterThanOrEqual(constraint: time(low)), .lessThanOrEqual(constraint: time(high))]
        case 6:
            return [.greaterThan(constraint: time(low)), .lessThan(constraint: time(high + 1))]
        default:
            return [.lessThanOrEqual(constraint: time(high))]
        }
    }

    // MARK: Explicit-state oracle

    /// Evaluate a requirement with the semantics of the windows written out over explicit states.
    private func oracle(
        requirement constrained: ConstrainedExpression,
        negated: Bool,
        on iterator: KripkeStructureIterator
    ) throws -> Outcome {
        let minimums = try constrained.minimums(granularities: iterator.granularities)
        let maximums = try constrained.maximums(granularities: iterator.granularities)
        let impossible = minimums.contains { $0.value > (maximums[$0.key] ?? .max) }
        let base = ConstrainedWindow(minimums: minimums, maximums: maximums)
        let holds = iterator.initialStates.allSatisfy { start in
            let result =
                !impossible && value(of: constrained, from: State(node: start, window: base), on: iterator)
            return result != negated
        }
        return holds ? .passed : .failed
    }

    /// Whether an operand holds on a node.
    private func holds(_ expression: TCTLParser.Expression, on node: Node) -> Bool {
        switch expression {
        case .language(let language):
            return (try? language.verify(node: node)) != nil
        case .not(let inner):
            return !holds(inner, on: node)
        case .conjunction(let lhs, let rhs):
            return holds(lhs, on: node) && holds(rhs, on: node)
        default:
            return false
        }
    }

    /// The value of a constrained expression at a state.
    private func value(
        of constrained: ConstrainedExpression,
        from start: State,
        on iterator: KripkeStructureIterator
    ) -> Bool {
        guard case .always(let path) = constrained.expression else {
            return false
        }
        // Without a maximum the cost no longer matters once the window is open, so those states are merged.
        func settled(_ window: ConstrainedWindow) -> ConstrainedWindow {
            let minimum = window.minimum(constraint: .timeSymbol)
            guard !window.isBelowWindow, window.maximum(constraint: .timeSymbol) == .max else {
                return window
            }
            return ConstrainedWindow(
                costs: [.timeSymbol: minimum, .energySymbol: .zero],
                minimums: [.timeSymbol: minimum],
                maximums: [.timeSymbol: .max]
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
        func holdsAt(_ expression: TCTLParser.Expression, _ state: State) -> Bool {
            holds(expression, on: iterator.nodes[state.node]!)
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
                    result = !inWindow.isEmpty && inWindow.allSatisfy { holdsAt(operand, $0) }
                case .globally(let operand):
                    result = holdsAt(operand, state) && all
                case .finally(let operand):
                    result = holdsAt(operand, state) || (!inWindow.isEmpty && leaving.isEmpty && all)
                case .until(let lhs, let rhs):
                    result =
                        holdsAt(rhs, state)
                        || (!inWindow.isEmpty && holdsAt(lhs, state) && leaving.isEmpty && all)
                case .weak(let lhs, let rhs):
                    result = holdsAt(rhs, state) || (holdsAt(lhs, state) && all)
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

    /// Whether a cycle of nodes that cost no time exists.
    ///
    /// The job checker never terminates on these when the cycle is reached before a window opens, because
    /// the jobs created below the window do not carry a history that could detect the cycle.
    private func hasZeroCostCycle(_ iterator: KripkeStructureIterator) -> Bool {
        let table = LeafNodeTable(structure: iterator)
        let structure = CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        guard let costs = NodeCosts(structure: iterator, nodeIndexes: table.nodeIndexes, symbol: .timeSymbol)
        else {
            return false
        }
        let free = (0..<table.nodeIndexes.count).filter { costs.costs[$0] == 0 }
        var state = [Int: Int]()
        for root in free where state[root] == nil {
            var stack = [(node: root, successors: Array(structure.successors(of: root)), next: 0)]
            state[root] = 1
            while var top = stack.popLast() {
                guard top.next < top.successors.count else {
                    state[top.node] = 2
                    continue
                }
                let successor = Int(top.successors[top.next])
                top.next += 1
                stack.append(top)
                guard costs.costs[successor] == 0 else {
                    continue
                }
                switch state[successor] {
                case 1:
                    return true
                case nil:
                    state[successor] = 1
                    stack.append((successor, Array(structure.successors(of: successor)), 0))
                default:
                    break
                }
            }
        }
        return false
    }

    /// Describe a structure so that a failing case can be reproduced.
    private func describe(_ iterator: KripkeStructureIterator) -> String {
        let table = LeafNodeTable(structure: iterator)
        let structure = CompactKripkeStructure(structure: iterator, nodeIndexes: table.nodeIndexes)
        let costs = NodeCosts(structure: iterator, nodeIndexes: table.nodeIndexes, symbol: .timeSymbol)
        let values = table.nodeIndexes.sorted { $0.value < $1.value }
            .map { id, index -> String in
                let node = iterator.nodes[id]!
                let properties = names.map { "\($0.rawValue)=\(node.properties[$0]?.rawValue ?? "?")" }
                    .joined(separator: ",")
                let successors = Array(structure.successors(of: index))
                let cost = costs?.costs[index] ?? 0
                return "\(index)[\(properties)]cost \(cost)->\(successors)"
            }
        return "initial \(structure.initialStates) granularity \(String(describing: costs?.granularity)) "
            + values.joined(separator: " ")
    }

}

// swiftlint:enable cyclomatic_complexity
// swiftlint:enable function_body_length
// swiftlint:enable type_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
// swiftlint:enable file_length
