// VHDLModelChecker.swift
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
import VHDLParsing

/// A model checker for verifying VHDL LLFSMs.
public struct VHDLModelChecker {

    /// Creates a new model checker.
    public init() {}

    /// Verify a VHDL LLFSM against a set of requirements.
    /// - Parameters:
    ///   - structure: The Kripke structure representing the VHDL LLFSM.
    ///   - specification: The requirements to verify against the VHDL LLFSM.
    ///   - store: The store to use throughout the verification.
    ///   - path: The path to the store if required.
    ///   - engine: The engine used to evaluate the language expressions of the specification. The GPU
    ///     engine requires Metal and falls back to the CPU when it is unavailable.
    ///   - algorithm: The algorithm used to check the requirements. The data-parallel algorithm is faster
    ///     on large structures and uses `engine` to choose the hardware that it runs on.
    public func verify<T>(
        structure: T,
        against specification: [RequirementsSpecification],
        store: VerificationStore = .inMemory,
        path: String? = nil,
        engine: Engine = .default,
        algorithm: VerificationAlgorithm = .jobs
    ) async throws where T: KripkeStructureStore {
        switch store {
        case .inMemory:
            var evaluator: LeafJobBatchEvaluator?
            if engine == .GPU {
                print("Trying to use the GPU engine.")
                evaluator = LeafJobBatchEvaluator.gpu()
                if evaluator == nil {
                    print("The GPU engine is not available on this system. Falling back to the CPU.")
                } else {
                    print("Successfully initialized the GPU engine.")
                }
            }
            let profile = ProcessInfo.processInfo.environment[profileEnvironmentVariable] != nil
            if profile {
                print("Profiling enabled. Engine: \(evaluator == nil ? "CPU" : "GPU").")
            }
            try await self.verify(
                checker: TCTLModelChecker(store: InMemoryDataStore(), evaluator: evaluator, profile: profile),
                structure: structure,
                specification: specification,
                algorithm: algorithm,
                engine: engine
            )
        case .sqlite:
            throw UnrecoverableError.notSupported
        // guard let path else {
        //     throw ModelCheckerError.internalError
        // }
        // try self.verify(
        //     checker: TCTLModelChecker(store: try SQLiteJobStore(path: path)),
        //     structure: structure,
        //     specification: specification
        // )
        }
    }

    /// Verify a VHDL LLFSM against a set of TCTL requirements.
    /// - Parameters:
    ///   - checker: The model checker to use.
    ///   - structure: The Kripke structure representing the VHDL LLFSM.
    ///   - specification: The requirements to verify against the VHDL LLFSM.
    ///   - algorithm: The algorithm used to check the requirements.
    ///   - engine: The hardware that the data-parallel algorithm runs on.
    func verify<T, Store>(
        checker: TCTLModelChecker<T>,
        structure: Store,
        specification: [RequirementsSpecification],
        algorithm: VerificationAlgorithm = .jobs,
        engine: Engine = .default
    ) async throws where Store: KripkeStructureStore {
        print("Creating iterator...")
        let iterator = try await KripkeStructureIterator(store: structure)
        print("Done!")
        let clock = ContinuousClock()
        var verifier: DataParallelVerifier?
        print("Starting verification.")
        let elapsedTime = try await clock.measure {
            for requirement in specification {
                switch requirement {
                case .tctl(let specification):
                    guard algorithm == .dataParallel else {
                        try await checker.check(structure: iterator, specification: specification)
                        continue
                    }
                    let dataParallel: DataParallelVerifier
                    if let verifier {
                        dataParallel = verifier
                    } else {
                        dataParallel = try await DataParallelVerifier(structure: iterator, engine: engine)
                    }
                    verifier = dataParallel
                    try await self.verify(
                        checker: checker,
                        structure: iterator,
                        specification: specification,
                        verifier: dataParallel
                    )
                }
            }
        }
        print("Verification completed in \(elapsedTime) (± \(clock.minimumResolution)).")
    }

    /// Verify a TCTL specification with the data-parallel algorithm.
    ///
    /// Requirements that the data-parallel algorithm cannot evaluate are verified with the job-based
    /// checker. So are requirements that it finds do not hold, so that a counter example is reported in the
    /// same way as it is when only the job-based checker is used.
    /// - Parameters:
    ///   - checker: The job-based checker.
    ///   - structure: The structure to verify.
    ///   - specification: The specification to verify.
    ///   - verifier: The data-parallel verifier of the structure.
    private func verify<T, StoreType>(
        checker: TCTLModelChecker<T>,
        structure: KripkeStructureIterator<StoreType>,
        specification: Specification,
        verifier: DataParallelVerifier
    ) async throws where StoreType: KripkeStructureStore {
        let clock = ContinuousClock()
        let total = specification.requirements.count
        var rechecked: Set<Int> = []
        var violated: Set<Int> = []
        for (index, requirement) in specification.requirements.enumerated() {
            print(
                """
                Verifying Requirement (\(index + 1)/\(total)) on the \(verifier.backendName):
                \(requirement.rawValue.indent(amount: 1))
                """
            )
            let start = clock.now
            switch await verifier.check(requirement) {
            case .satisfied:
                print("Finished Requirement \(index + 1) in \(clock.now - start).\n\n")
            case .violated:
                print("Requirement \(index + 1) does not hold. Finding a counter example.\n\n")
                rechecked.insert(index)
                violated.insert(index)
            case .unsupported(let reason):
                print("Requirement \(index + 1) cannot be evaluated in parallel: \(reason)\n\n")
                rechecked.insert(index)
            }
        }
        guard !rechecked.isEmpty else {
            return
        }
        try await checker.check(structure: structure, specification: specification, requirements: rechecked)
        guard !violated.isEmpty else {
            return
        }
        let positions = violated.sorted().map { String($0 + 1) }.joined(separator: ", ")
        print(
            """
            Warning: The data-parallel algorithm reported that requirement(s) \(positions) do not hold, but \
            the job-based checker verified them. The result of the job-based checker has been used.
            """
        )
    }

}
