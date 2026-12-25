//
//  CalendarLogicTests.swift
//  salattrackerTests
//
//  The ring calendar of the History page and a friend's sheet: what each ring shows, how
//  the days lie in the month, the numbers around them, and marking a prayer of an old day.
//

import XCTest
@testable import salattracker

@MainActor
final class CalendarLogicTests: XCTestCase {
    private let all = Set(Prayer.allCases)

    /// "2026-12-24", at an hour of that day.
    private func at(_ day: String, _ hour: Int = 13, _ minute: Int = 24) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: DayKey.date(of: day)!)!
    }

    private func times(of day: Date) -> [Prayer: Date] {
        func at(_ hour: Int, _ minute: Int) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        return [.fajr: at(6, 0), .dhuhr: at(12, 10), .asr: at(14, 35), .maghrib: at(16, 55), .isha: at(18, 15)]
    }

    private func clock(_ now: Date) -> PrayerClock { PrayerClock(now: now) { self.times(of: $0) } }

    /// December 25, 2026, 1:24 PM: Dhuhr is on.
    private var christmas: PrayerClock { clock(at("2026-12-25")) }

    private func day(_ key: String, _ prayers: DayPrayers, start: String = "2026-11-01", now: PrayerClock? = nil) -> CalendarDay {
        PrayerMonth(day: key).days(start: start, clock: now ?? christmas) { $0 == key ? prayers : .these([]) }
            .first { $0.key == key }!
    }

    /// All five on each of these days but for the exceptions.
    private func december(_ days: ClosedRange<Int>, _ exceptions: [Int: Set<Prayer>] = [:]) -> [String: DayRecord] {
        var records: [String: DayRecord] = [:]
        for day in days { records[String(format: "2026-12-%02d", day)] = DayRecord(fard: exceptions[day] ?? all) }
        return records
    }

    // MARK: Rings

    func testEveryPartOfTheRingIsAlwaysTheSamePrayer() {
        // All 32 mixes of five prayers.
        for mix in 0..<32 {
            let prayed = Set(Prayer.allCases.enumerated().filter { mix & (1 << $0.offset) != 0 }.map(\.element))
            let face = day("2026-12-10", .these(prayed)).face
            if prayed == all {
                XCTAssertEqual(face, .full)
            } else {
                XCTAssertEqual(face, .parts([.fajr, .dhuhr, .asr, .maghrib, .isha].map(prayed.contains)), "mix \(mix)")
            }
        }
        XCTAssertEqual(Prayer.allCases, [.fajr, .dhuhr, .asr, .maghrib, .isha], "Fajr is at the top, the rest clockwise")
    }

    func testAPerfectDayIsAFullCircleAndAnEmptyOneAnEmptyRing() {
        XCTAssertEqual(day("2026-12-10", .these(all)).face, .full)
        XCTAssertTrue(day("2026-12-10", .these(all)).isPerfect)
        XCTAssertEqual(day("2026-12-10", .these([])).face, .parts([false, false, false, false, false]))
        XCTAssertFalse(day("2026-12-10", .these([])).isPerfect)
    }

    func testTodayAndFutureDays() {
        let today = day("2026-12-25", .these([.fajr, .dhuhr]))
        XCTAssertTrue(today.isToday)
        XCTAssertFalse(today.isFuture)
        XCTAssertEqual(today.face, .parts([true, true, false, false, false]))
        XCTAssertEqual(day("2026-12-25", .these(all)).face, .full, "also today")
        let tomorrow = day("2026-12-26", .these([]))
        XCTAssertFalse(tomorrow.isToday)
        XCTAssertTrue(tomorrow.isFuture)
        XCTAssertEqual(tomorrow.face, .number)
        XCTAssertEqual(PrayerMonth(day: "2026-12-25").days(start: "", clock: christmas) { _ in .these([]) }.filter(\.isToday).count, 1)
    }

    func testDaysBeforeTheFirstPrayer() {
        XCTAssertTrue(day("2026-12-13", .these([]), start: "2026-12-14").isBeforeStart)
        XCTAssertFalse(day("2026-12-14", .these([]), start: "2026-12-14").isBeforeStart)
    }

    // MARK: A friend's days

    func testAFriendsPastDayNeverSaysMoreThanIsKnown() {
        XCTAssertEqual(DayPrayers(count: 0), .these([]))
        XCTAssertEqual(DayPrayers(count: 5), .these(all))
        for count in 1...4 {
            XCTAssertEqual(DayPrayers(count: count), .some(count))
            XCTAssertNil(DayPrayers(count: count).prayed, "which ones isn't known")
            let day = day("2026-12-10", DayPrayers(count: count))
            XCTAssertEqual(day.face, .share(count))
            XCTAssertEqual(day.missed, [], "nobody is told a prayer was missed that may not have been")
            XCTAssertEqual(day.spoken, "December 10, \(count) of 5 prayed")
        }
    }

    func testAFriendsPastDayShowsWhichPrayersOnceTheServerSaysThem() {
        // All 32 mixes, as the server writes them.
        for mix in 0..<32 {
            let prayed = Prayer.allCases.enumerated().filter { mix & (1 << $0.offset) != 0 }.map(\.element)
            let prayers = DayPrayers(count: prayed.count, names: prayed.map(\.rawValue))
            XCTAssertEqual(prayers, .these(Set(prayed)), "mix \(mix)")
        }
        let day = day("2026-12-10", DayPrayers(count: 3, names: ["fajr", "asr", "isha"]))
        XCTAssertEqual(day.face, .parts([true, false, true, false, true]))
        XCTAssertEqual(day.missed, [.dhuhr, .maghrib])
        XCTAssertEqual(day.spoken, "December 10, 3 of 5 prayed, Dhuhr and Maghrib missed")
    }

    func testNamesThatDontFitTheCountAreNotUsed() {
        XCTAssertEqual(DayPrayers(count: 4, names: nil), .some(4), "an older server")
        XCTAssertEqual(DayPrayers(count: 3, names: ["fajr", "asr"]), .some(3))
        XCTAssertEqual(DayPrayers(count: 2, names: ["fajr", "tahajjud"]), .some(2))
        XCTAssertEqual(DayPrayers(count: 2, names: ["fajr", "fajr"]), .some(2))
        XCTAssertEqual(DayPrayers(count: 1, names: []), .some(1))
        XCTAssertEqual(DayPrayers(count: 5, names: nil), .these(all))
        XCTAssertEqual(DayPrayers(count: 0, names: nil), .these([]))
    }

    func testAnswersOfOldAndNewServersInOldAndNewApps() throws {
        /// As in app 1.1 to 1.3.
        struct OldFriendCalendar: Codable {
            let username: String
            let month: String
            let days: [String: Int]
            let total: Int
        }
        let old = Data(#"{"username": "yusuf", "month": "2026-12", "days": {"2026-12-03": 2}, "total": 2}"#.utf8)
        let new = Data(#"{"username": "yusuf", "month": "2026-12", "days": {"2026-12-03": 2}, "total": 2, "prayers": {"2026-12-03": ["fajr", "isha"]}}"#.utf8)
        for answer in [old, new] {
            XCTAssertEqual(try JSONDecoder().decode(OldFriendCalendar.self, from: answer).days, ["2026-12-03": 2])
            XCTAssertEqual(try JSONDecoder().decode(APIClient.FriendCalendar.self, from: answer).days, ["2026-12-03": 2])
        }
        XCTAssertNil(try JSONDecoder().decode(APIClient.FriendCalendar.self, from: old).prayers)
        XCTAssertEqual(try JSONDecoder().decode(APIClient.FriendCalendar.self, from: new).prayers, ["2026-12-03": ["fajr", "isha"]])
    }

    // MARK: VoiceOver

    func testWhatVoiceOverSays() {
        XCTAssertEqual(day("2026-12-24", .these(all.subtracting([.isha]))).spoken, "December 24, 4 of 5 prayed, Isha missed")
        XCTAssertEqual(day("2026-12-10", .these([.asr, .maghrib, .isha])).spoken, "December 10, 3 of 5 prayed, Fajr and Dhuhr missed")
        XCTAssertEqual(day("2026-12-11", .these([.fajr])).spoken, "December 11, 1 of 5 prayed, Jumu'ah, Asr, Maghrib, and Isha missed")
        XCTAssertEqual(day("2026-12-10", .these(all)).spoken, "December 10, 5 of 5 prayed")
        XCTAssertEqual(day("2026-12-10", .these([])).spoken, "December 10, 0 of 5 prayed")
        XCTAssertEqual(day("2026-12-25", .these([])).spoken, "December 25, today, 0 of 5 prayed, Fajr missed", "Dhuhr is still on")
        XCTAssertEqual(day("2026-12-26", .these([])).spoken, "December 26, upcoming")
        XCTAssertEqual(day("2026-12-02", .these([]), start: "2026-12-14").spoken, "December 2, before the first prayer")
    }

    // MARK: Months

    func testMonthsCanStartOnAnyWeekday() {
        // 2026-27: the 1st of these months falls on a Sunday, Monday, and so on.
        let first = ["2026-11", "2027-02", "2026-12", "2026-07", "2026-10", "2026-05", "2026-08"]
        for (weekday, key) in first.enumerated() {
            let month = PrayerMonth(day: key + "-15")
            XCTAssertEqual(month.key, key)
            XCTAssertEqual(month.leadingBlanks, weekday, key)
        }
        XCTAssertEqual(PrayerMonth(day: "2026-08-15").weeks, 6, "31 days from a Saturday on")
        XCTAssertEqual(PrayerMonth(day: "2026-12-15").weeks, 5)
        XCTAssertEqual(PrayerMonth(day: "2015-02-15").weeks, 4, "28 days from a Sunday on")
    }

    func testWeeksGoFromSundayToSaturdayEverywhere() {
        var german = Calendar(identifier: .gregorian)
        german.firstWeekday = 2
        german.locale = Locale(identifier: "de_DE")
        XCTAssertEqual(PrayerMonth(day: "2026-12-15", calendar: german).leadingBlanks, 2, "December 1, 2026 is a Tuesday")
        XCTAssertEqual(PrayerMonth(day: "2026-12-15").weekdays, ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
        // Records always have Gregorian dates.
        XCTAssertEqual(PrayerMonth(containing: at("2026-12-15"), calendar: Calendar(identifier: .islamicUmmAlQura)).key, "2026-12")
    }

    func testLeapYears() {
        XCTAssertEqual(["2027", "2028", "2100", "2000"].map { PrayerMonth(day: "\($0)-02-10").dayCount }, [28, 29, 28, 29])
        let days = PrayerMonth(day: "2028-02-10").days(start: "", clock: clock(at("2028-02-29"))) { _ in .these([]) }
        XCTAssertEqual(days.last?.key, "2028-02-29")
        XCTAssertTrue(days.last!.isToday)
        XCTAssertEqual(PrayerMonth(day: "2028-02-29").moved(by: 1).key, "2028-03")
        XCTAssertEqual(PrayerMonth(day: "2028-02-29").moved(by: 12).dayCount, 28)
    }

    func testGoingFromMonthToMonth() {
        let month = PrayerMonth(day: "2026-12-25")
        XCTAssertEqual(month.moved(by: 1).key, "2027-01")
        XCTAssertEqual(month.moved(by: -10).key, "2026-02")
        XCTAssertTrue(month.moved(by: -1).isBefore(month))
        XCTAssertFalse(month.isBefore(month))
        XCTAssertEqual(month.title, "December 2026")
        // Never past this month, and back to the first prayer's.
        XCTAssertEqual(month.since("2026-10-30").map(\.key), ["2026-10", "2026-11", "2026-12"])
        XCTAssertEqual(month.since("2026-12-25").map(\.key), ["2026-12"])
        XCTAssertEqual(month.since("2025-12-01").count, 13)
    }

    func testEveryDayHasItsOwnKeyInAllTimeZones() {
        for zone in ["America/New_York", "Asia/Tokyo", "Africa/Cairo", "America/Sao_Paulo", "Pacific/Apia"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            for key in ["2026-03", "2026-04", "2026-10", "2026-11"] {
                let month = PrayerMonth(containing: calendar.date(from: DateComponents(year: 2026, month: Int(key.suffix(2)), day: 9))!,
                                        calendar: calendar)
                XCTAssertEqual(month.key, key)
                XCTAssertEqual((1...month.dayCount).map { calendar.component(.day, from: month.date(of: $0)) }, Array(1...month.dayCount), zone)
            }
        }
    }

    // MARK: The three boxes

    /// The month as drawn in the design.
    private var drawn: [String: DayRecord] {
        let first = { (count: Int) in Set(Prayer.allCases.prefix(count)) }
        return december(1...25, [3: first(4), 5: [], 8: first(4), 11: first(3), 14: first(4), 18: first(3),
                                 21: first(3), 24: first(4), 25: first(2)])
    }

    func testTheBoxesOfTheDesign() {
        let numbers = MonthNumbers(PrayerMonth(day: "2026-12-25"), records: drawn, clock: christmas)
        XCTAssertEqual(numbers.prayed, 107)
        XCTAssertEqual(numbers.possible, 122, "24 days, and today's Fajr and Dhuhr")
        XCTAssertEqual(numbers.perfectDays, 16)
        XCTAssertEqual(StreakMath.current(records: drawn, now: at("2026-12-25")), 20)
    }

    func testOnlyPrayersWhoseTimeHasComeCount() {
        let records = december(24...24)
        func possible(_ hour: Int, _ minute: Int) -> Int {
            MonthNumbers(PrayerMonth(day: "2026-12-25"), records: records, clock: clock(at("2026-12-25", hour, minute))).possible
        }
        XCTAssertEqual(possible(5, 59), 5)
        XCTAssertEqual(possible(6, 0), 6)
        XCTAssertEqual(possible(14, 34), 7)
        XCTAssertEqual(possible(23, 0), 10)
        // One that was marked early counts on both sides: never "11/10".
        let early = records.merging(["2026-12-25": DayRecord(fard: [.isha])]) { $1 }
        let numbers = MonthNumbers(PrayerMonth(day: "2026-12-25"), records: early, clock: clock(at("2026-12-25", 7)))
        XCTAssertEqual([numbers.prayed, numbers.possible], [6, 7])
    }

    func testDaysBeforeTheFirstPrayerDontCount() {
        let numbers = MonthNumbers(PrayerMonth(day: "2026-12-25"), records: december(20...24), clock: christmas)
        XCTAssertEqual([numbers.prayed, numbers.possible, numbers.perfectDays], [25, 27, 5])
        // A mark that was taken away again leaves an empty record behind.
        var records = december(20...24)
        records["2026-12-02"] = DayRecord()
        XCTAssertEqual(MonthNumbers(PrayerMonth(day: "2026-12-25"), records: records, clock: christmas), numbers)
    }

    func testPastMonthsCountInFullAndNewPeopleHaveNothingYet() {
        var records = december(1...25)
        records["2026-11-10"] = DayRecord(fard: [.fajr])
        let november = MonthNumbers(PrayerMonth(day: "2026-11-10"), records: records, clock: christmas)
        XCTAssertEqual([november.prayed, november.possible, november.perfectDays, november.days], [1, 21 * 5, 0, 21])
        let new = MonthNumbers(PrayerMonth(day: "2026-12-25"), records: [:], clock: christmas)
        XCTAssertEqual([new.prayed, new.possible, new.perfectDays], [0, 2, 0])
        XCTAssertEqual(MonthNote(new), .soon)
    }

    func testAPrayerThatComesAfterMidnightIsntDueTheEveningBefore() {
        // Summer in the far north: Isha at 0:30.
        let clock = PrayerClock(now: at("2026-06-20", 0, 10)) { day in
            var times = self.times(of: day)
            times[.isha] = self.times(of: day)[.isha]!.addingTimeInterval(6.25 * 3600)
            return times
        }
        XCTAssertFalse(clock.hasCome(.isha, on: "2026-06-19"))
        XCTAssertFalse(clock.isOver(.isha, on: "2026-06-19"))
        XCTAssertTrue(clock.hasCome(.maghrib, on: "2026-06-19"))
        XCTAssertTrue(clock.hasCome(.isha, on: "2026-06-18"))
        XCTAssertFalse(clock.hasCome(.fajr, on: "2026-06-20"))
        XCTAssertFalse(clock.hasCome(.fajr, on: "2026-06-21"))
    }

    // MARK: The hardest prayer

    private func numbers(_ records: [String: DayRecord], _ clock: PrayerClock? = nil, month: String = "2026-12-25") -> MonthNumbers {
        MonthNumbers(PrayerMonth(day: month), records: records, clock: clock ?? christmas)
    }

    private func note(_ records: [String: DayRecord], _ clock: PrayerClock? = nil) -> MonthNote { MonthNote(numbers(records, clock)) }

    /// Both lines of the card, as they are shown.
    private func words(_ records: [String: DayRecord], _ clock: PrayerClock? = nil, month: String = "2026-12-25") -> [String] {
        let now = clock ?? christmas, note = MonthNote(numbers(records, now, month: month))
        let when = PrayerMonth(day: month).spoken(from: PrayerMonth(day: now.today))
        return [note.title(when), note.detail(when)].compactMap { $0 }
    }

    /// December 1 to 25, with so many of each prayer, on its first days.
    private func december(prayed: [Prayer: Int]) -> [String: DayRecord] {
        december(1...25, Dictionary(uniqueKeysWithValues: (1...25).map { day in
            (day, all.filter { day <= prayed[$0]! })
        }))
    }

    private var evening: PrayerClock { clock(at("2026-12-25", 21, 30)) }

    func testTheLowestPercentIsTheHardest() {
        // Asr is on, Isha hasn't come: 20 missed of both Fajr and Isha, but 5 of 25 is more than 4 of 24.
        let records = december(prayed: [.fajr: 5, .dhuhr: 9, .asr: 9, .maghrib: 7, .isha: 4])
        let asr = clock(at("2026-12-25", 14, 50))
        XCTAssertEqual(note(records, asr), .hardest(.isha, .init(prayed: 4, of: 24)))
        XCTAssertEqual(words(records, asr), ["Isha is your hardest one", "You prayed 4 of 24 this month"])
        XCTAssertEqual([numbers(records, asr).prayed, numbers(records, asr).possible], [34, 123])
        // More missed, but a higher percent: 18 of 25 and 17 of 24.
        XCTAssertEqual(words(december(prayed: [.fajr: 18, .dhuhr: 25, .asr: 24, .maghrib: 24, .isha: 17])),
                       ["Isha is your hardest one", "You prayed 17 of 24 this month"])
    }

    func testEveryPrayerCanBeTheHardest() {
        for prayer in Prayer.allCases {
            var prayed = Dictionary(uniqueKeysWithValues: Prayer.allCases.map { ($0, 20) })
            prayed[prayer] = 18
            XCTAssertEqual(words(december(prayed: prayed), evening),
                           ["\(prayer.name) is your hardest one", "You prayed 18 of 25 this month"])
        }
        // The design's rings: Isha, whatever its words say.
        XCTAssertEqual(note(drawn), .hardest(.isha, .init(prayed: 16, of: 24)))
    }

    func testOnlyPrayersThatHaveComeCountForTheHardest() {
        let records = december(1...24, [4: all.subtracting([.asr])])
        func asr(_ hour: Int, _ minute: Int) -> MonthNote { note(records, clock(at("2026-12-25", hour, minute))) }
        XCTAssertEqual(asr(5, 0), .hardest(.asr, .init(prayed: 23, of: 24)))
        // Fajr is on and not missed yet, so it isn't called hard. Later it is: 24 of 25, still more than 23 of 24.
        XCTAssertEqual(asr(7, 0), .hardest(.asr, .init(prayed: 23, of: 24)))
        XCTAssertEqual(asr(13, 0), .hardest(.asr, .init(prayed: 23, of: 24)))
        XCTAssertEqual(asr(15, 0), .hardest(.asr, .init(prayed: 23, of: 25)), "from its time on it counts")
    }

    func testTwoWithTheSamePercent() {
        let records = december(prayed: [.fajr: 5, .dhuhr: 9, .asr: 9, .maghrib: 7, .isha: 5])
        XCTAssertEqual(words(records, evening), ["Fajr and Isha are your hardest ones", "You prayed 5 of 25 each this month"])
        // In the order of the day, whichever two they are.
        XCTAssertEqual(words(december(prayed: [.fajr: 20, .dhuhr: 11, .asr: 19, .maghrib: 11, .isha: 12]), evening),
                       ["Dhuhr and Maghrib are your hardest ones", "You prayed 11 of 25 each this month"])
        // Nearly the same isn't the same.
        XCTAssertEqual(note(december(prayed: [.fajr: 24, .dhuhr: 25, .asr: 24, .maghrib: 24, .isha: 23])),
                       .hardest(.isha, .init(prayed: 23, of: 24)))
    }

    /// None of either is the same percent, but one of them has come once less.
    func testTwoThatWereNeverPrayed() {
        let records = december(prayed: [.fajr: 0, .dhuhr: 9, .asr: 9, .maghrib: 7, .isha: 0])
        XCTAssertEqual(words(records), ["Fajr and Isha are your hardest ones", "You prayed 0 of 49 this month"])
        XCTAssertEqual(words(records, evening), ["Fajr and Isha are your hardest ones", "You prayed 0 of 25 each this month"])
    }

    func testThreeOrMoreWithTheSamePercent() {
        let title = "Your prayers are all about even"
        XCTAssertEqual(words(december(prayed: [.fajr: 6, .dhuhr: 6, .asr: 6, .maghrib: 7, .isha: 9]), evening),
                       [title, "You prayed 34 of 125 this month"])
        XCTAssertEqual(words(december(prayed: [.fajr: 6, .dhuhr: 6, .asr: 6, .maghrib: 6, .isha: 9]), evening),
                       [title, "You prayed 33 of 125 this month"])
        XCTAssertEqual(words(december(prayed: [.fajr: 6, .dhuhr: 6, .asr: 6, .maghrib: 6, .isha: 6]), evening),
                       [title, "You prayed 30 of 125 this month"])
        // The same numbers as in the first box, also in the middle of the day.
        let days = december(1...25, [3: [], 7: [], 25: [.fajr, .dhuhr]]), noon = numbers(days)
        XCTAssertEqual(words(days), ["Your prayers are all about even", "You prayed \(noon.prayed) of \(noon.possible) this month"])
        XCTAssertEqual([noon.prayed, noon.possible], [112, 122])
    }

    func testNothingMissed() {
        let words = ["MashaAllah, you prayed them all this month"]
        XCTAssertEqual(self.words(december(1...25)), words)
        // Dhuhr is still on, and Asr hasn't come: neither is missed.
        XCTAssertEqual(self.words(december(1...25, [25: [.fajr]])), words)
        XCTAssertEqual(note(december(1...25, [25: [.dhuhr]])), .hardest(.fajr, .init(prayed: 24, of: 25)))
    }

    func testTheFirstDays() {
        let words = ["Your hardest prayer will show here", "Check back after a few days of praying"]
        XCTAssertEqual(self.words([:]), words, "never prayed")
        XCTAssertEqual(self.words(december(25...25)), words)
        XCTAssertEqual(self.words(december(24...25)), words, "also with nothing missed")
        XCTAssertEqual(self.words(december(24...25, [24: [.asr]])), words)
        // The third day, from its Fajr on.
        let missed = december(23...24, [23: all.subtracting([.asr])])
        XCTAssertEqual(self.words(missed, clock(at("2026-12-25", 5))), words)
        XCTAssertEqual(self.words(missed, clock(at("2026-12-25", 6, 1))), ["Asr is your hardest one", "You prayed 1 of 2 this month"])
        XCTAssertEqual(self.words(december(23...25)), ["MashaAllah, you prayed them all this month"])
        // A new month starts again.
        XCTAssertEqual(self.words(december(1...25), clock(at("2027-01-02")), month: "2027-01-02"), words)
    }

    func testPastMonths() {
        var records = december(1...25)
        for day in 1...30 { records[String(format: "2026-11-%02d", day)] = DayRecord(fard: all.filter { day <= ($0 == .fajr ? 12 : 20) }) }
        let november = "2026-11-10"
        XCTAssertEqual(words(records, month: november), ["Fajr is your hardest one", "You prayed 12 of 30 in November"])
        XCTAssertEqual(words(records), ["MashaAllah, you prayed them all this month"], "December has its own numbers")
        for day in 1...30 { records[String(format: "2026-11-%02d", day)]!.fard = all.filter { day <= ([.fajr, .isha].contains($0) ? 12 : 20) } }
        XCTAssertEqual(words(records, month: november), ["Fajr and Isha are your hardest ones", "You prayed 12 of 30 each in November"])
        for day in 1...30 { records[String(format: "2026-11-%02d", day)]!.fard = day <= 12 ? all : [] }
        XCTAssertEqual(words(records, month: november), ["Your prayers are all about even", "You prayed 60 of 150 in November"])
        for day in 1...30 { records[String(format: "2026-11-%02d", day)]!.fard = all }
        XCTAssertEqual(words(records, month: november), ["MashaAllah, you prayed them all in November"])
        // Another year is named.
        XCTAssertEqual(words(records, clock(at("2027-01-20")), month: november), ["MashaAllah, you prayed them all in November 2026"])
        // Someone who began on November 29: only two days.
        for day in 1...28 { records[String(format: "2026-11-%02d", day)] = nil }
        XCTAssertEqual(words(records, month: november), ["Your hardest prayer will show here", "Check back after a few days of praying"])
    }

    /// One tap after the other, as on the page.
    func testItFollowsEveryMark() {
        var records = december(prayed: [.fajr: 5, .dhuhr: 9, .asr: 9, .maghrib: 7, .isha: 4])
        func mark(_ prayer: Prayer, _ day: String) -> [String] {
            records[day]!.fard.formSymmetricDifference([prayer])
            return words(records, evening)
        }
        XCTAssertEqual(words(records, evening), ["Isha is your hardest one", "You prayed 4 of 25 this month"])
        XCTAssertEqual(mark(.isha, "2026-12-25"), ["Fajr and Isha are your hardest ones", "You prayed 5 of 25 each this month"])
        XCTAssertEqual(mark(.isha, "2026-12-24"), ["Fajr is your hardest one", "You prayed 5 of 25 this month"])
        XCTAssertEqual(mark(.isha, "2026-12-24"), ["Fajr and Isha are your hardest ones", "You prayed 5 of 25 each this month"])
        XCTAssertEqual(mark(.isha, "2026-12-25"), ["Isha is your hardest one", "You prayed 4 of 25 this month"])
    }

    /// Made-up months against a second way of counting, with decimals.
    func testThereIsAlwaysACardAndItIsRight() {
        var state: UInt64 = 7, seen: Set<String> = []
        func random(_ below: UInt64) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % below)
        }
        for round in 0..<3_000 {
            let lastDay = random(25) + 1, hour = random(24), percent = random(101)
            let now = clock(at(String(format: "2026-12-%02d", lastDay), hour, 40))
            var records: [String: DayRecord] = [:]
            for day in 1...lastDay {
                let key = String(format: "2026-12-%02d", day)
                records[key] = DayRecord(fard: all.filter { now.hasCome($0, on: key) && random(100) < percent })
            }
            let first = records.firstPrayerDay ?? now.today
            var share: [Prayer: Double] = [:], missed: Set<Prayer> = [], days = 0
            for day in 1...lastDay {
                let key = String(format: "2026-12-%02d", day)
                guard key >= first else { continue }
                if now.hasCome(.fajr, on: key) { days += 1 }
                missed.formUnion(Prayer.allCases.filter { now.isOver($0, on: key) && !records[key]!.fard.contains($0) })
            }
            for prayer in missed {
                let come = (1...lastDay).map { String(format: "2026-12-%02d", $0) }.filter { $0 >= first && now.hasCome(prayer, on: $0) }
                share[prayer] = Double(come.filter { records[$0]!.fard.contains(prayer) }.count) / Double(come.count)
            }
            let lowest = share.values.min() ?? 1
            let hardest = Prayer.allCases.filter { share[$0].map { $0 < lowest + 0.0001 } ?? false }
            let note = note(records, now), title = note.title("this month")
            switch note {
            case .soon: XCTAssertLessThan(days, 3); seen.insert("soon")
            case .allPrayed: XCTAssertEqual(hardest, [], "round \(round)"); seen.insert("all")
            case .hardest(let prayer, _): XCTAssertEqual(hardest, [prayer], "round \(round)"); seen.insert("one")
            case .twoHardest(let one, _, let two, _): XCTAssertEqual(hardest, [one, two], "round \(round)"); seen.insert("two")
            case .even: XCTAssertGreaterThan(hardest.count, 2, "round \(round)"); seen.insert("even")
            }
            if note != .soon { XCTAssertGreaterThan(days, 2) }
            XCTAssertFalse(title.isEmpty)
        }
        XCTAssertEqual(seen, ["soon", "all", "one", "two", "even"], "every kind came up")
    }

    // MARK: Which prayers can be marked

    func testPrayersThatHaventComeCantBeMarked() {
        XCTAssertEqual(Prayer.allCases.map { christmas.hasCome($0, on: "2026-12-25") }, [true, true, false, false, false])
        XCTAssertTrue(Prayer.allCases.allSatisfy { christmas.hasCome($0, on: "2026-12-24") })
        XCTAssertTrue(Prayer.allCases.allSatisfy { christmas.hasCome($0, on: "2020-01-01") })
        XCTAssertFalse(Prayer.allCases.contains { christmas.hasCome($0, on: "2026-12-26") })
        // Without prayer times nothing is held back, as on the prayer page.
        let unknown = PrayerClock(now: at("2026-12-25")) { _ in [:] }
        XCTAssertEqual(unknown.begun, all)
        XCTAssertEqual(unknown.over, [], "but nothing is called missed either")
    }

    func testTheClockOfTheStreaksPage() {
        let now = at("2026-12-25")
        XCTAssertEqual(PrayerClock(now: now, moment: .current(.asr, ends: nil)).begun, [.fajr, .dhuhr, .asr])
        XCTAssertEqual(PrayerClock(now: now, moment: .current(.asr, ends: nil)).over, [.fajr, .dhuhr])
        XCTAssertEqual(PrayerClock(now: now, moment: .afterFajr).begun, [.fajr])
        XCTAssertEqual(PrayerClock(now: now, moment: .afterFajr).over, [.fajr])
        XCTAssertEqual(PrayerClock(now: now, moment: .beforeFajr(now)).begun, [])
        XCTAssertEqual(PrayerClock(now: now, moment: .unknown).begun, [])
    }

    // MARK: Marking an old day

    func testMarkingAnOldDayMovesTheRingTheBoxesAndTheStreak() {
        let now = Date()
        func key(_ back: Int) -> String { DayKey.string(for: Calendar.current.date(byAdding: .day, value: -back, to: now)!) }
        var records: [String: DayRecord] = [:]
        for back in 0..<40 { records[key(back)] = DayRecord(fard: all) }
        records[key(4)] = nil
        let store = PrayerStore(sampleRecords: records)
        XCTAssertEqual(store.streak, 4)
        let old = Calendar.current.date(byAdding: .day, value: -4, to: now)!

        store.toggleFard(.isha, on: old)
        XCTAssertEqual(store.records[key(4)]?.fard, [.isha])
        XCTAssertEqual(store.streak, 40)
        XCTAssertEqual(StreakRank.earned(by: store.streak), .gold)

        store.toggleFard(.isha, on: old)
        XCTAssertEqual(store.records[key(4)]?.fard, [])
        XCTAssertEqual(store.streak, 4)
        XCTAssertEqual(store.records.firstPrayerDay, key(39))

        // An undone mark before the first prayer doesn't make the days between missed ones.
        let before = Calendar.current.date(byAdding: .day, value: -60, to: now)!
        store.toggleFard(.fajr, on: before)
        XCTAssertEqual(store.records.firstPrayerDay, key(60))
        store.toggleFard(.fajr, on: before)
        XCTAssertEqual(store.records.firstPrayerDay, key(39))
    }

    func testAMarkedOldDayKeepsWhatElseWasRecorded() {
        let store = PrayerStore(sampleRecords: ["2026-12-10": DayRecord(fard: [.fajr], sunnah: [.fajr], witr: true)])
        store.toggleFard(.asr, on: PrayerMonth(day: "2026-12-10").date(of: 10))
        XCTAssertEqual(store.records, ["2026-12-10": DayRecord(fard: [.fajr, .asr], sunnah: [.fajr], witr: true)])
    }

    func testFixingAnOldDayDoesntRepeatARankScreen() {
        let defaults = UserDefaults(suiteName: "calendar.tests")!
        defaults.removePersistentDomain(forName: "calendar.tests")
        let memory = StreakMemory(account: "a", defaults: defaults)
        let now = at("2026-12-25")
        var records = december(1...25)
        for day in 1...30 { records[String(format: "2026-11-%02d", day)] = DayRecord(fard: all) }
        func toCelebrate() -> StreakRank? {
            memory.rankToCelebrate(streak: StreakMath.current(records: records, now: now),
                                   since: StreakMath.start(records: records, now: now))
        }
        XCTAssertEqual(toCelebrate(), .gold)
        memory.rankWasSeen(.gold, on: "2026-12-25")
        XCTAssertNil(toCelebrate())
        // Taking an old day away and marking it again.
        records["2026-12-20"]!.fard = []
        XCTAssertNil(toCelebrate(), "Bronze was seen in these days")
        records["2026-12-20"]!.fard = [.dhuhr]
        XCTAssertNil(toCelebrate())
    }

    // MARK: Sizes

    func testTheSizesOfTheDesign() {
        let large = RingLayout(.large, card: 356), small = RingLayout(.small, card: 356)
        XCTAssertEqual([large.ring, large.row, large.tile], [40, 49, 48])
        XCTAssertEqual([small.ring, small.row, small.tile], [33, 41, 44])
        for card in [338, 356, 365, 403, 480] as [CGFloat] {
            for layout in [RingLayout(.large, card: card), RingLayout(.small, card: card)] {
                XCTAssertLessThan(layout.selected, layout.column + 1.5, "the white circle stays in its column at \(card)")
                XCTAssertLessThan(layout.selected, layout.row + 1.5)
                XCTAssertLessThan(layout.ring, layout.row)
            }
        }
    }
}
