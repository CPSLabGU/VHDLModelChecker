// LeafProgram.swift
// VHDLModelChecker
//
// Created by Morgan McColl.
// Copyright © 2024 Morgan McColl. All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//
// 1. Redistributions of source code must retain the above copyright
//    notice, this list of conditions and the following disclaimer.
//
// 2. Redistributions in binary form must reproduce the above
//    copyright notice, this list of conditions and the following
//    disclaimer in the documentation and/or other materials
//    provided with the distribution.
//
// 3. All advertising materials mentioning features or use of this
//    software must display the following acknowledgement:
//
//    This product includes software developed by Morgan McColl.
//
// 4. Neither the name of the author nor the names of contributors
//    may be used to endorse or promote products derived from this
//    software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
// "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
// LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
// A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER
// OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
// PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
// PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
// LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
// NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// -----------------------------------------------------------------------
// This program is free software; you can redistribute it and/or
// modify it under the above terms or under the terms of the GNU
// General Public License as published by the Free Software Foundation;
// either version 2 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program; if not, see http://www.gnu.org/licenses/
// or write to the Free Software Foundation, Inc., 51 Franklin Street,
// Fifth Floor, Boston, MA  02110-1301, USA.

import Foundation
import TCTLParser
import VHDLKripkeStructures
import VHDLKripkeStructureStorage
import VHDLParsing

// swiftlint:disable file_length

/// The values produced by evaluating a ``LeafProgram``.
enum LeafValue {

    /// The expression is not satisfied.
    static let unsatisfied: Int32 = 0

    /// The expression is satisfied.
    static let satisfied: Int32 = 1

    /// The CPU evaluation of the expression throws an error.
    static let error: Int32 = 2

    /// The program cannot decide the result and the CPU must evaluate the expression.
    static let unsupported: Int32 = 3

}

/// The kinds of values stored in a ``LeafNodeTable``.
enum LeafKind {

    /// The node has no such property.
    static let missing: Int32 = 0

    /// A boolean.
    static let boolean: Int32 = 1

    /// An integer that fits in an `Int32`.
    static let integer: Int32 = 2

    /// A bit, stored using the code of the equivalent logic value.
    static let bit: Int32 = 3

    /// A logic value.
    static let logic: Int32 = 4

    /// A value that is not supported by the GPU.
    static let unsupported: Int32 = 5

}

/// The instruction set of a ``LeafProgram``.
///
/// Every instruction occupies four `Int32` values: the opcode followed by three operands.
enum LeafOpcode: Int32 {

    /// Push a constant value (`a`).
    case constant = 0

    /// Replace the top of the stack with its negation.
    case not = 1

    /// Pop two values and push their conjunction.
    case and = 2

    /// Pop two values and push their disjunction.
    case or = 3

    /// Push whether a property (column `a`) equals a literal (kind `b`, value `c`).
    case equalsCell = 4

    /// Push whether a property (column `a`) is greater than a literal (kind `b`, value `c`).
    case greaterThanCell = 5

    /// Push whether the current (`a` = 0) or next (`a` = 1) state has the name id `b`.
    case equalsState = 6

    /// Push whether `executeOnEntry` equals the boolean `a`.
    case equalsEntry = 7

    /// Push `executeOnEntry`.
    case executeOnEntry = 8

    /// Push the boolean value of a property (column `a`).
    case referenceCell = 9

}

/// A table of the properties of every node in a Kripke structure, packed into integers.
///
/// The table is created once per verification and is read-only afterwards, which allows it to be uploaded
/// to a GPU.
struct LeafNodeTable: Sendable {

    /// The index of every node.
    let nodeIndexes: [UUID: Int]

    /// The column of every property.
    let columns: [VariableName: Int32]

    /// The id of every state name.
    let nameIds: [VariableName: Int32]

    /// The kind of every cell in row-major order.
    let cellKinds: [Int32]

    /// The value of every cell in row-major order.
    let cellValues: [Int32]

    /// For every node: `executeOnEntry`, the current state id and the next state id.
    let nodeInfo: [Int32]

    /// The number of columns.
    var columnCount: Int {
        columns.count
    }

    /// Pack the nodes of a structure.
    /// - Parameter structure: The structure to pack.
    init<T>(structure: KripkeStructureIterator<T>) async throws where T: KripkeStructureStore {
        var nodes: [UUID: Node] = [:]
        var cursor: StoreCursor?
        repeat {
            let page = try await structure.store.nodes(after: cursor, limit: 1024)
            for view in page.items {
                nodes[view.id] = view.node
            }
            cursor = page.nextCursor
        } while cursor != nil
        let names = Set(nodes.lazy.flatMap { $0.value.properties.keys }).sorted { $0.rawValue < $1.rawValue }
        var columns: [VariableName: Int32] = [:]
        for (index, name) in names.enumerated() {
            columns[name] = Int32(index)
        }
        var nameIds: [VariableName: Int32] = [:]
        var nodeIndexes: [UUID: Int] = [:]
        var kinds = [Int32](repeating: LeafKind.missing, count: nodes.count * names.count)
        var values = [Int32](repeating: 0, count: nodes.count * names.count)
        var info = [Int32](repeating: 0, count: nodes.count * 3)
        for (index, element) in nodes.enumerated() {
            let node = element.value
            nodeIndexes[element.key] = index
            for state in [node.currentState, node.nextState] where nameIds[state] == nil {
                nameIds[state] = Int32(nameIds.count)
            }
            info[index * 3] = node.executeOnEntry ? 1 : 0
            info[index * 3 + 1] = nameIds[node.currentState] ?? -1
            info[index * 3 + 2] = nameIds[node.nextState] ?? -1
            for (name, literal) in node.properties {
                guard let column = columns[name] else {
                    continue
                }
                let encoded = Self.encode(literal)
                kinds[index * names.count + Int(column)] = encoded.kind
                values[index * names.count + Int(column)] = encoded.value
            }
        }
        self.nodeIndexes = nodeIndexes
        self.columns = columns
        self.nameIds = nameIds
        self.cellKinds = kinds
        self.cellValues = values
        self.nodeInfo = info
    }

    /// Encode a literal.
    /// - Parameter literal: The literal to encode.
    /// - Returns: The kind and value of the literal.
    static func encode(_ literal: SignalLiteral) -> (kind: Int32, value: Int32) {
        switch literal {
        case .boolean(let value):
            return (LeafKind.boolean, value ? 1 : 0)
        case .integer(let value):
            guard let value = Int32(exactly: value) else {
                return (LeafKind.unsupported, 0)
            }
            return (LeafKind.integer, value)
        case .bit(let value):
            return (LeafKind.bit, code(LogicLiteral(bit: value)))
        case .logic(let value):
            return (LeafKind.logic, code(value))
        case .decimal, .vector:
            return (LeafKind.unsupported, 0)
        }
    }

    /// The code of a logic literal.
    private static func code(_ literal: LogicLiteral) -> Int32 {
        switch literal {
        case .low:
            return 0
        case .high:
            return 1
        case .uninitialized:
            return 2
        case .unknown:
            return 3
        case .highImpedance:
            return 4
        case .weakSignal:
            return 5
        case .weakSignalLow:
            return 6
        case .weakSignalHigh:
            return 7
        case .dontCare:
            return 8
        }
    }

}

/// A language expression compiled into a stack machine program that mirrors the semantics of
/// `LanguageExpression.verify(node:)`.
///
/// Evaluating a program produces a ``LeafValue``. A program never throws: results that would raise an
/// error, or that the program cannot decide, are reported as ``LeafValue/error`` and
/// ``LeafValue/unsupported`` so that the caller can re-evaluate the expression on the CPU.
struct LeafProgram: Equatable, Hashable, Sendable {

    /// The maximum depth of the evaluation stack.
    ///
    /// GPU kernels allocate a stack of this size.
    static let maxStackDepth = 32

    /// The instructions of the program.
    let code: [Int32]

    /// The number of instructions in the program.
    var instructionCount: Int {
        code.count / 4
    }

    // swiftlint:disable function_body_length

    /// Evaluate the program against a node.
    ///
    /// This is the reference implementation of the GPU kernel.
    /// - Parameters:
    ///   - node: The index of the node in `table`.
    ///   - table: The packed nodes.
    /// - Returns: The result of the evaluation.
    func evaluate(node: Int, table: LeafNodeTable) -> Int32 {
        var stack = [Int32](repeating: LeafValue.error, count: Self.maxStackDepth + 1)
        var top = 0
        var pc = 0
        while pc + 3 < code.count {
            let a = code[pc + 1]
            let b = code[pc + 2]
            let c = code[pc + 3]
            pc += 4
            guard let opcode = LeafOpcode(rawValue: code[pc - 4]) else {
                return LeafValue.error
            }
            switch opcode {
            case .constant:
                stack[top] = a
                top += 1
            case .not:
                stack[top - 1] = Self.not(stack[top - 1])
            case .and:
                stack[top - 2] = Self.and(stack[top - 2], stack[top - 1])
                top -= 1
            case .or:
                stack[top - 2] = Self.or(stack[top - 2], stack[top - 1])
                top -= 1
            case .equalsCell:
                let cell = node * table.columnCount + Int(a)
                stack[top] = Self.equals(
                    kind: table.cellKinds[cell],
                    value: table.cellValues[cell],
                    literalKind: b,
                    literalValue: c
                )
                top += 1
            case .greaterThanCell:
                let cell = node * table.columnCount + Int(a)
                stack[top] = Self.greaterThan(
                    kind: table.cellKinds[cell],
                    value: table.cellValues[cell],
                    literalKind: b,
                    literalValue: c
                )
                top += 1
            case .equalsState:
                stack[top] = table.nodeInfo[node * 3 + 1 + Int(a)] == b ? LeafValue.satisfied : 0
                top += 1
            case .equalsEntry:
                stack[top] = table.nodeInfo[node * 3] == a ? LeafValue.satisfied : 0
                top += 1
            case .executeOnEntry:
                stack[top] = table.nodeInfo[node * 3] != 0 ? LeafValue.satisfied : 0
                top += 1
            case .referenceCell:
                let cell = node * table.columnCount + Int(a)
                let isTrue = table.cellKinds[cell] == LeafKind.boolean && table.cellValues[cell] != 0
                stack[top] = isTrue ? LeafValue.satisfied : 0
                top += 1
            }
        }
        return top == 1 ? stack[0] : LeafValue.error
    }

    // swiftlint:enable function_body_length

}

/// The three-valued logic and comparisons shared by every instruction.
extension LeafProgram {

    /// Negation.
    private static func not(_ value: Int32) -> Int32 {
        switch value {
        case LeafValue.unsatisfied:
            return LeafValue.satisfied
        case LeafValue.satisfied:
            return LeafValue.unsatisfied
        default:
            return value
        }
    }

    /// Conjunction that does not propagate errors from the right-hand side when the left-hand side is
    /// unsatisfied.
    private static func and(_ lhs: Int32, _ rhs: Int32) -> Int32 {
        switch lhs {
        case LeafValue.unsatisfied:
            return LeafValue.unsatisfied
        case LeafValue.satisfied:
            return rhs
        default:
            return lhs
        }
    }

    /// Disjunction that does not propagate errors from the right-hand side when the left-hand side is
    /// satisfied.
    private static func or(_ lhs: Int32, _ rhs: Int32) -> Int32 {
        switch lhs {
        case LeafValue.satisfied:
            return LeafValue.satisfied
        case LeafValue.unsatisfied:
            return rhs
        default:
            return lhs
        }
    }

    /// Value-based equality of a cell and a literal.
    private static func equals(kind: Int32, value: Int32, literalKind: Int32, literalValue: Int32) -> Int32 {
        if kind == LeafKind.missing {
            return LeafValue.error
        }
        if kind == LeafKind.unsupported {
            return LeafValue.unsupported
        }
        let isLogic = { (kind: Int32) in kind == LeafKind.bit || kind == LeafKind.logic }
        guard kind == literalKind || (isLogic(kind) && isLogic(literalKind)) else {
            return LeafValue.unsatisfied
        }
        return value == literalValue ? LeafValue.satisfied : LeafValue.unsatisfied
    }

    /// Whether a cell is greater than a literal.
    private static func greaterThan(
        kind: Int32,
        value: Int32,
        literalKind: Int32,
        literalValue: Int32
    ) -> Int32 {
        if kind == LeafKind.missing {
            return LeafValue.unsatisfied
        }
        if kind == LeafKind.unsupported {
            return LeafValue.unsupported
        }
        guard kind == LeafKind.integer, literalKind == LeafKind.integer else {
            return LeafValue.unsatisfied
        }
        return value > literalValue ? LeafValue.satisfied : LeafValue.unsatisfied
    }

}

/// Compiles language expressions into ``LeafProgram``s.
struct LeafProgramCompiler: Sendable {

    /// An error thrown when an expression cannot be compiled.
    private struct Unsupported: Error {}

    /// A program under construction.
    private struct Builder {

        /// The instructions.
        var code: [Int32] = []

        /// The current depth of the stack.
        var depth = 0

        /// The maximum depth of the stack.
        var maxDepth = 0

        /// Append an instruction.
        mutating func push(_ opcode: LeafOpcode, _ a: Int32 = 0, _ b: Int32 = 0, _ c: Int32 = 0) {
            code.append(contentsOf: [opcode.rawValue, a, b, c])
            switch opcode {
            case .not:
                break
            case .and, .or:
                depth -= 1
            default:
                depth += 1
            }
            maxDepth = max(maxDepth, depth)
        }

        /// Append a constant.
        mutating func constant(_ value: Int32) {
            push(.constant, value)
        }

    }

    /// The packed nodes the programs will run against.
    let table: LeafNodeTable

    /// Compile an expression.
    /// - Parameter expression: The expression to compile.
    /// - Returns: The program, or `nil` when the expression uses features the GPU does not support.
    func compile(_ expression: LanguageExpression) -> LeafProgram? {
        var builder = Builder()
        do {
            switch expression {
            case .vhdl(let expression):
                switch expression {
                case .boolean(let expression):
                    try emit(expression, &builder)
                case .conditional(let expression):
                    try emit(expression, &builder)
                }
            }
        } catch {
            return nil
        }
        guard builder.maxDepth <= LeafProgram.maxStackDepth else {
            return nil
        }
        return LeafProgram(code: builder.code)
    }

    /// Emit an expression.
    private func emit(_ expression: VHDLParsing.Expression, _ builder: inout Builder) throws {
        switch expression {
        case .conditional(let condition):
            try emit(condition, &builder)
        case .logical(let operation):
            try emit(operation, &builder)
        case .precedence(let value):
            try emit(value, &builder)
        case .reference:
            guard let name = expression.variable else {
                builder.constant(LeafValue.error)
                return
            }
            if name == .executeOnEntry {
                builder.push(.executeOnEntry)
            } else if let column = table.columns[name] {
                builder.push(.referenceCell, column)
            } else {
                builder.constant(LeafValue.unsatisfied)
            }
        default:
            builder.constant(LeafValue.error)
        }
    }

    /// Emit a conditional expression.
    private func emit(_ expression: ConditionalExpression, _ builder: inout Builder) throws {
        switch expression {
        case .literal(let value):
            builder.constant(value ? LeafValue.satisfied : LeafValue.unsatisfied)
        case .edge:
            builder.constant(LeafValue.error)
        case .comparison(let comparison):
            try emit(comparison, &builder)
        }
    }

    /// Emit a boolean expression.
    private func emit(_ expression: BooleanExpression, _ builder: inout Builder) throws {
        switch expression {
        case .and(let lhs, let rhs):
            try emit(lhs, &builder)
            try emit(rhs, &builder)
            builder.push(.and)
        case .or(let lhs, let rhs):
            try emit(lhs, &builder)
            try emit(rhs, &builder)
            builder.push(.or)
        case .not(let value):
            try emit(value, &builder)
            builder.push(.not)
        case .nand(let lhs, let rhs):
            try emit(BooleanExpression.and(lhs: lhs, rhs: rhs), &builder)
            builder.push(.not)
        case .nor(let lhs, let rhs):
            try emit(BooleanExpression.or(lhs: lhs, rhs: rhs), &builder)
            builder.push(.not)
        case .xor(let lhs, let rhs):
            try emit(lhs, &builder)
            builder.push(.not)
            try emit(rhs, &builder)
            builder.push(.and)
            try emit(lhs, &builder)
            try emit(rhs, &builder)
            builder.push(.not)
            builder.push(.and)
            builder.push(.or)
        case .xnor(let lhs, let rhs):
            try emit(BooleanExpression.xor(lhs: lhs, rhs: rhs), &builder)
            builder.push(.not)
        }
    }

    /// Emit a comparison.
    private func emit(_ operation: ComparisonOperation, _ builder: inout Builder) throws {
        switch operation {
        case .equality(let lhs, let rhs):
            try emitEquality(lhs, rhs, &builder)
        case .notEquals(let lhs, let rhs):
            try emitEquality(lhs, rhs, &builder)
            builder.push(.not)
        case .greaterThan(let lhs, let rhs):
            try emitGreaterThan(lhs, rhs, &builder)
        case .greaterThanOrEqual(let lhs, let rhs):
            try emitGreaterThan(lhs, rhs, &builder)
            try emitEquality(lhs, rhs, &builder)
            builder.push(.or)
        case .lessThan(let lhs, let rhs):
            try emitGreaterThan(lhs, rhs, &builder)
            try emitEquality(lhs, rhs, &builder)
            builder.push(.or)
            builder.push(.not)
        case .lessThanOrEqual(let lhs, let rhs):
            try emitGreaterThan(lhs, rhs, &builder)
            builder.push(.not)
        }
    }

    /// Emit an equality comparison.
    private func emitEquality(
        _ lhs: VHDLParsing.Expression,
        _ rhs: VHDLParsing.Expression,
        _ builder: inout Builder
    ) throws {
        guard let name = lhs.variable else {
            builder.constant(LeafValue.error)
            return
        }
        switch name {
        case .currentState, .nextState:
            guard let state = rhs.variable else {
                builder.constant(LeafValue.unsatisfied)
                return
            }
            builder.push(.equalsState, name == .currentState ? 0 : 1, table.nameIds[state] ?? -1)
        case .executeOnEntry:
            guard let literal = rhs.literal else {
                builder.constant(LeafValue.error)
                return
            }
            if case .boolean(let value) = literal {
                builder.push(.equalsEntry, value ? 1 : 0)
            } else {
                builder.constant(LeafValue.unsatisfied)
            }
        default:
            guard let column = table.columns[name], let literal = rhs.literal else {
                builder.constant(LeafValue.error)
                return
            }
            let encoded = try encode(literal)
            builder.push(.equalsCell, column, encoded.kind, encoded.value)
        }
    }

    /// Emit a greater-than comparison.
    private func emitGreaterThan(
        _ lhs: VHDLParsing.Expression,
        _ rhs: VHDLParsing.Expression,
        _ builder: inout Builder
    ) throws {
        guard let name = lhs.variable, let literal = rhs.literal else {
            builder.constant(LeafValue.error)
            return
        }
        guard let column = table.columns[name] else {
            builder.constant(LeafValue.unsatisfied)
            return
        }
        let encoded = try encode(literal)
        builder.push(.greaterThanCell, column, encoded.kind, encoded.value)
    }

    /// Encode a literal, throwing when the GPU cannot represent it.
    private func encode(_ literal: SignalLiteral) throws -> (kind: Int32, value: Int32) {
        let encoded = LeafNodeTable.encode(literal)
        guard encoded.kind != LeafKind.unsupported else {
            throw Unsupported()
        }
        return encoded
    }

}

/// A device that runs ``LeafProgram``s against a ``LeafNodeTable``.
protocol LeafKernel: Sendable {

    /// Load the packed nodes. This is called once before any call to ``run(code:requests:)``.
    /// - Parameter table: The nodes to run programs against.
    func load(table: LeafNodeTable) async throws

    /// Run a batch of programs.
    /// - Parameters:
    ///   - code: The instructions of all programs.
    ///   - requests: Three values for every request: the index of the first instruction of the program,
    ///     the number of instructions in the program, and the index of the node to evaluate.
    /// - Returns: The ``LeafValue`` of every request.
    func run(code: [Int32], requests: [Int32]) async throws -> [Int32]

    /// Run a program on every loaded node.
    /// - Parameters:
    ///   - program: The program to run.
    ///   - nodeCount: The number of loaded nodes.
    /// - Returns: The nodes that satisfy the program, and whether any node could not be decided.
    func runAll(program: LeafProgram, nodeCount: Int) async throws -> LeafBits

}

/// The result of running a program on every node.
struct LeafBits: Sendable {

    /// The words of the set of nodes that satisfy the program.
    ///
    /// Bit `i` of word `w` is node `64 * w + i`, and bits beyond the last node are zero.
    var satisfied: [UInt64]

    /// Whether the result could not be decided for some node, so the whole expression has to be evaluated
    /// on the CPU.
    var deferred: Bool

}

/// Add running a program on every node to every kernel.
extension LeafKernel {

    /// Run a program on every loaded node.
    ///
    /// This requests each node in turn. Kernels that can run a program on every node without a request
    /// for each should provide their own implementation.
    func runAll(program: LeafProgram, nodeCount: Int) async throws -> LeafBits {
        try await runAllByRequests(program: program, nodeCount: nodeCount)
    }

    /// Run a program on every loaded node by requesting each node in turn.
    func runAllByRequests(program: LeafProgram, nodeCount: Int) async throws -> LeafBits {
        let chunkSize = 1 << 20
        var words = [UInt64](repeating: 0, count: (nodeCount + 63) / 64)
        for start in stride(from: 0, to: nodeCount, by: chunkSize) {
            let end = min(start + chunkSize, nodeCount)
            var requests: [Int32] = []
            requests.reserveCapacity((end - start) * 3)
            for node in start..<end {
                requests.append(contentsOf: [0, Int32(program.instructionCount), Int32(node)])
            }
            let values = try await run(code: program.code, requests: requests)
            guard values.count == end - start else {
                return LeafBits(satisfied: [], deferred: true)
            }
            for (offset, value) in values.enumerated() {
                switch value {
                case LeafValue.satisfied:
                    words[(start + offset) / 64] |= 1 << UInt64((start + offset) % 64)
                case LeafValue.unsatisfied:
                    continue
                default:
                    return LeafBits(satisfied: [], deferred: true)
                }
            }
        }
        return LeafBits(satisfied: words, deferred: false)
    }

}

/// A kernel that runs programs on the CPU. This is the reference implementation of the GPU kernel.
actor ReferenceLeafKernel: LeafKernel {

    /// The loaded nodes.
    private var table: LeafNodeTable?

    /// Create a kernel.
    init() {}

    /// Load the packed nodes.
    func load(table: LeafNodeTable) async throws {
        self.table = table
    }

    /// Run a batch of programs.
    func run(code: [Int32], requests: [Int32]) async throws -> [Int32] {
        guard let table else {
            throw ModelCheckerError.internalError
        }
        return stride(from: 0, to: requests.count, by: 3)
            .map {
                let start = Int(requests[$0]) * 4
                let end = start + Int(requests[$0 + 1]) * 4
                return LeafProgram(code: Array(code[start..<end]))
                    .evaluate(
                        node: Int(requests[$0 + 2]),
                        table: table
                    )
            }
    }

    /// Run a program on every loaded node, spreading the nodes over the available cores.
    func runAll(program: LeafProgram, nodeCount: Int) async throws -> LeafBits {
        guard let table else {
            throw ModelCheckerError.internalError
        }
        let wordCount = (nodeCount + 63) / 64
        let wordsPerTask = 1 << 10
        return await withTaskGroup(of: (first: Int, words: [UInt64], deferred: Bool).self) { group in
            for first in stride(from: 0, to: wordCount, by: wordsPerTask) {
                group.addTask {
                    let last = min(first + wordsPerTask, wordCount)
                    var words = [UInt64](repeating: 0, count: last - first)
                    var deferred = false
                    for word in first..<last {
                        let start = word * 64
                        for node in start..<min(start + 64, nodeCount) {
                            switch program.evaluate(node: node, table: table) {
                            case LeafValue.satisfied:
                                words[word - first] |= 1 << UInt64(node - start)
                            case LeafValue.unsatisfied:
                                continue
                            default:
                                deferred = true
                            }
                        }
                    }
                    return (first, words, deferred)
                }
            }
            var words = [UInt64](repeating: 0, count: wordCount)
            var deferred = false
            for await chunk in group {
                words.replaceSubrange(chunk.first..<chunk.first + chunk.words.count, with: chunk.words)
                deferred = deferred || chunk.deferred
            }
            return LeafBits(satisfied: words, deferred: deferred)
        }
    }

}

// swiftlint:enable file_length
