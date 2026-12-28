//
//  MyStreak.swift
//  salattracker
//
//  My streak in plain values and words, shared by the SalatStreaks page and the widgets.
//  No drawing here, so all of it is covered by tests (StreaksLogicTests).
//

import Foundation

/// My streak as the top of the page shows it.
struct MyStreak: Equatable {
    enum Mood: Equatable {
        case lit        // prayed at least once today
        case waiting    // not yet today, but there is a streak to keep
        case ended      // no streak now, but there was one
        case new        // never had one
    }

    var streak: Int
    var today: Set<Prayer>
    /// Whether there ever was a streak, also one that is over.
    var hadStreak: Bool
    /// The rank the page is dressed in.
    var rank: StreakRank

    init(streak: Int, today: Set<Prayer>, hadStreak: Bool = false) {
        self.streak = streak
        self.today = today
        self.hadStreak = hadStreak || streak > 0
        rank = .earned(by: streak)
    }

    init(records: [String: DayRecord], now: Date, calendar: Calendar = .current) {
        self.init(streak: StreakMath.current(records: records, now: now, calendar: calendar),
                  today: records[DayKey.string(for: now)]?.fard ?? [],
                  hadStreak: records.values.contains(where: \.countsForStreak))
    }

    /// The same streak before anything was marked today, for the moment it lights up.
    static func beforeToday(records: [String: DayRecord], now: Date, calendar: Calendar = .current) -> MyStreak {
        var earlier = records
        earlier[DayKey.string(for: now)] = nil
        return MyStreak(records: earlier, now: now, calendar: calendar)
    }

    var mood: Mood {
        if !today.isEmpty { return .lit }
        if streak > 0 { return .waiting }
        return hadStreak ? .ended : .new
    }

    var isLit: Bool { mood == .lit }

    // MARK: The ring

    /// How full the ring is on the way to the next rank. A Legend's ring is always full.
    var ring: Double {
        guard let next = rank.next else { return 1 }
        return min(1, Double(streak) / Double(next.days))
    }

    /// Days still missing for a rank I don't have.
    func daysLeft(to rank: StreakRank) -> Int { max(0, rank.days - streak) }

    // MARK: Words

    /// On top of the ring.
    var goal: String {
        rank.next.map { StreakWords.days($0.days) } ?? "Top rank"
    }

    /// Under the ring, after the rank's name.
    var progress: String {
        guard let next = rank.next else { return StreakWords.days(streak) }
        let left = daysLeft(to: next)
        return left == 0 ? "\(next.name) reached" : "\(StreakWords.number(left)) more to \(next.name)"
    }

    /// The gold label, while nothing is prayed yet today.
    var invitation: String? {
        switch mood {
        case .lit: nil
        case .waiting: "Pray today to make it \(StreakWords.number(streak + 1))"
        case .ended: "Pray today to start again"
        case .new: "Pray today to start your streak"
        }
    }

    /// On the streak widget, above the bar.
    var widgetLine: String {
        switch mood {
        case .lit: rank.next.map { "\(StreakWords.days(daysLeft(to: $0))) to \($0.name)" } ?? "Top rank"
        case .waiting: "Pray to keep it"
        case .ended, .new: "Pray to start"
        }
    }

    /// The badge beside the widget's bar: the next one, or a Legend's own.
    var widgetBadge: StreakRank { rank.next ?? rank }

    /// All of it for VoiceOver.
    var spoken: String {
        let streak = streak == 1 ? "1 day streak" : "\(StreakWords.number(streak)) day streak"
        let state = invitation ?? "Prayed today"
        return "\(streak). \(state). \(rank.name) rank, \(progress)."
    }
}

enum StreakWords {
    /// "1,024"
    static func number(_ value: Int) -> String { value.formatted(.number) }

    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(number(count)) days" }

    /// "3rd"
    static func place(_ place: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: place as NSNumber) ?? "\(place)."
    }

    /// "1:16", or "16 min" when it is less than an hour.
    static func time(until end: Date, from now: Date) -> String {
        let minutes = minutes(until: end, from: now)
        return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func spokenTime(until end: Date, from now: Date) -> String {
        let minutes = minutes(until: end, from: now)
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    private static func minutes(until end: Date, from now: Date) -> Int {
        max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// "Fajr and Dhuhr prayed"
    static func prayed(_ prayed: Set<Prayer>, isFriday: Bool = false) -> String {
        guard !prayed.isEmpty else { return "no prayers yet today" }
        let names = Prayer.allCases.filter(prayed.contains).map { $0.shortDisplayName(friday: isFriday) }
        return "\(names.formatted(.list(type: .and))) prayed"
    }

    /// "583 267"
    static func code(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return "\(code.prefix(3)) \(code.suffix(3))"
    }
}
