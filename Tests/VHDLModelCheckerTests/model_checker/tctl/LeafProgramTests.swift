import Foundation
import TCTLParser
import Testing
import VHDLKripkeStructures
import VHDLKripkeStructureStorage
@testable import VHDLModelChecker
import VHDLParsing

// swiftlint:disable missing_docs
// swiftlint:disable force_unwrapping

/// Tests that the GPU programs and batch evaluator behave exactly like the CPU evaluation of leaves.
@Suite
struct LeafProgramTests {

    /// The expressions to compare.
    static let expressions: [String] = [
        "true", "false", "b1 and b2", "b1 or b2", "not b1", "b1 and missing", "b1 or missing",
        "b2 and missing",
        "b2 or missing", "not missing", "executeOnEntry and b1", "not executeOnEntry", "(b1) and (b1)",
        "b1 = true", "b1 = false", "b2 = true", "b1 /= true",
        "n = 5", "n /= 5", "n > 4", "n > 5", "n >= 5", "n < 5", "n <= 5", "n > 100", "n < 100",
        "n = true", "b1 = 5", "bt = '1'", "bt = '0'", "lg = '1'", "lg = 'U'", "lg = 'Z'", "bt /= '1'",
        "d = 2.5", "d > 1", "d = 2", "v = \"0101\"",
        "missing = true", "missing > 1", "missing /= true", "missing < 1",
        "currentState = A", "currentState = B", "currentState = Z", "nextState = B", "nextState /= B",
        "currentState = true", "executeOnEntry = true", "executeOnEntry = false",
        "executeOnEntry = 1", "b1 = true and b2 = true", "b1 = true and n > 3", "b1 = true or b2 = true",
        "b1 = true or missing = true", "b2 = true and missing = true", "b2 = true or missing = true",
        "missing = true and b2 = true", "b1 = true xor b2 = true", "b1 = true xor b1 = true",
        "b1 = true nand b2 = true", "b1 = true nor b2 = true", "b1 = true xnor b1 = true",
        "b1 = true xnor b2 = true", "not (b1 = true)", "not (missing = true)",
        "(b1 = true and (n > 3 or b2 = true)) and not (bt = '0')", "bt = lg", "n = b1", "n > b1",
    ]

    /// The expressions that use literals the GPU does not support.
    static let unsupported: Set<String> = ["d = 2.5", "v = \"0101\""]

    /// The properties of the nodes.
    private let names = ["b1", "b2", "n", "bt", "lg", "d", "v"].map { VariableName(rawValue: $0)! }

    /// The structure that is verified.
    private var iterator: KripkeStructureIterator<InMemoryStore> {
        get async throws {
            let states = ["A", "B", "C"].map { VariableName(rawValue: $0)! }
            let logics: [LogicLiteral] = [.high, .low, .uninitialized, .highImpedance]
            var nodes: [Node] = []
            for index in 0..<12 {
                var properties: [VariableName: SignalLiteral] = [:]
                properties[names[0]] = .boolean(value: index.isMultiple(of: 2))
                properties[names[1]] = .boolean(value: false)
                properties[names[2]] = .integer(value: index)
                properties[names[3]] = .bit(value: index.isMultiple(of: 3) ? .high : .low)
                properties[names[4]] = .logic(value: logics[index % 4])
                properties[names[5]] = .decimal(value: Double(index) / 2)
                properties[names[6]] = .vector(
                    value: .bits(value: BitVector(values: [.high, .low, .high, .low]))
                )
                nodes.append(
                    Node(
                        type: .read,
                        currentState: states[index % 3],
                        executeOnEntry: index.isMultiple(of: 2),
                        nextState: states[(index + 1) % 3],
                        properties: properties
                    )
                )
            }
            var edges: [Node: [Edge]] = [:]
            for (index, node) in nodes.enumerated() {
                edges[node] = [Edge(target: nodes[(index + 1) % nodes.count], cost: .zero)]
            }
            return try await KripkeStructureIterator(
                structure: KripkeStructure(nodes: nodes, edges: edges, initialStates: [nodes[0]])
            )
        }
    }

    private func nodes(in iterator: KripkeStructureIterator<InMemoryStore>) async throws -> [UUID: Node] {
        var result: [UUID: Node] = [:]
        var cursor: StoreCursor?
        repeat {
            let page = try await iterator.store.nodes(after: cursor, limit: 1024)
            for view in page.items {
                result[view.id] = view.node
            }
            cursor = page.nextCursor
        } while cursor != nil
        return result
    }

    /// The program of an expression gives the same result as the CPU, or defers to the CPU.
    @Test(arguments: expressions)
    func programsMatchCPU(raw: String) async throws {
        let expression = try #require(LanguageExpression(rawValue: raw))
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        guard let program = LeafProgramCompiler(table: table).compile(expression) else {
            #expect(Self.unsupported.contains(raw), "\(raw) should compile")
            return
        }
        for (id, node) in try await nodes(in: iterator) {
            let value = program.evaluate(node: try #require(table.nodeIndexes[id]), table: table)
            var thrown: (any Error)?
            do {
                try expression.verify(node: node)
            } catch {
                thrown = error
            }
            switch thrown {
            case nil:
                #expect(value == LeafValue.satisfied || value == LeafValue.unsupported, "\(raw)")
            case is VerificationError:
                #expect(value == LeafValue.unsatisfied || value == LeafValue.unsupported, "\(raw)")
            default:
                #expect(value == LeafValue.error || value == LeafValue.unsupported, "\(raw)")
            }
        }
    }

    /// Expressions that use unsupported literals are not compiled.
    @Test
    func unsupportedLiteralsAreNotCompiled() async throws {
        let table = try await LeafNodeTable(structure: iterator)
        let compiler = LeafProgramCompiler(table: table)
        for raw in ["d = 2.5", "v = \"0101\"", "n = 5000000000"] {
            let expression = try #require(LanguageExpression(rawValue: raw))
            #expect(compiler.compile(expression) == nil, "\(raw)")
        }
        let supported = try #require(LanguageExpression(rawValue: "n = 5"))
        #expect(compiler.compile(supported) != nil)
    }

    /// Cells that the GPU cannot represent are deferred to the CPU.
    @Test
    func unsupportedCellsDefer() async throws {
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        let expression = try #require(LanguageExpression(rawValue: "d > 1"))
        let program = try #require(LeafProgramCompiler(table: table).compile(expression))
        let key = try #require(table.nodeIndexes.keys.first)
        let index = try #require(table.nodeIndexes[key])
        #expect(program.evaluate(node: index, table: table) == LeafValue.unsupported)
    }

    /// Running a program on every node agrees with evaluating the expression on the CPU.
    @Test(arguments: expressions)
    func runningOnEveryNodeMatchesCPU(raw: String) async throws {
        let expression = try #require(LanguageExpression(rawValue: raw))
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        guard let program = LeafProgramCompiler(table: table).compile(expression) else {
            return
        }
        let kernel = ReferenceLeafKernel()
        try await kernel.load(table: table)
        let count = table.nodeIndexes.count
        let bits = try await kernel.runAll(program: program, nodeCount: count)
        let requested = try await kernel.runAllByRequests(program: program, nodeCount: count)
        #expect(bits.deferred == requested.deferred, "\(raw)")
        guard !bits.deferred else {
            return
        }
        #expect(bits.satisfied == requested.satisfied, "\(raw)")
        let expected = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
            .evaluate(expression)
        #expect(BitSet(count: count, words: bits.satisfied) == expected.satisfied, "\(raw)")
        #expect(expected.failed.isEmpty, "\(raw)")
    }

    /// Splitting many nodes between tasks does not change which of them satisfy an expression.
    @Test
    func manyNodesMatchCPU() async throws {
        let count = 150_013
        let state = VariableName(rawValue: "A")!
        let nodes = (0..<count)
            .map { index in
                Node(
                    type: .read,
                    currentState: state,
                    executeOnEntry: false,
                    nextState: state,
                    properties: [
                        names[0]: .boolean(value: index.isMultiple(of: 3)),
                        names[2]: .integer(value: index),
                    ]
                )
            }
        var edges: [Node: [Edge]] = [:]
        for (index, node) in nodes.enumerated() {
            edges[node] = [Edge(target: nodes[(index + 1) % count], cost: .zero)]
        }
        let iterator = try await KripkeStructureIterator(
            structure: KripkeStructure(nodes: nodes, edges: edges, initialStates: [nodes[0]])
        )
        let table = try await LeafNodeTable(structure: iterator)
        let kernel = ReferenceLeafKernel()
        try await kernel.load(table: table)
        let nodeLeaves = try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
        for raw in ["b1 = true and n > 1000", "n = 149999", "not (b1 = true)"] {
            let expression = try #require(LanguageExpression(rawValue: raw))
            let expected = nodeLeaves.evaluate(expression)
            let parallel = try await nodeLeaves.truth(of: expression)
            #expect(parallel.satisfied == expected.satisfied, "\(raw)")
            #expect(parallel.failed == expected.failed, "\(raw)")
            let program = try #require(LeafProgramCompiler(table: table).compile(expression))
            let bits = try await kernel.runAll(program: program, nodeCount: count)
            #expect(!bits.deferred, "\(raw)")
            #expect(BitSet(count: count, words: bits.satisfied) == expected.satisfied, "\(raw)")
            #expect(expected.satisfied.population > 0, "\(raw)")
        }
    }

    /// Each expression is only evaluated once.
    @Test
    func cachingEvaluatesEachExpressionOnce() async throws {
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        let cache = CachingLeafTruth(
            base: try await NodeLeafTruth(structure: iterator, nodeIndexes: table.nodeIndexes)
        )
        let first = try #require(LanguageExpression(rawValue: "b1 = true"))
        let second = try #require(LanguageExpression(rawValue: "n > 4"))
        let initial = try await cache.truth(of: first)
        let repeated = try await cache.truth(of: first)
        #expect(initial.satisfied == repeated.satisfied)
        #expect(await cache.evaluations == 1)
        _ = try await cache.truth(of: second)
        #expect(await cache.evaluations == 2)
    }

    /// The batch evaluator returns the same outcomes as the CPU evaluator.
    @Test(arguments: [1, 1000])
    func batchEvaluatorMatchesCPU(minimumBatchSize: Int) async throws {
        let iterator = try await iterator
        let nodes = try await nodes(in: iterator)
        var requests: [JobEvaluationRequest] = []
        for raw in Self.expressions {
            let expression = try #require(LanguageExpression(rawValue: raw))
            for (id, node) in nodes {
                requests.append(request(id: id, node: node, expression: .language(expression: expression)))
            }
        }
        let negated = try #require(LanguageExpression(rawValue: "b1 = true"))
        let nonLeaf = TCTLParser.Expression.not(expression: .language(expression: negated))
        for (id, node) in nodes {
            requests.append(request(id: id, node: node, expression: nonLeaf))
        }
        let anyNode = try #require(nodes.values.first)
        requests.append(request(id: UUID(), node: anyNode, expression: requests[0].expression))
        let evaluator = LeafJobBatchEvaluator(
            kernel: ReferenceLeafKernel(),
            minimumBatchSize: minimumBatchSize
        )
        try await evaluator.prepare(structure: iterator)
        let results = await evaluator.evaluate(requests)
        let expected = await CPUJobBatchEvaluator(maxConcurrency: 1).evaluate(requests)
        #expect(results.count == requests.count)
        for (index, pair) in zip(results, expected).enumerated() {
            #expect(describe(pair.0) == describe(pair.1), "request \(index)")
        }
    }

    /// A kernel that fails causes the CPU to evaluate the batch.
    @Test
    func failingKernelFallsBack() async throws {
        let iterator = try await iterator
        let leaf = try #require(LanguageExpression(rawValue: "b1 = true"))
        let expression = TCTLParser.Expression.language(expression: leaf)
        let requests = try await nodes(in: iterator)
            .map { request(id: $0.key, node: $0.value, expression: expression) }
        let evaluator = LeafJobBatchEvaluator(kernel: FailingKernel(), minimumBatchSize: 1)
        try await evaluator.prepare(structure: iterator)
        let results = await evaluator.evaluate(requests)
        let expected = await CPUJobBatchEvaluator(maxConcurrency: 1).evaluate(requests)
        #expect(results.map(describe) == expected.map(describe))
    }

    #if canImport(Metal)
    /// The Metal kernel returns the same value as the reference kernel for every program and node.
    @Test
    func metalKernelMatchesReference() async throws {
        guard let metal = MetalLeafKernel() else {
            return
        }
        let reference = ReferenceLeafKernel()
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        try await metal.load(table: table)
        try await reference.load(table: table)
        let compiler = LeafProgramCompiler(table: table)
        var code: [Int32] = []
        var requests: [Int32] = []
        for raw in Self.expressions {
            let expression = try #require(LanguageExpression(rawValue: raw))
            guard let program = compiler.compile(expression) else {
                continue
            }
            let start = code.count / 4
            code.append(contentsOf: program.code)
            for index in table.nodeIndexes.values {
                requests.append(contentsOf: [Int32(start), Int32(program.instructionCount), Int32(index)])
            }
        }
        let expected = try await reference.run(code: code, requests: requests)
        let actual = try await metal.run(code: code, requests: requests)
        #expect(!expected.isEmpty)
        #expect(actual == expected)
    }

    /// The Metal kernel finds the same nodes as the reference kernel when it runs a program on every node.
    @Test
    func metalKernelRunsEveryNodeLikeReference() async throws {
        guard let metal = MetalLeafKernel() else {
            return
        }
        let reference = ReferenceLeafKernel()
        let iterator = try await iterator
        let table = try await LeafNodeTable(structure: iterator)
        try await metal.load(table: table)
        try await reference.load(table: table)
        let compiler = LeafProgramCompiler(table: table)
        var compared = 0
        for raw in Self.expressions {
            let expression = try #require(LanguageExpression(rawValue: raw))
            guard let program = compiler.compile(expression) else {
                continue
            }
            let count = table.nodeIndexes.count
            let expected = try await reference.runAll(program: program, nodeCount: count)
            let actual = try await metal.runAll(program: program, nodeCount: count)
            #expect(actual.satisfied == expected.satisfied, "\(raw)")
            #expect(actual.deferred == expected.deferred, "\(raw)")
            compared += 1
        }
        #expect(compared > 0)
    }
    #endif

    /// Create a request.
    private func request(id: UUID, node: Node, expression: TCTLParser.Expression) -> JobEvaluationRequest {
        JobEvaluationRequest(
            nodeId: id,
            expression: expression,
            node: node,
            inCycle: false,
            hasInvalidSuccessors: false
        )
    }

    /// Describe the outcome of an evaluation.
    private func describe(_ result: Result<JobEvaluation, any Error>) -> String {
        switch result {
        case .success(let evaluation):
            return "success \(evaluation.results.count) \(evaluation.invalidResults.count)"
        case .failure(let error as VerificationError):
            return "verification \(error)"
        case .failure(let error):
            return "error \(error)"
        }
    }

}

/// A kernel that always fails.
private struct FailingKernel: LeafKernel {

    /// Fail.
    func load(table: LeafNodeTable) async throws {
        throw ModelCheckerError.internalError
    }

    /// Fail.
    func run(code: [Int32], requests: [Int32]) async throws -> [Int32] {
        throw ModelCheckerError.internalError
    }

}

// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
