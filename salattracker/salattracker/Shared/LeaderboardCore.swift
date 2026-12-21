//
//  LeaderboardCore.swift
//  salattracker
//
//  The single source of truth for leaderboard ordering, shared by the in-app
//  SalatStreaks leaderboard (Leaderboard.ranked in SocialStreaks.swift) and the
//  widget, so both rank identically.
//

import Foundation

enum LeaderboardCore {
    /// Ranking order: streak descending, then more prayers marked today, then
    /// name A–Z (case-insensitive), then id ascending as a stable final tie-break.
    static func isAbove(streakA: Int, countA: Int, nameA: String, idA: String,
                        streakB: Int, countB: Int, nameB: String, idB: String) -> Bool {
        if streakA != streakB { return streakA > streakB }
        if countA != countB { return countA > countB }
        switch nameA.localizedCaseInsensitiveCompare(nameB) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return idA < idB
        }
    }
}
