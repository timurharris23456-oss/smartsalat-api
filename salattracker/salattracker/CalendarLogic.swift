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

    /// A friend's day where the clock shows another time than here. Which of their prayers
    /// have come isn't known, so nothing is called missed or upcoming.
    init(theirToday: String) {
        today = theirToday
        begun = Set(Prayer.allCases)
        over = []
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
    /// So many, but not which ones: all that a server from before app 1.5 says about a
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
    /// "this month", "in November" or "in November 2025"
    func spoken(from now: PrayerMonth) -> String {
        if self == now { return "this month" }
        return "in \(year == now.year ? name : title)"
    }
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
    /// Each prayer by itself.
    var each: [Prayer: Share] = [:]
    /// Those that were missed at least once. One that is still on isn't missed yet.
    var missed: Set<Prayer> = []

    struct Share: Equatable {
        var prayed = 0
        var of = 0

        /// Compared as fractions, so that the same percent is exactly the same.
        func isLess(than other: Share) -> Bool { prayed * other.of < other.prayed * of }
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
            for prayer in due {
                each[prayer, default: Share()].of += 1
                if done.contains(prayer) {
                    each[prayer, default: Share()].prayed += 1
                } else if clock.isOver(prayer, on: key) {
                    missed.insert(prayer)
                }
            }
        }
    }
}

/// The last card of the History page: the prayer with the lowest percent prayed. It
/// always has something to say.
enum MonthNote: Equatable {
    /// Too few days to tell.
    case soon
    case allPrayed
    case hardest(Prayer, MonthNumbers.Share)
    /// Two with exactly the same percent, in the order of the day.
    case twoHardest(Prayer, MonthNumbers.Share, Prayer, MonthNumbers.Share)
    /// Three or more with the same percent, and the whole month.
    case even(MonthNumbers.Share)

    static let fewestDays = 3

    init(_ numbers: MonthNumbers) {
        guard numbers.days >= Self.fewestDays else { self = .soon; return }
        // One that was never missed isn't hard, even if today's is still to be prayed.
        let shares = Prayer.allCases.filter(numbers.missed.contains).map { ($0, numbers.each[$0]!) }
        let hardest = shares.filter { one in !shares.contains { $0.1.isLess(than: one.1) } }
        switch hardest.count {
        case 0: self = .allPrayed
        case 1: self = .hardest(hardest[0].0, hardest[0].1)
        case 2: self = .twoHardest(hardest[0].0, hardest[0].1, hardest[1].0, hardest[1].1)
        default: self = .even(.init(prayed: numbers.prayed, of: numbers.possible))
        }
    }

    /// `when` is "this month" or "in November".
    func title(_ when: String) -> String {
        switch self {
        case .soon: "Your hardest prayer will show here"
        case .allPrayed: "MashaAllah, you prayed them all \(when)"
        case .hardest(let prayer, _): "\(prayer.name) is your hardest one"
        case .twoHardest(let first, _, let second, _): "\(first.name) and \(second.name) are your hardest ones"
        case .even: "Your prayers are all about even"
        }
    }

    func detail(_ when: String) -> String? {
        switch self {
        case .soon: return "Check back after a few days of praying"
        case .allPrayed: return nil
        case .hardest(_, let share), .even(let share):
            return "You prayed \(share.prayed) of \(share.of) \(when)"
        case .twoHardest(_, let first, _, let second):
            if first == second { return "You prayed \(first.prayed) of \(first.of) each \(when)" }
            // None of either, and one of them came once less: "each" would be wrong.
            return "You prayed \(first.prayed + second.prayed) of \(first.of + second.of) \(when)"
        }
    }
}

extension [String: DayRecord] {
    /// The day of the first prayer ever marked.
    var firstPrayerDay: String? { lazy.filter(\.value.countsForStreak).map(\.key).min() }
}

// MARK: - A friend's own day

extension StreakEntry {
    /// The day that is today for this friend, which can be another one than mine. The
    /// server says it. From one before 1.5 only the dates in their calendar are certain:
    /// a day that hasn't begun here has begun there, or what they prayed today is what
    /// they prayed on my day before.
    func theirToday(mine: String, known: [String: DayPrayers]) -> String {
        if let today { return today }
        guard !isYou, let day = DayKey.date(of: mine) else { return mine }
        func near(_ days: Int) -> String {
            Calendar(identifier: .gregorian).date(byAdding: .day, value: days, to: day)
                .map { DayKey.string(for: $0) } ?? mine
        }
        if let next = known[near(1)], next.count > 0 { return near(1) }
        func isToday(_ key: String) -> Bool {
            guard let day = known[key], !completedToday.isEmpty else { return false }
            return day.prayed.map { $0 == completedToday } ?? (day.count == completedCount)
        }
        return !isToday(mine) && isToday(near(-1)) ? near(-1) : mine
    }

    /// What they prayed on a day of their calendar. The list of friends knows today best,
    /// unless an older server looked at another day and says nothing.
    func prayers(on key: String, today: String, known: [String: DayPrayers]) -> DayPrayers {
        let saved = known[key] ?? .these([])
        guard key == today, self.today != nil || !completedToday.isEmpty else { return saved }
        return .these(completedToday)
    }
}
