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

    /// The earliest missed prayer you haven't already nudged them about, if any.
    var nudgeablePrayer: Prayer? { missedToday.first { !nudgedToday.contains($0) } }

    var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}

