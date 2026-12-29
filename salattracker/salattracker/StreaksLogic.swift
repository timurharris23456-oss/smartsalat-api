//
//  StreaksLogic.swift
//  salattracker
//
//  What the SalatStreaks page says and shows, decided from plain values: the three
//  moods, the ring, the week, who prayed the current prayer and what each row offers.
//  No drawing here, so all of it is covered by tests (StreaksLogicTests).
//

import Foundation

// MARK: - Moments

/// What the top of the page plays to catch up with my streak.
enum StreakMoment: Equatable {
    /// The day's first prayer: the flame lights up and the number and the ring move on.
    case lightUp(MyStreak)
    /// Anything else, without ado.
    case change(MyStreak)
    /// The screen for a rank that wasn't shown in this streak yet.
    case newRank(StreakRank)

    /// What the page shows when it opens. A day that was begun on the prayer page (or
    /// by a widget) still has its lighting up to come, so it opens as it was before.
    static func opening(_ current: MyStreak, before: MyStreak, hasLitUp: Bool) -> MyStreak {
        current.isLit && !hasLitUp ? before : current
    }

    /// The way from what is shown to what is true, in the order it is played.
    static func steps(from shown: MyStreak, to current: MyStreak, hasLitUp: Bool,
                      newRank: StreakRank?) -> [StreakMoment] {
        var steps: [StreakMoment] = []
        // A rank earned just now: the ring fills up in the old colours, then the rank's
        // screen, and only after it the page wears the new ones.
        var next = current
        if newRank != nil, shown.rank < current.rank, current.isLit { next.rank = shown.rank }
        if next != shown {
            steps.append(current.isLit && !shown.isLit && !hasLitUp ? .lightUp(next) : .change(next))
        }
        if let newRank { steps.append(.newRank(newRank)) }
        if next != current { steps.append(.change(current)) }
        return steps
    }
}

// MARK: - The week

/// One day in the row from Sunday to Saturday.
struct StreakDay: Equatable, Identifiable {
    enum Flame: Equatable { case lit, dark, none }

    let date: Date
    let isToday: Bool
    let isFuture: Bool
    let prayed: Set<Prayer>

    var id: Date { date }

    /// One prayer a day keeps the streak. A future day has nothing to show yet.
    var flame: Flame {
        if !prayed.isEmpty { return .lit }
        return isFuture ? .none : .dark
    }

    var name: String { isToday ? "Today" : Self.format(date, .abbreviated) }

    var spoken: String {
        let day = isToday ? "Today" : Self.format(date, .wide)
        return isFuture ? "\(day), upcoming" : "\(day), \(prayed.count) of 5 prayed"
    }

    private static func format(_ date: Date, _ style: Date.FormatStyle.Symbol.Weekday) -> String {
        date.formatted(.dateTime.weekday(style))
    }

    static func week(records: [String: DayRecord], now: Date, calendar: Calendar = .current) -> [StreakDay] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let today = gregorian.startOfDay(for: now)
        let sinceSunday = gregorian.component(.weekday, from: today) - 1
        return (0..<7).compactMap { index in
            guard let date = gregorian.date(byAdding: .day, value: index - sinceSunday, to: today) else { return nil }
            return StreakDay(date: date, isToday: index == sinceSunday, isFuture: index > sinceSunday,
                             prayed: records[DayKey.string(for: date)]?.fard ?? [])
        }
    }
}

// MARK: - The current prayer

/// The prayer the friends list is about.
enum PrayerMoment: Equatable {
    case current(Prayer, ends: Date?)
    /// Between sunrise and Dhuhr there is no current prayer. The list is still about
    /// Fajr, but nobody can be nudged for it any more.
    case afterFajr
    /// A new day has begun, and its Fajr is still to come.
    case beforeFajr(Date)
    /// The prayer times aren't known yet.
    case unknown

    init(now: Date, times: [Prayer: Date], sunrise: Date?, tomorrowFajr: Date?) {
        guard let fajr = times[.fajr], let dhuhr = times[.dhuhr], let asr = times[.asr],
              let maghrib = times[.maghrib], let isha = times[.isha] else {
            self = .unknown
            return
        }
        if let prayer = PrayerWindow.current(now: now, fajr: fajr, sunrise: sunrise, dhuhr: dhuhr,
                                             asr: asr, maghrib: maghrib, isha: isha) {
            self = .current(prayer, ends: SkyModel.windowEnd(of: prayer, times: times, sunrise: sunrise,
                                                             tomorrowFajr: tomorrowFajr))
        } else {
            self = now < fajr ? .beforeFajr(fajr) : .afterFajr
        }
    }

    /// The only prayer that can be marked here or nudged for.
    var current: Prayer? {
        if case .current(let prayer, _) = self { prayer } else { nil }
    }

    /// The prayer the checks and the count are about.
    var subject: Prayer? {
        switch self {
        case .current(let prayer, _): prayer
        case .afterFajr: .fajr
        case .beforeFajr, .unknown: nil
        }
    }
}

/// "Maghrib · 4 of 6 prayed", and "ends in 1:16" on the other side.
struct PrayerCount: Equatable {
    let prayed: Int
    let total: Int

    /// Me and my friends. Someone who shares only their streak can't be counted: we
    /// don't know whether they prayed. Nor can someone who is on another day than me:
    /// what they prayed today isn't about this prayer.
    init(_ prayer: Prayer, among entries: [StreakEntry], today: String? = nil) {
        let known = entries.filter { !$0.isStreakOnly && ($0.today == nil || today == nil || $0.today == today) }
        prayed = known.count { $0.completedToday.contains(prayer) }
        total = known.count
    }

    /// Without the count while the list waits for the server and can't say who prayed.
    static func title(_ moment: PrayerMoment, entries: [StreakEntry], isFriday: Bool, today: String? = nil,
                      isWaiting: Bool = false) -> String {
        guard let prayer = moment.subject else {
            if case .beforeFajr = moment { return "Fajr is next" }
            return "You and your friends"
        }
        let name = prayer.shortDisplayName(friday: isFriday)
        // Alone there is nobody to count.
        let count = PrayerCount(prayer, among: entries, today: today)
        guard count.total > 1, !isWaiting else { return name }
        return "\(name) · \(count.prayed) of \(count.total) prayed"
    }

    static func time(_ moment: PrayerMoment, now: Date, spoken: Bool = false) -> String? {
        func words(_ end: Date) -> String {
            spoken ? StreakWords.spokenTime(until: end, from: now) : StreakWords.time(until: end, from: now)
        }
        switch moment {
        case .current(_, let end?): return "ends in \(words(end))"
        case .beforeFajr(let fajr): return "in \(words(fajr))"
        case .current, .afterFajr, .unknown: return nil
        }
    }
}

// MARK: - A row

/// The one thing on the right of a row.
enum RowAction: Equatable {
    case prayed         // the green check
    case mark(Prayer)   // my own row
    case nudge(Prayer)
    case nudged
    case none

    init(for entry: StreakEntry, at moment: PrayerMoment) {
        if let subject = moment.subject, !entry.isStreakOnly, entry.completedToday.contains(subject) {
            self = .prayed
        } else if entry.isYou {
            self = moment.current.map { .mark($0) } ?? .none
        } else {
            self = switch entry.nudgeState(current: moment.current) {
            case .hidden: .none
            case .nudge(let prayer): .nudge(prayer)
            case .nudged: .nudged
            }
        }
    }
}

/// What the list shows besides the rows.
enum StreaksList {
    /// My code helps while there are few friends; later it lives in the Friends sheet.
    static func showsCode(friends: Int) -> Bool { friends < 3 }

    /// With nobody added yet, one kind line as well.
    static func showsInvitation(friends: Int) -> Bool { friends == 0 }
}
