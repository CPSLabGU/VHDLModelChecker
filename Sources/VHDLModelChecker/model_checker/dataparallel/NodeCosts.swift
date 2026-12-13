// NodeCosts.swift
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

/// The cost of leaving each node of a structure for one kind of cost, such as time or energy.
///
/// Costs are stored as whole multiples of the granularity of the structure. A node can only be described
/// by a single cost when every edge leaving it has the same cost, which is the case for structures
/// generated from arrangements. Structures that do not have this property are not supported by the
/// data-parallel engine.
struct NodeCosts: Sendable {

    /// The symbol of the cost, such as `t` for time.
    let symbol: ConstraintSymbol

    /// The smallest difference between two costs that the checker distinguishes.
    let granularity: ScientificQuantity

    /// The cost of leaving each node, in multiples of `granularity`.
    let costs: [UInt32]

    /// The largest cost in `costs`.
    var maximum: UInt32 {
        costs.max() ?? 0
    }

    /// Create the costs of a structure.
    /// - Parameters:
    ///   - structure: The structure containing the nodes.
    ///   - nodeIndexes: The index of every node.
    ///   - symbol: The kind of cost to read.
    /// - Returns: `nil` if the structure has no such cost, or the edges of a node have different costs.
    init?<T>(structure: KripkeStructureIterator<T>, nodeIndexes: [UUID: Int], symbol: ConstraintSymbol)
        async throws where T: KripkeStructureStore
    {
        guard let granularity = structure.granularities[symbol] else {
            return nil
        }
        var costs = [UInt32](repeating: 0, count: nodeIndexes.count)
        for (id, index) in nodeIndexes {
            var cost: Int?
            let edges = try await structure.store.edges(node: id)
            for edge in edges {
                let quantity = symbol == .energySymbol ? edge.cost.energy : edge.cost.time
                let units = Self.units(of: quantity, granularity: granularity)
                guard units < Int(UInt32.max), cost == nil || cost == units else {
                    return nil
                }
                cost = units
            }
            costs[index] = UInt32(cost ?? 0)
        }
        self.symbol = symbol
        self.granularity = granularity
        self.costs = costs
    }

    /// Express a quantity as a whole number of multiples of a granularity.
    /// - Parameters:
    ///   - quantity: The quantity.
    ///   - granularity: The granularity.
    /// - Returns: The number of granules in `quantity`, which is very large for an unbounded quantity.
    static func units(of quantity: ScientificQuantity, granularity: ScientificQuantity) -> Int {
        let unbounded = Int.max / 4
        if quantity == .max {
            return unbounded
        }
        guard quantity.coefficient != 0 else {
            return 0
        }
        guard granularity.coefficient != 0 else {
            return unbounded
        }
        let value = (quantity.quantity / granularity.quantity).rounded()
        return value.isFinite && value < Double(unbounded) ? Int(value) : unbounded
    }

}
