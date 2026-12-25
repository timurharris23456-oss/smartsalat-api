//
//  StreakRank.swift
//  salattracker
//
//  The eight ranks. A rank goes with the streak someone has now: when the streak ends,
//  they are a Starter again. (Place, "1st" or "2nd", is something else: it compares
//  the streaks of friends.) Plain values and no drawing, tested in StreakRankTests.
//

import Foundation

enum StreakRank: Int, CaseIterable, Identifiable, Comparable {
    case starter, bronze, silver, gold, platinum, emerald, diamond, legend

    var id: Int { rawValue }

    /// Days in a row that earn it.
    var days: Int {
        switch self {
        case .starter: 0
        case .bronze: 3
        case .silver: 10
        case .gold: 30
        case .platinum: 60
        case .emerald: 100
        case .diamond: 200
        case .legend: 365
        }
    }

    var name: String {
        switch self {
        case .starter: "Starter"
        case .bronze: "Bronze"
        case .silver: "Silver"
        case .gold: "Gold"
        case .platinum: "Platinum"
        case .emerald: "Emerald"
        case .diamond: "Diamond"
        case .legend: "Legend"
        }
    }

    /// The picture names in the asset catalog. Starter has no badge.
    var flame: String { "flame_\(name.lowercased())" }
    var badge: String? { self == .starter ? nil : "badge_\(name.lowercased())" }

    var next: StreakRank? { StreakRank(rawValue: rawValue + 1) }

    static func earned(by streak: Int) -> StreakRank {
        allCases.last { streak >= $0.days } ?? .starter
    }

    static func < (a: StreakRank, b: StreakRank) -> Bool { a.rawValue < b.rawValue }
}

extension StreakMath {
    /// The first day of the streak that is alive now ("2026-12-01"). Nil without one.
    static func start(records: [String: DayRecord], now: Date, calendar: Calendar = .current) -> String? {
        let streak = current(records: records, now: now, calendar: calendar)
        guard streak > 0 else { return nil }
        // Before the day's first prayer the streak goes up to yesterday.
        let hasToday = records[DayKey.string(for: now)]?.countsForStreak ?? false
        let first = calendar.date(byAdding: .day, value: hasToday ? 1 - streak : -streak, to: calendar.startOfDay(for: now))
        return first.map { DayKey.string(for: $0) }
    }
}

/// What has been shown on this phone already, so each moment plays once. Kept for
/// every account by itself, and also after logging out.
struct StreakMemory {
    let account: String
    var defaults: UserDefaults = .standard

    private var rankKey: String { "streakRankShown_\(account)" }
    private var litKey: String { "streakLitDay_\(account)" }

    /// The last day each rank was seen here ("2026-12-24"), by the rank's number.
    private var seen: [String: String] { defaults.dictionary(forKey: rankKey) as? [String: String] ?? [:] }

    /// Someone was seen with this rank, so also with the ones below it.
    func rankWasSeen(_ rank: StreakRank, on day: String) {
        var days = seen
        for lower in StreakRank.allCases where lower != .starter && lower <= rank { days["\(lower.rawValue)"] = day }
        if days != seen { defaults.set(days, forKey: rankKey) }
    }

    /// The rank to celebrate now, if there is one: once in every streak, and only the
    /// highest for someone who had several before ranks existed. Starter is never
    /// celebrated. `start` is the first day of the streak: a rank seen on or after it was
    /// seen in this same streak, also if a prayer was unmarked and marked again since.
    func rankToCelebrate(streak: Int, since start: String?) -> StreakRank? {
        let rank = StreakRank.earned(by: streak)
        guard rank != .starter, let start else { return nil }
        if let day = seen["\(rank.rawValue)"], day >= start { return nil }
        return rank
    }

    /// The day the flame was last seen lighting up ("2026-12-24").
    func hasLitUp(on day: String) -> Bool { defaults.string(forKey: litKey) == day }
    func litUp(on day: String) { defaults.set(day, forKey: litKey) }
}
