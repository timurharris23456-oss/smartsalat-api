//
//  CalendarLogic.swift
//  salattracker
//
//  What the ring calendar shows, decided from plain values: the days of a month, the
//  five parts of each ring, and the numbers around it. The History page and a friend's
//  sheet use the same. No drawing here, so all of it is covered by tests
//  (CalendarLogicTests).
//

import Foundation

// MARK: - The time

/// Which of today's prayers can be prayed yet.
struct PrayerClock: Equatable {
    /// "2026-12-25"
    let today: String
    /// Today's prayers whose time has come. All of them while the times aren't known.
    let begun: Set<Prayer>
    /// Those that are followed by another one already. A prayer that is still on isn't
    /// missed yet.
    let over: Set<Prayer>
    /// Far in the north yesterday's Isha can still be ahead after midnight.
    private var lateDay = ""
    private var late: Set<Prayer> = []

    /// `times` answers with a day's prayer times, or nothing when they aren't known.
    init(now: Date, calendar: Calendar = .current, times: (Date) -> [Prayer: Date]) {
        today = DayKey.string(for: now)
        let here = times(now)
        begun = Set(Prayer.allCases.filter { here[$0].map { $0 <= now } ?? true })
        over = here.isEmpty ? [] : Self.followed(begun)
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            lateDay = DayKey.string(for: yesterday)
            late = Set(times(yesterday).filter { $0.value > now }.keys)
        }
    }

    /// The same for the SalatStreaks page, which knows only the current prayer.
    init(now: Date, moment: PrayerMoment) {
        today = DayKey.string(for: now)
        begun = Set(Prayer.allCases.filter(moment.hasBegun))
        over = moment == .afterFajr ? [.fajr] : Self.followed(begun)
    }

    private static func followed(_ begun: Set<Prayer>) -> Set<Prayer> {
        Set(zip(Prayer.allCases, Prayer.allCases.dropFirst()).filter { begun.contains($1) }.map { $0.0 })
    }

    func hasCome(_ prayer: Prayer, on day: String) -> Bool {
        if day == today { return begun.contains(prayer) }
        return day < today && !(day == lateDay && late.contains(prayer))
    }

    /// Whether it can only be made up now.
    func isOver(_ prayer: Prayer, on day: String) -> Bool {
        day == today ? over.contains(prayer) : hasCome(prayer, on: day)
    }
}

extension PrayerMoment {
    func hasBegun(_ prayer: Prayer) -> Bool {
        switch self {
        case .current(let current, _):
            let all = Prayer.allCases
            return all.firstIndex(of: prayer)! <= all.firstIndex(of: current)!
        case .afterFajr: return prayer == .fajr
        case .beforeFajr, .unknown: return false
        }
    }
}

// MARK: - A day

/// What is known about the prayers of a day.
enum DayPrayers: Equatable {
    case these(Set<Prayer>)
    /// So many, but not which ones: all that a server from before app 1.4 says about a
    /// friend's past days.
    case some(Int)

    /// None and all five say which ones, too.
    init(count: Int) {
        switch count {
        case ...0: self = .these([])
        case Prayer.allCases.count...: self = .these(Set(Prayer.allCases))
        default: self = .some(count)
        }
    }

    /// A friend's day from the server. The names are used only when there are as many as
    /// it counted, so nothing is ever shown as missed that wasn't.
    init(count: Int, names: [String]?) {
        let prayers = Set((names ?? []).compactMap(Prayer.init(rawValue:)))
        self = prayers.count == count ? .these(prayers) : DayPrayers(count: count)
    }

    var count: Int {
        switch self {
        case .these(let prayers): prayers.count
        case .some(let count): count
        }
    }

    /// Nil when only the number is known.
    var prayed: Set<Prayer>? {
        if case .these(let prayers) = self { prayers } else { nil }
    }
}

/// One day of the calendar.
struct CalendarDay: Equatable, Identifiable {
    enum Face: Equatable {
        /// The green circle of a perfect day.
        case full
        /// Five parts, Fajr first at the top and then clockwise. True is prayed.
        case parts([Bool])
        /// So many of five, without saying which.
        case share(Int)
        /// Only a faint number: the day is still to come.
        case number
    }

    let number: Int
    /// "2026-12-24"
    let key: String
    let date: Date
    let prayers: DayPrayers
    let isToday: Bool
    let isFuture: Bool
    /// Before their first prayer, so not held against anyone.
    let isBeforeStart: Bool
    /// Those it is too late for, in order.
    let missed: [Prayer]

    var id: String { key }
    var isPerfect: Bool { prayers.count == Prayer.allCases.count }

    var face: Face {
        if isFuture { return .number }
        if isPerfect { return .full }
        guard let prayed = prayers.prayed else { return .share(prayers.count) }
        return .parts(Prayer.allCases.map(prayed.contains))
    }

    /// "December 24, 4 of 5 prayed, Isha missed"
    var spoken: String {
        var parts = [date.formatted(.dateTime.month(.wide).day())]
        if isToday { parts.append("today") }
        if isFuture {
            parts.append("upcoming")
        } else if isBeforeStart, prayers.count == 0 {
            parts.append("before the first prayer")
        } else {
            parts.append("\(prayers.count) of 5 prayed")
            if !missed.isEmpty, missed.count < Prayer.allCases.count {
                let isFriday = IslamicDay.isFriday(date, in: .current)
                parts.append("\(missed.map { $0.shortDisplayName(friday: isFriday) }.formatted(.list(type: .and))) missed")
            }
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - A month

/// One month of someone's calendar, in weeks from Sunday to Saturday.
struct PrayerMonth: Equatable, Identifiable {
    let year: Int
    let month: Int
    private let calendar: Calendar

    init(containing date: Date, calendar: Calendar = .current) {
        // The records use Gregorian dates, whatever calendar the phone shows.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.locale = calendar.locale
        self.calendar = gregorian
        year = gregorian.component(.year, from: date)
        month = gregorian.component(.month, from: date)
    }

    /// The month of "2026-12-24", a day of the records.
    init(day: String, calendar: Calendar = .current) {
        self.init(containing: DayKey.date(of: day) ?? Date(), calendar: calendar)
    }

    private var firstDay: Date { calendar.date(from: DateComponents(year: year, month: month, day: 1))! }

    var id: String { key }
    /// "2026-12", as the server asks for it.
    var key: String { String(format: "%04d-%02d", year, month) }
    func key(of day: Int) -> String { String(format: "%@-%02d", key, day) }

    /// "December 2026"
    var title: String { firstDay.formatted(style.month(.wide).year()) }
    /// "December"
    var name: String { firstDay.formatted(style.month(.wide)) }
    private var style: Date.FormatStyle { Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone) }

    func moved(by months: Int) -> PrayerMonth {
        PrayerMonth(containing: calendar.date(byAdding: .month, value: months, to: firstDay)!, calendar: calendar)
    }

    func date(of day: Int) -> Date { calendar.date(byAdding: .day, value: day - 1, to: firstDay)! }

    var dayCount: Int { calendar.range(of: .day, in: .month, for: firstDay)!.count }

    /// Empty places before the 1st.
    var leadingBlanks: Int { calendar.component(.weekday, from: firstDay) - 1 }

    var weeks: Int { (leadingBlanks + dayCount + 6) / 7 }

    /// "Sun" to "Sat"
    var weekdays: [String] { calendar.shortStandaloneWeekdaySymbols }

    func isBefore(_ other: PrayerMonth) -> Bool { (year, month) < (other.year, other.month) }

    /// All months from the one with this day ("2026-07-03") up to this one.
    func since(_ start: String) -> [PrayerMonth] {
        var months = [self]
        while let first = months.first, first.key > start.prefix(7) { months.insert(first.moved(by: -1), at: 0) }
        return months
    }

    /// `start` is the day of their first prayer.
    func days(start: String, clock: PrayerClock, prayers: (String) -> DayPrayers) -> [CalendarDay] {
        (1...dayCount).map { number in
            let key = key(of: number)
            let prayers = prayers(key)
            let missed = prayers.prayed.map { prayed in
                Prayer.allCases.filter { !prayed.contains($0) && clock.isOver($0, on: key) }
            }
            return CalendarDay(number: number, key: key, date: date(of: number), prayers: prayers,
                               isToday: key == clock.today, isFuture: key > clock.today,
                               isBeforeStart: key < start, missed: missed ?? [])
        }
    }
}

// MARK: - The numbers

/// What a month adds up to. Days before the first prayer and prayers whose time hasn't
/// come don't count.
struct MonthNumbers: Equatable {
    var prayed = 0
    var possible = 0
    var perfectDays = 0
    /// Days with at least one prayer to count.
    var days = 0
    /// Each prayer by itself. One that is still on counts only once it is prayed.
    var each: [Prayer: Share] = [:]

    struct Share: Equatable {
        var prayed = 0
        var of = 0
        var missed: Int { of - prayed }
    }

    init(_ month: PrayerMonth, records: [String: DayRecord], clock: PrayerClock) {
        let start = records.firstPrayerDay ?? clock.today
        for key in (1...month.dayCount).map(month.key(of:)) where key >= start && key <= clock.today {
            let done = records[key]?.fard ?? []
            let due = Prayer.allCases.filter { done.contains($0) || clock.hasCome($0, on: key) }
            prayed += done.count
            possible += due.count
            if !due.isEmpty { days += 1 }
            if done.count == Prayer.allCases.count { perfectDays += 1 }
            for prayer in due where done.contains(prayer) || clock.isOver(prayer, on: key) {
                each[prayer, default: Share()].of += 1
                if done.contains(prayer) { each[prayer, default: Share()].prayed += 1 }
            }
        }
    }
}

/// The last card of the History page.
enum MonthNote: Equatable {
    case hardest(Prayer, MonthNumbers.Share)
    case allPrayed

    static let fewestDays = 7

    /// Nil in the first days, and when no single prayer was missed the most.
    init?(_ numbers: MonthNumbers) {
        guard numbers.days >= Self.fewestDays else { return nil }
        let most = numbers.each.values.map(\.missed).max() ?? 0
        if most == 0 { self = .allPrayed; return }
        let hardest = numbers.each.filter { $0.value.missed == most }
        guard hardest.count == 1, let (prayer, share) = hardest.first else { return nil }
        self = .hardest(prayer, share)
    }
}

extension [String: DayRecord] {
    /// The day of the first prayer ever marked.
    var firstPrayerDay: String? { lazy.filter(\.value.countsForStreak).map(\.key).min() }
}
