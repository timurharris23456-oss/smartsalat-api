//
//  WidgetLeaderboard.swift
//  salattracker
//
//  Pure leaderboard logic for the SalatStreaks widget: rank everyone with the
//  shared comparator, then pick which rows to show: the top 3, or the top 2 and me.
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
    /// What they prayed on `day`. Nil for a friend who shares only their streak, and
    /// in a list saved by app 1.4 or older: then nothing about their prayers is shown.
    var prayed: Set<Prayer>?
    /// The day the list is from ("2026-12-25").
    var day: String?
    /// The day it was where they are, if the server said so.
    var theirDay: String?
    /// My account on my own row, whose `id` is always "you".
    var account: String?
    /// I share only my streak: then my prayers don't decide my place, as on my friends' phones.
    var keepsPrayers: Bool?

    init(id: String, name: String, streak: Int, completedCount: Int,
         isYou: Bool, avatarFile: String? = nil,
         prayed: Set<Prayer>? = nil, day: String? = nil, theirDay: String? = nil,
         account: String? = nil, keepsPrayers: Bool? = nil) {
        self.id = id
        self.name = name
        self.streak = streak
        self.completedCount = completedCount
        self.isYou = isYou
        self.avatarFile = avatarFile
        self.prayed = prayed
        self.day = day
        self.theirDay = theirDay
        self.account = account
        self.keepsPrayers = keepsPrayers
    }

    var countForOrder: Int { keepsPrayers == true ? 0 : completedCount }

    /// The same person as seen on `day`: what they prayed on the day before says nothing
    /// about a new one. It stays a list from that day (`isWaiting`).
    func seen(on day: String) -> LeaderEntry {
        guard isWaiting(on: day) else { return self }
        return LeaderEntry(id: id, name: name, streak: streak, completedCount: 0, isYou: isYou,
                           avatarFile: avatarFile, prayed: prayed == nil ? nil : [], day: self.day,
                           theirDay: theirDay, account: account, keepsPrayers: keepsPrayers)
    }

    /// The app hasn't seen them on `day` yet, so nobody knows whether they prayed. It has
    /// if that day had begun where they are before it did here.
    func isWaiting(on day: String) -> Bool { self.day != nil && self.day != day && theirDay != day }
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
                streakA: a.streak, countA: a.countForOrder, accountA: a.account ?? a.id,
                streakB: b.streak, countB: b.countForOrder, accountB: b.account ?? b.id)
        }
        .enumerated()
        .map { LeaderRow(entry: $0.element, rank: $0.offset + 1) }
    }

    /// The up to `count` rows to show: the top `count`, or, when I'm further down, the
    /// ones at the top and me below them with my real place.
    static func window(_ ranked: [LeaderRow], meID: String, count: Int = 3) -> [LeaderRow] {
        guard let index = ranked.firstIndex(where: { $0.entry.id == meID }), index >= count else {
            return Array(ranked.prefix(count))
        }
        return ranked.prefix(count - 1) + [ranked[index]]
    }

    /// The `count` slots to render: those rows, padded with "add a
    /// friend" slots when there are fewer than `count` people.
    static func slots(_ entries: [LeaderEntry], meID: String, count: Int = 3) -> [LeaderSlot] {
        let shown = window(ranked(entries), meID: meID, count: count)
        var result: [LeaderSlot] = shown.map { .row($0) }
        while result.count < count { result.append(.addFriend) }
        return result
    }

    /// The streak with the most digits among the shown ones.
    static func widestStreak(_ slots: [LeaderSlot]) -> Int {
        slots.compactMap { if case let .row(row) = $0 { row.entry.streak } else { nil } }.max() ?? 0
    }

    /// True when the user has no friends yet (only "me" in the list).
    static func hasNoFriends(_ entries: [LeaderEntry]) -> Bool {
        entries.allSatisfy { $0.isYou }
    }
}
