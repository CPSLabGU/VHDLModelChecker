// BitSet.swift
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

/// A fixed-size set of the integers `0..<count`, stored as one bit per element.
///
/// The layout (little-endian 64-bit words, bit `i` of word `i / 64`) is the layout used on the GPU, so a
/// set can be copied to a device buffer without conversion.
struct BitSet: Equatable, Sendable {

    /// The number of elements the set can hold.
    let count: Int

    /// The words storing the bits.
    ///
    /// Bits at or beyond `count` are always zero.
    private(set) var words: [UInt64]

    /// The number of elements in the set.
    var population: Int {
        words.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    /// Whether the set has no elements.
    var isEmpty: Bool {
        !words.contains { $0 != 0 }
    }

    /// Create a set.
    /// - Parameters:
    ///   - count: The number of elements the set can hold.
    ///   - value: Whether every element starts in the set.
    init(count: Int, repeating value: Bool = false) {
        self.count = count
        self.words = [UInt64](repeating: value ? ~0 : 0, count: (count + 63) / 64)
        trimTail()
    }

    /// Create a set from its words.
    /// - Parameters:
    ///   - count: The number of elements the set can hold.
    ///   - words: The words of the set. Bits at or beyond `count` are ignored.
    init(count: Int, words: [UInt64]) {
        self.count = count
        self.words = words
        let needed = (count + 63) / 64
        if self.words.count < needed {
            self.words.append(contentsOf: [UInt64](repeating: 0, count: needed - self.words.count))
        } else if self.words.count > needed {
            self.words.removeLast(self.words.count - needed)
        }
        trimTail()
    }

    /// The intersection of two sets of the same size.
    static func & (lhs: BitSet, rhs: BitSet) -> BitSet {
        var result = lhs
        for index in result.words.indices {
            result.words[index] &= rhs.words[index]
        }
        return result
    }

    /// The union of two sets of the same size.
    static func | (lhs: BitSet, rhs: BitSet) -> BitSet {
        var result = lhs
        for index in result.words.indices {
            result.words[index] |= rhs.words[index]
        }
        return result
    }

    /// The complement of the set.
    func inverted() -> BitSet {
        var result = self
        for index in result.words.indices {
            result.words[index] = ~result.words[index]
        }
        result.trimTail()
        return result
    }

    /// Clear the bits beyond `count`.
    private mutating func trimTail() {
        let used = count & 63
        guard used != 0, let last = words.indices.last else {
            return
        }
        words[last] &= (1 << UInt64(used)) - 1
    }

    /// Whether an element is in the set.
    subscript(index: Int) -> Bool {
        get {
            words[index >> 6] & (1 << UInt64(index & 63)) != 0
        }
        set {
            if newValue {
                words[index >> 6] |= 1 << UInt64(index & 63)
            } else {
                words[index >> 6] &= ~(1 << UInt64(index & 63))
            }
        }
    }

}
