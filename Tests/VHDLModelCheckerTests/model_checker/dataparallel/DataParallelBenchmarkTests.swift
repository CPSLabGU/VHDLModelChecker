import Foundation
import TCTLParser
import Testing
@testable import VHDLModelChecker

// swiftlint:disable missing_docs
// swiftlint:disable force_unwrapping
// swiftlint:disable function_body_length

/// A source of pseudo-random sets of nodes, standing in for language expressions on a huge structure.
private struct SyntheticLeafTruth: LeafTruthProvider {

    /// The number of nodes.
    let nodeCount: Int

    /// The chance, in parts per thousand, that a node satisfies an expression.
    let density: UInt64

    /// Create a pseudo-random set for an expression.
    func truth(of expression: LanguageExpression) async throws -> LeafTruth {
        var seed: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in expression.rawValue.utf8 {
            seed = (seed ^ UInt64(byte)) &* 0x100_0000_01B3
        }
        var satisfied = BitSet(count: nodeCount)
        for node in 0..<nodeCount where mix(seed ^ UInt64(node)) % 1000 < density {
            satisfied[node] = true
        }
        return LeafTruth(satisfied: satisfied, failed: BitSet(count: nodeCount), error: nil)
    }

}

/// A 64-bit hash.
private func mix(_ value: UInt64) -> UInt64 {
    var value = value &+ 0x9E37_79B9_7F4A_7C15
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    return value ^ (value >> 31)
}

/// Benchmarks the data-parallel engine on large synthetic structures.
///
/// The benchmark is skipped unless `CTL_BENCH_NODES` is set. Run it in release mode, for example:
///
///     CTL_BENCH_NODES=10000000 swift test -c release --filter DataParallelBenchmarkTests
///
/// - `CTL_BENCH_NODES`: the number of nodes in the structure.
/// - `CTL_BENCH_WINDOW`: how far an edge usually reaches forward, which controls how deep the graph is.
///   The default is one thousandth of the nodes.
/// - `CTL_BENCH_CPU_LIMIT`: the largest structure that is also run on the CPU backend (default 2,000,000).
@Suite
struct DataParallelBenchmarkTests {

    /// The requirements to time.
    private static let requirements = [
        "A G x = true",
        "A F y = true",
        "A x = true U y = true",
        "A G (x = true -> A F y = true)",
        "E G x = true",
        "A X A X x = true",
    ]

    /// Read an integer from the environment.
    private static func environment(_ name: String) -> Int? {
        ProcessInfo.processInfo.environment[name].flatMap { Int($0.replacingOccurrences(of: "_", with: "")) }
    }

    /// Create a random structure that is mostly local, so that it has long paths.
    private func makeStructure(nodes: Int, window: Int) -> CompactKripkeStructure {
        var offsets = [UInt64](repeating: 0, count: nodes + 1)
        var targets: [UInt32] = []
        targets.reserveCapacity(nodes * 2)
        for node in 0..<nodes {
            let degree = 1 + Int(mix(UInt64(node)) % 3)
            for edge in 0..<degree {
                let hash = mix(UInt64(node) &* 31 &+ UInt64(edge) &+ 7)
                let target =
                    hash.isMultiple(of: 10)
                    ? Int(hash >> 8) % nodes
                    : (node + 1 + Int(hash >> 8) % window) % nodes
                targets.append(UInt32(target))
            }
            offsets[node + 1] = UInt64(targets.count)
        }
        return CompactKripkeStructure(offsets: offsets, targets: targets, initialStates: [0])
    }

    /// Time every requirement on each backend and check that the backends agree.
    @Test
    func benchmark() async throws {
        guard let nodes = Self.environment("CTL_BENCH_NODES") else {
            return
        }
        let window = Self.environment("CTL_BENCH_WINDOW") ?? max(2, nodes / 1000)
        let cpuLimit = Self.environment("CTL_BENCH_CPU_LIMIT") ?? 2_000_000
        let clock = ContinuousClock()
        var structure: CompactKripkeStructure?
        let buildTime = clock.measure { structure = makeStructure(nodes: nodes, window: window) }
        let graph = try #require(structure)
        print(
            "BENCH structure: \(nodes) nodes, \(graph.edgeCount) edges, window \(window), "
                + "built in \(buildTime)"
        )
        let leaves = CachedLeafTruth(base: SyntheticLeafTruth(nodeCount: nodes, density: 900))
        var plans: [(String, FormulaPlan)] = []
        for requirement in Self.requirements {
            let specification = try #require(
                Specification(rawValue: "// spec:language VHDL\n\n\(requirement)")
            )
            let plan = try #require(FormulaPlan(expression: specification.requirements[0].normalised))
            plans.append((requirement, plan))
            for expression in plan.leaves {
                _ = try await leaves.truth(of: expression)
            }
        }
        print("BENCH leaf sets generated on the CPU in \(await leaves.generationTime) (not timed below)")
        let cpuEngine = DataParallelEngine(structure: graph, leaves: leaves, backend: CPUFixpointBackend())
        #if canImport(Metal)
        let metal = MetalFixpointBackend()
        let metalEngine = metal.map { DataParallelEngine(structure: graph, leaves: leaves, backend: $0) }
        if let metal {
            let start = clock.now
            try await metal.load(structure: graph)
            print("BENCH metal structure uploaded in \(clock.now - start) (not timed below)")
        }
        #endif
        for (requirement, plan) in plans {
            var cpuResult: BitSet?
            if nodes <= cpuLimit {
                let start = clock.now
                let failing = try await cpuEngine.failingInitialStates(plan)
                print("BENCH cpu   \(requirement): \(clock.now - start) (holds: \(failing.isEmpty))")
                cpuResult = try await cpuEngine.satisfiedNodes(plan)
            }
            #if canImport(Metal)
            if let metalEngine {
                let start = clock.now
                let failing = try await metalEngine.failingInitialStates(plan)
                print("BENCH metal \(requirement): \(clock.now - start) (holds: \(failing.isEmpty))")
                if let cpuResult {
                    let gpuResult = try await metalEngine.satisfiedNodes(plan)
                    #expect(cpuResult == gpuResult, "Metal and CPU disagree on \(requirement)")
                }
            }
            #endif
        }
    }

}

/// Generates each set once, so that benchmarks can leave the cost of creating them out of the timings.
private actor CachedLeafTruth: LeafTruthProvider {

    /// The provider that generates the sets.
    private let base: any LeafTruthProvider

    /// The sets that have already been generated.
    private var cache: [LanguageExpression: LeafTruth] = [:]

    /// The time spent generating sets.
    private(set) var generationTime = Duration.zero

    /// Create a provider.
    init(base: any LeafTruthProvider) {
        self.base = base
    }

    /// The set for an expression.
    func truth(of expression: LanguageExpression) async throws -> LeafTruth {
        if let cached = cache[expression] {
            return cached
        }
        let clock = ContinuousClock()
        let start = clock.now
        let truth = try await base.truth(of: expression)
        generationTime += clock.now - start
        cache[expression] = truth
        return truth
    }

}

// swiftlint:enable function_body_length
// swiftlint:enable force_unwrapping
// swiftlint:enable missing_docs
