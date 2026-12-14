// KripkeStructureIterator.swift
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
import VHDLKripkeStructures
import VHDLKripkeStructureStorage

/// An object storing the kripke structure in-memory and providing easy access to the underlying nodes and
/// edges through identifiers.
actor KripkeStructureIterator<T> where T: KripkeStructureStore {

    /// The underlying store containing the kripke structure.
    ///
    /// This store is not isolated since all stores should handle their own concurrency and isolation
    /// internally.
    nonisolated let store: T

    /// The lowest granularities for each constraint.
    let granularities: [ConstraintSymbol: ScientificQuantity]

    /// Create the iterator from the `VHDLKripkeStructures` format.
    /// - Parameter structure: The kripke structure to store.
    /// - Parameter createStore: A closure that creates the store to use for storing the kripke structure.
    /// - Throws: Rethrows any errors thrown by the store during reset or load.
    /// - Warning: This initialiser resets the store before loading the new kripke structure.
    /// - SeeAlso: ``KripkeStructureStore``, ``KripkeStructure``.
    init(structure: KripkeStructure, createStore: () -> T) async throws {
        let store = createStore()
        try await store.reset()
        try await store.load(structure: structure)
        try await self.init(store: store)
    }

    /// Initialise the iterator from a store containing a kripke structure.
    /// - Parameter store: The store containing the kripke structure.
    init(store: T) async throws {
        var minEnergyExponent = Int.max
        var minTimeExponent = Int.max
        var cursor: StoreCursor?
        print("Calculating granularities...")
        let pageSize = 4096
        let pageCount = try await (store.nodeCount + pageSize - 1) / pageSize
        var pageNumber = 1
        repeat {
            let page = try await store.edges(after: cursor, limit: pageSize)
            page.items.forEach {
                let costs = $0.edges.lazy.map(\.cost)
                let energyCosts = costs.map(\.energy).filter { $0.coefficient != 0 }
                let minEnergy = energyCosts.map(\.exponent).min()
                let timeCosts = costs.map(\.time).filter { $0.coefficient != 0 }
                let minTime = timeCosts.map(\.exponent).min()
                if let minEnergy {
                    minEnergyExponent = min(minEnergyExponent, minEnergy)
                }
                if let minTime {
                    minTimeExponent = min(minTimeExponent, minTime)
                }
            }
            FileHandle.standardOutput.write(
                Data("\r|---Processed page \(pageNumber)/\(pageCount)\u{1B}[K".utf8)
            )
            pageNumber += 1
            cursor = page.nextCursor
        } while cursor != nil
        print("\nDone")
        let timeGranularity =
            minTimeExponent != .max
            ? ScientificQuantity(coefficient: 5, exponent: minTimeExponent - 2) : .zero
        let energyGranularity =
            minEnergyExponent != .max
            ? ScientificQuantity(coefficient: 5, exponent: minEnergyExponent - 2) : .zero
        let granularities: [ConstraintSymbol: ScientificQuantity] = [
            "t": timeGranularity, "E": energyGranularity,
        ]
        self.store = store
        self.granularities = granularities
    }

}

/// Add helper for `InMemory` stores.
extension KripkeStructureIterator where T == InMemoryStore {

    /// Create the iterator from the `VHDLKripkeStructures` format.
    /// - Parameter structure: The kripke structure to store.
    init(structure: KripkeStructure) async throws {
        try await self.init(structure: structure) { InMemoryStore() }
    }

}
