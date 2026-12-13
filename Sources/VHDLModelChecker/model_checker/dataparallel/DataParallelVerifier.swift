// DataParallelVerifier.swift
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
import VHDLArrangementStructures
import VHDLKripkeStructures
import VHDLKripkeStructureStorage

/// Checks requirements against a structure with the data-parallel engine.
///
/// The structure is prepared once, and then any number of requirements can be checked. The verifier only
/// answers whether a requirement holds. A requirement that it cannot evaluate is reported as unsupported
/// rather than as an error, so that the caller can check it another way.
struct DataParallelVerifier: Sendable {

    /// The result of checking a requirement.
    enum Outcome: Equatable, Sendable {

        /// The requirement holds at every initial state.
        case satisfied

        /// The requirement does not hold at some initial state.
        case violated

        /// The requirement cannot be evaluated by the engine.
        case unsupported(reason: String)

    }

    /// The name of the hardware that evaluates the requirements.
    let backendName: String

    /// The name of the hardware that evaluates the language expressions of the requirements.
    let leafBackendName: String

    /// The granularity of every kind of cost in the structure.
    private let granularities: [ConstraintSymbol: ScientificQuantity]

    /// Finds the initial states that do not satisfy a plan.
    private let failingStates: @Sendable (FormulaPlan) async throws -> [Int]

    // swiftlint:disable function_body_length

    /// Prepare a structure for checking.
    ///
    /// Language expressions are evaluated on every node by a program running on the hardware, and the sets
    /// of nodes that satisfy them are kept so that each expression is only evaluated once. Expressions that
    /// a program cannot decide are evaluated on the CPU.
    /// - Parameters:
    ///   - structure: The structure to check.
    ///   - engine: The hardware to evaluate the requirements on. The GPU is only used when it is available.
    init<T>(structure: KripkeStructureIterator<T>, engine: Engine) async throws
    where T: KripkeStructureStore {
        let table = try await LeafNodeTable(structure: structure)
        let nodeIndexes = table.nodeIndexes
        let compact = try await CompactKripkeStructure(structure: structure, nodeIndexes: nodeIndexes)
        let nodeLeaves = try await NodeLeafTruth(structure: structure, nodeIndexes: nodeIndexes)
        let (kernel, kernelName) = Self.makeKernel(engine: engine)
        let leaves: any LeafTruthProvider
        if (try? await kernel.load(table: table)) != nil {
            leaves = CachingLeafTruth(
                base: LeafTableTruth(table: table, kernel: kernel, fallback: nodeLeaves)
            )
            self.leafBackendName = kernelName
        } else {
            leaves = CachingLeafTruth(base: nodeLeaves)
            self.leafBackendName = "CPU"
        }
        var costs: [ConstraintSymbol: NodeCosts] = [:]
        for symbol in [ConstraintSymbol.timeSymbol, .energySymbol] {
            if let nodeCosts = try await NodeCosts(
                structure: structure,
                nodeIndexes: nodeIndexes,
                symbol: symbol
            ) {
                costs[symbol] = nodeCosts
            }
        }
        let nodeCosts = costs
        self.granularities = structure.granularities
        #if canImport(Metal)
        if engine == .GPU, let metal = MetalFixpointBackend() {
            self.backendName = "GPU"
            self.failingStates = {
                try await DataParallelEngine(
                    structure: compact,
                    leaves: leaves,
                    backend: metal,
                    costs: nodeCosts
                )
                .failingInitialStates($0)
            }
            return
        }
        #endif
        self.backendName = "CPU"
        self.failingStates = {
            try await DataParallelEngine(
                structure: compact,
                leaves: leaves,
                backend: CPUFixpointBackend(),
                costs: nodeCosts
            )
            .failingInitialStates($0)
        }
    }

    // swiftlint:enable function_body_length

    /// Create the kernel that evaluates language expressions.
    /// - Parameter engine: The hardware that was requested.
    /// - Returns: The kernel and the name of its hardware.
    private static func makeKernel(engine: Engine) -> (any LeafKernel, String) {
        #if canImport(Metal)
        if engine == .GPU, let metal = MetalLeafKernel() {
            return (metal, "GPU")
        }
        #endif
        return (ReferenceLeafKernel(), "CPU")
    }

    /// Check a requirement.
    /// - Parameter requirement: The requirement to check.
    /// - Returns: Whether the requirement holds, or why it cannot be evaluated.
    func check(_ requirement: TCTLParser.Expression) async -> Outcome {
        guard let plan = FormulaPlan(expression: requirement.normalised, granularities: granularities) else {
            return .unsupported(reason: "The requirement uses a constraint that cannot be evaluated.")
        }
        do {
            return try await failingStates(plan).isEmpty ? .satisfied : .violated
        } catch let error as DataParallelError {
            return .unsupported(reason: error.description)
        } catch {
            return .unsupported(reason: "\(error)")
        }
    }

}

/// Describe the errors.
extension DataParallelError: CustomStringConvertible {

    /// A description of the error.
    var description: String {
        switch self {
        case .deadlock(let node):
            return "Node \(node) can be reached and has no successors."
        case .leaf(let error):
            return "A language expression could not be evaluated: \(error)."
        case .backend(let message):
            return "The backend failed: \(message)"
        case .unsupported(let message):
            return message
        }
    }

}
