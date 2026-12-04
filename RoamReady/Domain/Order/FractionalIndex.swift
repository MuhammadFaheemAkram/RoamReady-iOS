//
//  FractionalIndex.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// SORT KEYS FOR TRIP STOPS (Phase 7A): a port of the API's
/// app/domain/fractional_index.py (and of the Android app's Kotlin port),
/// so this phone computes the same keys the server and the Android app would.
///
/// WHY NOT `order: Int` (what v1 stored)? Moving one stop renumbered the
/// others, so two people reordering offline would collide. A sort key is a
/// fraction between 0 and 1 written in base 62 ("V" = 0.V): between any two
/// keys there's always room for another, so a move changes ONE stop.
///
///     keyBetween(nil, nil)   -> "V"     the first stop
///     keyBetween("V", nil)   -> "W"     at the end
///     keyBetween(nil, "V")   -> "F"     at the start
///     keyBetween("V", "W")   -> "VV"    between two neighbours
///
/// Stops are ordered by sortKey, then id, in BYTE order ("B" < "a"): Swift's
/// `<` on these ASCII strings compares the same way as the server.
nonisolated enum FractionalIndex {
    static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    static let maxKeyLength = 64
    static let firstKey = "V"
    private static let base = 62

    /// 1...64 digits, not ending in "0" (the server's rule).
    static func isValidKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= maxKeyLength, key.last != digits[0] else { return false }
        return key.allSatisfy { digits.contains($0) }
    }

    /// The key for a stop placed between `before` and `after` (nil = the start / the end).
    static func keyBetween(_ before: String?, _ after: String?) -> String {
        precondition(before.map(isValidKey) ?? true, "invalid key \(before ?? "")")
        precondition(after.map(isValidKey) ?? true, "invalid key \(after ?? "")")
        if let before, let after { precondition(before < after, "\(before) is not before \(after)") }
        switch (before, after) {
        case (nil, nil): return firstKey
        case (let before?, nil): return keyAfter(before)
        case (nil, let after?): return midpoint(Array(""), Array(after))
        case (let before?, let after?): return midpoint(Array(before), Array(after))
        }
    }

    /// `count` increasing keys for a fresh list (v1's stops: order 0, 1, 2 -> V, W, X).
    static func keysFor(_ count: Int) -> [String] {
        var keys: [String] = []
        var previous: String?
        for _ in 0..<count {
            let key = keyBetween(previous, nil)
            keys.append(key)
            previous = key
        }
        return keys
    }

    private static func value(_ character: Character) -> Int { digits.firstIndex(of: character)! }

    /// "Add at the end": increase the first digit that can be, drop the rest.
    private static func keyAfter(_ key: String) -> String {
        let characters = Array(key)
        for index in characters.indices {
            let digit = value(characters[index])
            if digit < base - 1 {
                return String(characters[..<index]) + String(digits[digit + 1])
            }
        }
        return key + String(digits[1])
    }

    /// A key strictly between `low` and `high` (nil = above every key; low [] = below every key).
    private static func midpoint(_ low: [Character], _ high: [Character]?) -> String {
        if let high {
            var shared = 0
            while true {
                let lowDigit = shared < low.count ? low[shared] : digits[0]
                if lowDigit != high[shared] { break }
                shared += 1
            }
            if shared > 0 {
                let lowRest = shared < low.count ? Array(low[shared...]) : []
                return String(high[..<shared]) + midpoint(lowRest, Array(high[shared...]))
            }
        }
        let lowValue = low.isEmpty ? 0 : value(low[0])
        let highValue = high.map { value($0[0]) } ?? base
        if highValue - lowValue > 1 { return String(digits[(lowValue + highValue) / 2]) }
        if let high, high.count > 1 { return String(high[0]) }
        let lowRest = low.count > 1 ? Array(low[1...]) : []
        return String(digits[lowValue]) + midpoint(lowRest, nil)
    }

    /// For a reorder (drag and drop): the stops that must get a NEW key, and the
    /// key, so that the new order holds while as few stops as possible change.
    /// The stops that keep their key are the longest run already in order
    /// (a longest increasing subsequence of the old keys); every other stop
    /// gets a key between its kept neighbours. One drag = usually one MOVE_STOP.
    /// (The server's app/domain/reorder.py does the same for /optimize.)
    static func movesFor(newOrder: [(id: String, key: String)]) -> [(id: String, key: String)] {
        let keys = newOrder.map(\.key)
        let keep = Set(longestIncreasingRun(keys))
        var moves: [(id: String, key: String)] = []
        var previous: String?
        for (index, stop) in newOrder.enumerated() {
            if keep.contains(index) {
                previous = stop.key
                continue
            }
            // The next stop that keeps its key (or the end).
            var next: String?
            for later in (index + 1)..<newOrder.count where keep.contains(later) {
                next = newOrder[later].key
                break
            }
            let fits = previous.map { prev in next.map { prev < $0 } ?? true } ?? true
            let key = fits ? keyBetween(previous, next) : keyBetween(previous, nil)
            moves.append((stop.id, key))
            previous = key
        }
        return moves
    }

    /// Indexes of a longest strictly increasing subsequence (O(n²): trips are small).
    private static func longestIncreasingRun(_ keys: [String]) -> [Int] {
        guard !keys.isEmpty else { return [] }
        var length = Array(repeating: 1, count: keys.count)
        var previous = Array(repeating: -1, count: keys.count)
        for i in keys.indices {
            for j in 0..<i where keys[j] < keys[i] && length[j] + 1 > length[i] {
                length[i] = length[j] + 1
                previous[i] = j
            }
        }
        var index = length.indices.max { length[$0] < length[$1] }!
        var run: [Int] = []
        while index >= 0 {
            run.append(index)
            index = previous[index]
        }
        return run.reversed()
    }
}
