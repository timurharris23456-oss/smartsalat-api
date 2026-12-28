//
//  StreakRankTests.swift
//  salattrackerTests
//
//  The eight ranks: which streak earns which, that a rank goes when the streak ends,
//  and that the screen for a new rank is shown once in every streak.
//

import XCTest
@testable import salattracker

@MainActor
final class StreakRankTests: XCTestCase {
    private let now = StreakTest.day(24, 17)
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "StreakRankTests")
        defaults.removePersistentDomain(forName: "StreakRankTests")
    }

    override func tearDown() { defaults.removePersistentDomain(forName: "StreakRankTests") }

    private func memory(_ account: String = "me") -> StreakMemory { StreakMemory(account: account, defaults: defaults) }

    // MARK: Which rank

    func testTheRanksAndTheirDays() {
        XCTAssertEqual(StreakRank.allCases.map(\.days), [0, 3, 10, 30, 60, 100, 200, 365])
        XCTAssertEqual(StreakRank.allCases.map(\.name),
                       ["Starter", "Bronze", "Silver", "Gold", "Platinum", "Emerald", "Diamond", "Legend"])
    }

    func testEveryRankAndTheDayBeforeAndAfterIt() {
        for rank in StreakRank.allCases where rank != .starter {
            let before = StreakRank(rawValue: rank.rawValue - 1)!
            XCTAssertEqual(StreakRank.earned(by: rank.days - 1), before, "the day before \(rank)")
            XCTAssertEqual(StreakRank.earned(by: rank.days), rank)
            XCTAssertEqual(StreakRank.earned(by: rank.days + 1), rank, "the day after \(rank)")
        }
        XCTAssertEqual(StreakRank.earned(by: 0), .starter)
        XCTAssertEqual(StreakRank.earned(by: 1), .starter)
        XCTAssertEqual(StreakRank.earned(by: 5_000), .legend)
    }

    func testEveryPictureIsThere() {
        for rank in StreakRank.allCases {
            XCTAssertNotNil(UIImage(named: rank.flame), rank.flame)
            if let badge = rank.badge { XCTAssertNotNil(UIImage(named: badge), badge) }
        }
        XCTAssertNil(StreakRank.starter.badge)
        XCTAssertEqual(StreakRank.allCases.compactMap(\.badge).count, 7)
    }

    // MARK: It goes with the streak

    func testLosingTheStreakLosesTheRank() {
        // 43 days up to the 22nd, then the 23rd went by without a prayer.
        let mine = MyStreak(records: StreakTest.run(43, endingOn: StreakTest.day(22)), now: now)
        XCTAssertEqual(mine.streak, 0)
        XCTAssertEqual(mine.rank, .starter)
        XCTAssertNil(mine.rank.badge)
        XCTAssertEqual(mine.ring, 0)
        XCTAssertEqual(mine.goal, "3 days")
        XCTAssertEqual(mine.progress, "3 more to Bronze")
        XCTAssertEqual(mine.daysLeft(to: .legend), 365)
    }

    func testTheRankIsKeptUntilTheDayIsOver() {
        for (streak, rank) in [(3, StreakRank.bronze), (30, .gold), (365, .legend)] {
            let records = StreakTest.run(streak, endingOn: StreakTest.day(23))
            for time in [StreakTest.day(24, 0, 0), StreakTest.day(24, 23, 59)] {
                let mine = MyStreak(records: records, now: time)
                XCTAssertEqual(mine.mood, .waiting)
                XCTAssertEqual(mine.rank, rank, "not prayed yet today, but the streak is alive")
            }
            XCTAssertEqual(MyStreak(records: records, now: StreakTest.day(25, 0, 0)).rank, .starter, "a full day was missed")
        }
    }

    func testANewStreakStartsFromTheBottom() {
        var records = StreakTest.run(43, endingOn: StreakTest.day(10))
        records.merge(StreakTest.run(2, endingOn: now)) { $1 }
        let mine = MyStreak(records: records, now: now)
        XCTAssertEqual(mine.rank, .starter)
        XCTAssertEqual(mine.ring, 2.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(mine.progress, "1 more to Bronze")
        XCTAssertEqual(StreakLook.of(mine), .of(.starter))
    }

    func testTheRing() {
        XCTAssertEqual(MyStreak(streak: 43, today: [.fajr]).ring, 43.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(MyStreak(streak: 3, today: [.fajr]).ring, 3.0 / 10, accuracy: 0.0001)
        XCTAssertEqual(MyStreak(streak: 0, today: []).ring, 0)
    }

    func testLegendIsAlwaysFull() {
        let legend = MyStreak(streak: 372, today: [.fajr])
        XCTAssertEqual(legend.ring, 1)
        XCTAssertEqual(legend.goal, "Top rank")
        XCTAssertEqual(legend.progress, "372 days")
    }

    func testBigNumbersAreReadable() {
        XCTAssertEqual(StreakWords.number(1_024), 1_024.formatted(.number))
        XCTAssertEqual(StreakWords.days(1), "1 day")
    }

    // MARK: The first day of a streak

    func testWhereAStreakStarts() {
        func start(_ records: [String: DayRecord]) -> String? { StreakMath.start(records: records, now: now) }
        XCTAssertEqual(start(StreakTest.run(3, endingOn: now)), "2026-12-22")
        XCTAssertEqual(start(StreakTest.run(3, endingOn: StreakTest.day(23))), "2026-12-21", "not prayed yet today")
        XCTAssertEqual(start(StreakTest.run(1, endingOn: now)), "2026-12-24")
        XCTAssertNil(start(StreakTest.run(3, endingOn: StreakTest.day(22))), "it is over")
        XCTAssertNil(start([:]))
    }

    func testWhereALongStreakStarts() {
        // From October to March: two changes of the clock and a new year.
        let end = StreakTest.calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 12))!
        XCTAssertEqual(StreakMath.start(records: StreakTest.run(170, endingOn: end), now: end), "2025-10-02")
    }

    // MARK: The screen for a new rank

    /// The rank to celebrate with these records, as the page asks for it.
    private func celebrated(_ records: [String: DayRecord], on date: Date? = nil, account: String = "me") -> StreakRank? {
        let date = date ?? now
        return memory(account).rankToCelebrate(streak: StreakMath.current(records: records, now: date),
                                               since: StreakMath.start(records: records, now: date))
    }

    /// The page is opened: the screen it shows, if any, and what it remembers.
    private func show(_ records: [String: DayRecord], on date: Date? = nil) -> StreakRank? {
        let date = date ?? now
        let rank = celebrated(records, on: date)
        memory().rankWasSeen(rank ?? MyStreak(records: records, now: date).rank, on: DayKey.string(for: date))
        return rank
    }

    func testEachRankIsShownOnceWhileAStreakGrows() {
        let records = StreakTest.run(400, endingOn: now)
        let first = StreakTest.calendar.date(byAdding: .day, value: -399, to: now)!
        var seen: [Int: StreakRank] = [:]
        for day in 1...400 {
            let date = StreakTest.calendar.date(byAdding: .day, value: day - 1, to: first)!
            let sofar = records.filter { $0.key <= DayKey.string(for: date) }
            // Opened twice a day.
            for _ in 0..<2 {
                if let rank = show(sofar, on: date) {
                    XCTAssertNil(seen[day], "twice on day \(day)")
                    seen[day] = rank
                }
            }
        }
        XCTAssertEqual(seen, [3: .bronze, 10: .silver, 30: .gold, 60: .platinum, 100: .emerald, 200: .diamond, 365: .legend])
    }

    func testUnmarkingAndMarkingAgainDoesNotShowItTwice() {
        var records = StreakTest.run(3, endingOn: now, prayers: 1)
        XCTAssertEqual(show(records), .bronze)
        let today = DayKey.string(for: now)
        for _ in 0..<3 {
            records[today] = DayRecord()
            XCTAssertEqual(MyStreak(records: records, now: now).rank, .starter)
            XCTAssertNil(show(records), "two days are no rank")
            records[today] = DayRecord(fard: [.maghrib])
            XCTAssertEqual(MyStreak(records: records, now: now).rank, .bronze)
            XCTAssertNil(show(records))
        }
        // Nor the next day.
        records[DayKey.string(for: StreakTest.day(25))] = DayRecord(fard: [.fajr])
        XCTAssertNil(show(records, on: StreakTest.day(25)))
    }

    func testARankEarnedAgainInANewStreakIsShownAgain() {
        var records = StreakTest.run(12, endingOn: StreakTest.day(12))
        XCTAssertEqual(show(records.filter { $0.key <= "2026-12-03" }, on: StreakTest.day(3)), .bronze)
        XCTAssertEqual(show(records, on: StreakTest.day(12)), .silver)
        // The 13th is missed. On the 14th it starts over.
        for day in 14...15 {
            records[DayKey.string(for: StreakTest.day(day))] = DayRecord(fard: [.isha])
            XCTAssertNil(show(records, on: StreakTest.day(day)), "Starter is never shown")
        }
        records["2026-12-16"] = DayRecord(fard: [.isha])
        XCTAssertEqual(show(records, on: StreakTest.day(16)), .bronze, "again, in the new streak")
        XCTAssertNil(show(records, on: StreakTest.day(16)), "but once")
        for day in 17...23 { records[DayKey.string(for: StreakTest.day(day))] = DayRecord(fard: [.isha]) }
        XCTAssertEqual(show(records, on: StreakTest.day(23)), .silver)
    }

    func testAnEarlierDayMarkedLaterIsStillTheSameStreak() {
        var records = StreakTest.run(4, endingOn: now)
        XCTAssertEqual(show(records), .bronze)
        records["2026-12-20"] = DayRecord(fard: [.asr])
        XCTAssertEqual(StreakMath.start(records: records, now: now), "2026-12-20")
        XCTAssertNil(show(records))
        // Ten days with the ones before it: Silver, but not Bronze again.
        for day in 15...19 { records[DayKey.string(for: StreakTest.day(day))] = DayRecord(fard: [.asr]) }
        XCTAssertEqual(show(records), .silver)
    }

    func testUnmarkingAnOlderDayAndMarkingItAgainShowsNothing() {
        // Gold was reached on the 11th, and the page is opened again today.
        let records = StreakTest.run(43, endingOn: now)
        XCTAssertEqual(show(records.filter { $0.key <= "2026-12-11" }, on: StreakTest.day(11)), .gold)
        XCTAssertNil(show(records))
        // In History the 19th is unmarked, which leaves five days, and marked again.
        var split = records
        split["2026-12-19"] = DayRecord()
        XCTAssertEqual(MyStreak(records: split, now: now).rank, .bronze)
        XCTAssertNil(show(split), "a rank that went down is no new rank")
        XCTAssertNil(show(records), "and Gold isn't new either")
    }

    func testGoldIsNotShownAgainAfterAnOlderDayWasUnmarkedForAWhile() {
        // The same, but the page wasn't opened since the 11th.
        let records = StreakTest.run(43, endingOn: now)
        XCTAssertEqual(show(records.filter { $0.key <= "2026-12-11" }, on: StreakTest.day(11)), .gold)
        var split = records
        split["2026-12-19"] = DayRecord()
        XCTAssertEqual(show(split), .bronze, "looks just like a new streak")
        XCTAssertNil(show(records))
    }

    func testUpdatingShowsOnlyTheRankIHaveNow() {
        // Nothing remembered, as after an update from a version without ranks.
        let records = StreakTest.run(120, endingOn: StreakTest.day(23))
        XCTAssertEqual(show(records), .emerald, "not Bronze, Silver, Gold and Platinum first")
        XCTAssertNil(show(records))
        XCTAssertNil(show(records.merging(StreakTest.run(1, endingOn: now)) { $1 }), "nor after today's first prayer")
    }

    func testUpdatingAsAStarterShowsNothing() {
        XCTAssertNil(celebrated([:]))
        XCTAssertNil(celebrated(StreakTest.run(2, endingOn: now)))
        XCTAssertNil(celebrated(StreakTest.run(300, endingOn: StreakTest.day(1))), "a streak that is over")
    }

    func testAnythingElseRememberedIsNoReasonToSkipIt() {
        defaults.set(6, forKey: "streakRankShown_me")   // from a test version
        XCTAssertEqual(show(StreakTest.run(31, endingOn: now)), .gold)
        XCTAssertNil(show(StreakTest.run(31, endingOn: now)))
    }

    func testEveryAccountHasItsOwnMemory() {
        memory("a").rankWasSeen(.gold, on: "2026-12-24")
        memory("a").litUp(on: "2026-12-24")
        let records = StreakTest.run(30, endingOn: now)
        XCTAssertNil(celebrated(records, account: "a"))
        XCTAssertEqual(celebrated(records, account: "b"), .gold)
        XCTAssertFalse(memory("b").hasLitUp(on: "2026-12-24"))
        XCTAssertTrue(memory("a").hasLitUp(on: "2026-12-24"))
        XCTAssertFalse(memory("a").hasLitUp(on: "2026-12-25"), "a new day can light up again")
    }

    // MARK: A friend's rank

    func testAFriendsRankGoesWithTheirStreakToo() {
        func rank(_ streak: Int, _ privacy: FriendPrivacy = .full) -> StreakRank {
            StreakEntry(id: "f", name: "F", streak: streak, completedToday: [], privacy: privacy).rank
        }
        XCTAssertEqual(rank(31), .gold)
        XCTAssertEqual(rank(0), .starter)
        XCTAssertNil(rank(0).badge)
        XCTAssertEqual(rank(120, .streakOnly), .emerald)
    }

    func testTheFlameInARowIsOutWithoutAStreak() {
        func row(_ streak: Int, isYou: Bool = false) -> StreakListRow {
            StreakListRow(placed: PlacedEntry(entry: StreakEntry(id: "f", name: "F", streak: streak, completedToday: [],
                                                                 isYou: isYou), place: 1),
                          moment: .unknown, onOpen: {}, onMark: { _ in }, onNudge: { _ in })
        }
        let size = row(0).flame().size
        XCTAssertIdentical(row(0).flame().image, RankArt.smoke(size: size), "the same picture as the big dark flame")
        XCTAssertIdentical(row(0, isYou: true).flame().image, RankArt.smoke(size: size))
        XCTAssertIdentical(row(1).flame().image, RankArt.flame(.starter, size: size))
        XCTAssertIdentical(row(43).flame().image, RankArt.flame(.gold, size: size))
    }

    func testThePictureToShareCanBeMade() throws {
        let image = try XCTUnwrap(RankShareCard.render(.gold))
        XCTAssertEqual(image.size.width * image.scale, 1_080)
        XCTAssertEqual(image.size.height * image.scale, 1_920)
    }
}

/// Days for the streak tests, in December 2026 (the 24th is a Thursday).
enum StreakTest {
    /// In the time zone of the moment: some tests travel.
    static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static func day(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func run(_ count: Int, endingOn end: Date, prayers: Int = 5) -> [String: DayRecord] {
        Dictionary(uniqueKeysWithValues: (0..<count).map { back in
            (DayKey.string(for: calendar.date(byAdding: .day, value: -back, to: end)!),
             DayRecord(fard: Set(Prayer.allCases.prefix(prayers))))
        })
    }
}
