//
//  StreakRank.swift
//  salattracker
//
//  The eight ranks. A rank comes from the best streak someone ever had, so it stays
//  when a streak ends. (Place, "1st" or "2nd", is something else: it comes from the
//  streak now.) Plain values and no drawing, tested in StreakRankTests.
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

    static func earned(by best: Int) -> StreakRank {
        allCases.last { best >= $0.days } ?? .starter
    }

    static func < (a: StreakRank, b: StreakRank) -> Bool { a.rawValue < b.rawValue }
}

extension StreakMath {
    /// The longest run of days in a row with at least one fard prayer, ever. The
    /// server works it out the same way for friends (best_streak_from_records).
    static func best(records: [String: DayRecord]) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!   // no day of 23 or 25 hours
        var best = 0, run = 0
        var previous: Int?
        let days = records.filter(\.value.countsForStreak).keys
            .compactMap { dayNumber($0, calendar) }.sorted()
        for day in days {
            run = previous == day - 1 ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return best
    }

    /// Counts days, so that days in a row are numbers in a row.
    private static func dayNumber(_ key: String, _ calendar: Calendar) -> Int? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let day = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard day.isValidDate(in: calendar), let date = calendar.date(from: day) else { return nil }
        return Int((date.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
    }
}

/// What has been shown on this phone already, so each moment plays once. Kept for
/// every account by itself, and also after logging out.
struct StreakMemory {
    let account: String
    var defaults: UserDefaults = .standard

    private var rankKey: String { "streakRankShown_\(account)" }
    private var litKey: String { "streakLitDay_\(account)" }

    /// The highest rank whose screen was shown. Nil if there never was one.
    var shownRank: StreakRank? {
        (defaults.object(forKey: rankKey) as? Int).flatMap(StreakRank.init(rawValue:))
    }

    func rankWasShown(_ rank: StreakRank) {
        defaults.set(max(rank, shownRank ?? rank).rawValue, forKey: rankKey)
    }

    /// The rank to celebrate now, if there is one: only the highest, also for someone
    /// who earned several before ranks existed. Starter is never celebrated, and
    /// neither is a rank that was shown before.
    func rankToCelebrate(best: Int) -> StreakRank? {
        let rank = StreakRank.earned(by: best)
        return rank > (shownRank ?? .starter) ? rank : nil
    }

    /// The day the flame was last seen lighting up ("2026-12-24").
    func hasLitUp(on day: String) -> Bool { defaults.string(forKey: litKey) == day }
    func litUp(on day: String) { defaults.set(day, forKey: litKey) }
}
