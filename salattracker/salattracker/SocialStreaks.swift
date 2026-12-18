//
//  SocialStreaks.swift
//  salattracker
//
//  Models for the SalatStreaks social tab. Friends are sample data for now;
//  the "You" row is driven by real local data. Wiring these to real friends
//  needs accounts + a synced backend.
//

import Foundation

/// An incoming friend request: a stable username id plus the display name shown.
struct FriendRequest: Identifiable {
    let id: String      // username (stable id, used to accept/decline)
    let name: String    // display name (shown)

    var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}

/// What the leaderboard row's nudge control should display.
enum NudgeControlState: Equatable {
    case hidden          // no control shown
    case nudge(Prayer)   // an active "Nudge" button for this prayer
    case nudged          // a disabled "Nudged" pill (already nudged this window)
}

/// A single row in the streaks leaderboard (a friend, or you).
struct StreakEntry: Identifiable {
    let id: String      // username (stable id) — used for nudge/remove/report/calendar
    let name: String    // display name (shown) — or "You" for your own row
    let streak: Int
    let completedToday: Set<Prayer>
    var isYou: Bool = false
    var avatar: Data? = nil
    var nudgedToday: Set<Prayer> = []
    var privacy: FriendPrivacy = .full

    /// A friend who only shares their streak — hide their prayer data, calendar
    /// and Nudge button. Never applies to your own row.
    var isStreakOnly: Bool { privacy == .streakOnly && !isYou }

    var completedCount: Int { completedToday.count }
    var isComplete: Bool { completedToday.count == Prayer.allCases.count }

    /// Prayers this person hasn't completed today, in order.
    var missedToday: [Prayer] { Prayer.allCases.filter { !completedToday.contains($0) } }

    /// What the leaderboard's nudge control should show for this row, given the
    /// prayer whose time window is active now. Nudges are allowed once per prayer,
    /// only for the *current* prayer, and only while they haven't completed it:
    /// so `.nudge` shows for a current prayer they've missed and you haven't
    /// nudged yet; `.nudged` once you have; `.hidden` otherwise (your own row, a
    /// streak-only friend, no current prayer, or they've already prayed it).
    func nudgeState(current: Prayer?) -> NudgeControlState {
        guard !isYou, !isStreakOnly,
              let current, !completedToday.contains(current) else { return .hidden }
        return nudgedToday.contains(current) ? .nudged : .nudge(current)
    }

    var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}

/// A leaderboard row: an entry plus its rank (every row is ranked).
struct RankedEntry: Identifiable {
    let entry: StreakEntry
    let rank: Int
    var id: String { entry.id }
}

/// The SalatStreaks leaderboard ordering. Pure and UI-free so it can be tested.
enum Leaderboard {
    /// Orders everyone (including "You" and streak-only friends) highest streak
    /// first; ties broken by more prayers marked today, then name A–Z. Every row
    /// gets a rank, 1…N.
    static func ranked(_ entries: [StreakEntry]) -> [RankedEntry] {
        entries.sorted(by: isAbove).enumerated()
            .map { RankedEntry(entry: $0.element, rank: $0.offset + 1) }
    }

    /// Ranking order: streak desc, then prayers-today desc, then name A–Z (with
    /// id as a final stable tie-break).
    private static func isAbove(_ a: StreakEntry, _ b: StreakEntry) -> Bool {
        if a.streak != b.streak { return a.streak > b.streak }
        if a.completedCount != b.completedCount { return a.completedCount > b.completedCount }
        return nameAscending(a, b)
    }

    private static func nameAscending(_ a: StreakEntry, _ b: StreakEntry) -> Bool {
        switch a.name.localizedCaseInsensitiveCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id < b.id
        }
    }
}

