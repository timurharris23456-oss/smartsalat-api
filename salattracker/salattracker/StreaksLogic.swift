//
//  StreaksLogic.swift
//  salattracker
//
//  What the SalatStreaks page says and shows, decided from plain values: the three
//  moods, the ring, the week, who prayed the current prayer and what each row offers.
//  No drawing here, so all of it is covered by tests (StreaksLogicTests).
//

import Foundation

// MARK: - My streak

/// My streak as the top of the page shows it.
struct MyStreak: Equatable {
    enum Mood: Equatable {
        case lit        // prayed at least once today
        case waiting    // not yet today, but there is a streak to keep
        case ended      // no streak now, but there was one
        case new        // never had one
    }

    var streak: Int
    var best: Int
    var today: Set<Prayer>
    /// The rank the page is dressed in.
    var rank: StreakRank

    init(streak: Int, best: Int, today: Set<Prayer>) {
        self.streak = streak
        self.best = max(best, streak)
        self.today = today
        rank = .earned(by: self.best)
    }

    init(records: [String: DayRecord], now: Date, calendar: Calendar = .current) {
        self.init(streak: StreakMath.current(records: records, now: now, calendar: calendar),
                  best: StreakMath.best(records: records),
                  today: records[DayKey.string(for: now)]?.fard ?? [])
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
        return best > 0 ? .ended : .new
    }

    var isLit: Bool { mood == .lit }

    // MARK: The ring

    /// How full the ring is on the way to the next rank. After a loss the new streak
    /// counts toward the next rank I don't have yet. A Legend's ring is always full.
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
        guard let next = rank.next else {
            // With a new streak after a loss, the ring already has that number.
            return streak < best ? "best \(StreakWords.days(best))" : StreakWords.days(streak)
        }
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

    /// "583 267"
    static func code(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return "\(code.prefix(3)) \(code.suffix(3))"
    }
}

// MARK: - Moments

/// What the top of the page plays to catch up with my streak.
enum StreakMoment: Equatable {
    /// The day's first prayer: the flame lights up and the number and the ring move on.
    case lightUp(MyStreak)
    /// Anything else, without ado.
    case change(MyStreak)
    /// The screen for a rank that wasn't shown before.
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
    /// don't know whether they prayed.
    init(_ prayer: Prayer, among entries: [StreakEntry]) {
        let known = entries.filter { !$0.isStreakOnly }
        prayed = known.count { $0.completedToday.contains(prayer) }
        total = known.count
    }

    static func title(_ moment: PrayerMoment, entries: [StreakEntry], isFriday: Bool) -> String {
        guard let prayer = moment.subject else {
            if case .beforeFajr = moment { return "Fajr is next" }
            return "You and your friends"
        }
        let name = prayer.shortDisplayName(friday: isFriday)
        // Alone there is nobody to count.
        guard entries.count > 1 else { return name }
        let count = PrayerCount(prayer, among: entries)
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

// MARK: - A month

/// One month of someone's calendar.
struct PrayerMonth: Equatable {
    enum Mark: Equatable {
        case all, missedOne, missedMore
        case today      // still open, so not judged yet
        case blank      // ahead of us, or before they started
    }

    let year: Int
    let month: Int
    private let calendar: Calendar

    init(containing date: Date, calendar: Calendar = .current) {
        // The records use Gregorian dates, whatever calendar the phone shows.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.firstWeekday = calendar.firstWeekday
        gregorian.locale = calendar.locale
        self.calendar = gregorian
        year = gregorian.component(.year, from: date)
        month = gregorian.component(.month, from: date)
    }

    private var firstDay: Date { calendar.date(from: DateComponents(year: year, month: month, day: 1))! }

    /// "2026-12", as the server asks for it.
    var key: String { String(format: "%04d-%02d", year, month) }
    func key(of day: Int) -> String { String(format: "%@-%02d", key, day) }

    var title: String {
        firstDay.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).year())
    }

    func moved(by months: Int) -> PrayerMonth {
        PrayerMonth(containing: calendar.date(byAdding: .month, value: months, to: firstDay)!, calendar: calendar)
    }

    func date(of day: Int) -> Date { calendar.date(byAdding: .day, value: day - 1, to: firstDay)! }

    var dayCount: Int { calendar.range(of: .day, in: .month, for: firstDay)!.count }

    /// Empty places before the 1st.
    var leadingBlanks: Int { (calendar.component(.weekday, from: firstDay) - calendar.firstWeekday + 7) % 7 }

    var weekdays: [String] {
        let names = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }

    func isBefore(_ other: PrayerMonth) -> Bool { (year, month) < (other.year, other.month) }

    /// `counts` are the prayers of each day that has any. `start` is the first day
    /// they are known to have used the app, if that lies in this month or later:
    /// days before it aren't held against anyone.
    func mark(_ day: Int, counts: [String: Int], start: String?, today: String) -> Mark {
        let key = key(of: day)
        let count = counts[key] ?? 0
        if count >= Prayer.allCases.count { return .all }
        if key == today { return .today }
        if key > today || start.map({ key < $0 }) ?? false { return .blank }
        return count == Prayer.allCases.count - 1 ? .missedOne : .missedMore
    }
}
