//
//  SocialStreaks.swift
//  salattracker
//
//  Models for the SalatStreaks tab: friends as the server sends them, and my own row
//  from the records on this phone.
//

import Foundation

/// An incoming friend request: a stable username id plus the display name shown.
struct FriendRequest: Identifiable, Codable, Equatable {
    let id: String      // username (stable id, used to accept/decline)
    let name: String    // display name (shown)
}

/// What the leaderboard row's nudge control should display.
enum NudgeControlState: Equatable {
    case hidden          // no control shown
    case nudge(Prayer)   // an active "Nudge" button for this prayer
    case nudged          // a disabled "Nudged" pill (already nudged this window)
}

/// A single row in the streaks leaderboard (a friend, or you).
struct StreakEntry: Identifiable, Codable, Equatable {
    let id: String      // username (stable id) — used for nudge/remove/report/calendar
    let name: String    // display name (shown) — or "You" for your own row
    let streak: Int
    var completedToday: Set<Prayer>
    var isYou: Bool = false
    var avatar: Data? = nil
    var nudgedToday: Set<Prayer> = []
    /// What they share. On my own row it only decides my place (`countForOrder`).
    var privacy: FriendPrivacy = .full
    /// My account on my own row, whose `id` is always "you".
    var account: String? = nil
    // About friends, from a server that knows app 1.5; nil from an older one:
    /// The day `completedToday` is about: today where they are ("2026-12-28").
    var today: String? = nil
    /// Whether their clock shows the same time as mine.
    var sameClock: Bool? = nil
    /// What they can be nudged for right now, by their own clock.
    var canNudge: Set<Prayer>? = nil

    var rank: StreakRank { .earned(by: streak) }

    /// A friend who only shares their streak — hide their prayer data, calendar
    /// and Nudge button. Never applies to your own row.
    var isStreakOnly: Bool { privacy == .streakOnly && !isYou }

    var completedCount: Int { completedToday.count }

    /// The prayers today that decide between equal streaks: only what everyone sees, so
    /// that the order is the same on every phone. Mine don't count if I don't share them.
    var countForOrder: Int { privacy == .streakOnly ? 0 : completedCount }

    /// The same person as seen on this day of mine. Where they are it may have begun
    /// already; otherwise nobody has prayed yet, until the server says so.
    func on(_ day: String) -> StreakEntry {
        guard today != day else { return self }
        var entry = self
        entry.completedToday = []
        entry.nudgedToday = []
        entry.today = nil
        entry.canNudge = nil
        return entry
    }
    var isComplete: Bool { completedToday.count == Prayer.allCases.count }

    /// Prayers this person hasn't completed today, in order.
    var missedToday: [Prayer] { Prayer.allCases.filter { !completedToday.contains($0) } }

    /// What the leaderboard's nudge control should show for this row, given the
    /// prayer whose time window is active now. Nudges are allowed once per prayer,
    /// only for the *current* prayer, and only while they haven't completed it:
    /// so `.nudge` shows for a current prayer they've missed and you haven't
    /// nudged yet; `.nudged` once you have; `.hidden` otherwise (your own row, a
    /// streak-only friend, no current prayer, they've already prayed it, or it's
    /// night where they are).
    func nudgeState(current: Prayer?) -> NudgeControlState {
        guard !isYou, !isStreakOnly,
              let current, !completedToday.contains(current) else { return .hidden }
        if nudgedToday.contains(current) { return .nudged }
        return canNudge?.contains(current) ?? true ? .nudge(current) : .hidden
    }
}

/// A leaderboard row: an entry plus its place (every row has one). The place (1st, 2nd)
/// is something else than the entry's `rank` (Gold, Platinum).
struct PlacedEntry: Identifiable {
    let entry: StreakEntry
    let place: Int
    var id: String { entry.id }
}

/// The SalatStreaks leaderboard ordering. Pure and UI-free so it can be tested.
enum Leaderboard {
    /// Orders everyone (including "You" and streak-only friends) highest streak
    /// first; ties broken by more prayers marked today, then by account. Every row
    /// gets a place, 1…N.
    static func placed(_ entries: [StreakEntry]) -> [PlacedEntry] {
        entries.sorted { isAbove($0, $1) }.enumerated()
            .map { PlacedEntry(entry: $0.element, place: $0.offset + 1) }
    }

    /// Ranking order lives in `LeaderboardCore` so the app and the widget rank
    /// identically: streak desc, then prayers-today desc, then account.
    private static func isAbove(_ a: StreakEntry, _ b: StreakEntry) -> Bool {
        LeaderboardCore.isAbove(streakA: a.streak, countA: a.countForOrder, accountA: a.account ?? a.id,
                                streakB: b.streak, countB: b.countForOrder, accountB: b.account ?? b.id)
    }
}

