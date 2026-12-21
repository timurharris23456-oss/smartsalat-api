//
//  WidgetLeaderboard.swift
//  salattracker
//
//  Pure leaderboard logic for the SalatStreaks widget: rank everyone with the
//  shared comparator, then pick which window of rows to show around "me".
//  UI-free so it can be unit-tested.
//

import Foundation

/// A you/friend entry as the widget ranks it (from the shared snapshot).
struct LeaderEntry: Identifiable, Equatable, Codable {
    let id: String
    let name: String
    let streak: Int
    let completedCount: Int
    let isYou: Bool
    /// File name of the cached profile photo in the App Group container, if any.
    var avatarFile: String?

    init(id: String, name: String, streak: Int, completedCount: Int,
         isYou: Bool, avatarFile: String? = nil) {
        self.id = id
        self.name = name
        self.streak = streak
        self.completedCount = completedCount
        self.isYou = isYou
        self.avatarFile = avatarFile
    }
}

/// A ranked row: an entry plus its 1…N rank number.
struct LeaderRow: Identifiable, Equatable {
    let entry: LeaderEntry
    let rank: Int
    var id: String { entry.id }
}

/// One rendered slot in the widget — a ranked row, or an "add a friend" prompt.
enum LeaderSlot: Equatable {
    case row(LeaderRow)
    case addFriend
}

enum WidgetLeaderboard {
    /// Rank you + friends with the shared comparator; every row numbered 1…N.
    static func ranked(_ entries: [LeaderEntry]) -> [LeaderRow] {
        entries.sorted { a, b in
            LeaderboardCore.isAbove(
                streakA: a.streak, countA: a.completedCount, nameA: a.name, idA: a.id,
                streakB: b.streak, countB: b.completedCount, nameB: b.name, idB: b.id)
        }
        .enumerated()
        .map { LeaderRow(entry: $0.element, rank: $0.offset + 1) }
    }

    /// The window of up to `count` rows to show around "me":
    /// - me in the top `count` → the top `count` rows.
    /// - me last → the `count` rows ending at me (people above me, then me).
    /// - otherwise → the person above me, me, and the person below me.
    static func window(_ ranked: [LeaderRow], meID: String, count: Int = 3) -> [LeaderRow] {
        guard ranked.count > count else { return ranked }
        guard let idx = ranked.firstIndex(where: { $0.entry.id == meID }) else {
            return Array(ranked.prefix(count))
        }
        let n = ranked.count
        let start: Int
        if idx < count { start = 0 }                 // me in the top block
        else if idx >= n - 1 { start = n - count }   // me last → bottom block
        else { start = idx - 1 }                      // middle → one above me
        let clamped = min(max(start, 0), n - count)
        return Array(ranked[clamped..<clamped + count])
    }

    /// The `count` slots to render: the windowed rows, padded with "add a
    /// friend" slots when there are fewer than `count` people.
    static func slots(_ entries: [LeaderEntry], meID: String, count: Int = 3) -> [LeaderSlot] {
        let shown = window(ranked(entries), meID: meID, count: count)
        var result: [LeaderSlot] = shown.map { .row($0) }
        while result.count < count { result.append(.addFriend) }
        return result
    }

    /// True when the user has no friends yet (only "me" in the list).
    static func hasNoFriends(_ entries: [LeaderEntry]) -> Bool {
        entries.allSatisfy { $0.isYou }
    }
}
