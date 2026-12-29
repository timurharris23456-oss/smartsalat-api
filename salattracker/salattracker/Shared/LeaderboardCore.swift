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
    /// Ranking order: streak descending, then more prayers marked today, then the
    /// account's id. Everyone's phone has to come to the same order, so nothing here may
    /// depend on who is looking: my own row is called "You" only on my phone. The server
    /// sorts the same way.
    static func isAbove(streakA: Int, countA: Int, accountA: String,
                        streakB: Int, countB: Int, accountB: String) -> Bool {
        if streakA != streakB { return streakA > streakB }
        if countA != countB { return countA > countB }
        return accountA < accountB
    }
}
