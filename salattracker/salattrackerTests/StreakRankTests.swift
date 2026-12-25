//
//  StreakRankTests.swift
//  salattrackerTests
//
//  The eight ranks: which best streak earns which, that a rank is kept when a streak
//  ends, and that the screen for a new rank is shown only once.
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

    // MARK: Best streak

    func testBestStreakIsTheLongestRunEver() {
        var records = StreakTest.run(12, endingOn: StreakTest.day(1))
        records.merge(StreakTest.run(4, endingOn: now)) { $1 }
        XCTAssertEqual(StreakMath.best(records: records), 12)
        XCTAssertEqual(StreakMath.current(records: records, now: now), 4)
    }

    func testBestStreakNeedsOnlyOnePrayerADay() {
        XCTAssertEqual(StreakMath.best(records: StreakTest.run(5, endingOn: now, prayers: 1)), 5)
        XCTAssertEqual(StreakMath.best(records: [DayKey.string(for: now): DayRecord(sunnah: [.fajr], witr: true)]), 0,
                       "sunnah and witr alone don't make a day")
    }

    func testBestStreakOfNothingAndOfBadDates() {
        XCTAssertEqual(StreakMath.best(records: [:]), 0)
        XCTAssertEqual(StreakMath.best(records: ["2026-02-30": DayRecord(fard: [.fajr]), "nonsense": DayRecord(fard: [.fajr])]), 0)
    }

    func testBestStreakAcrossMonthsYearsAndClockChanges() {
        // From October to March: two changes of the clock and a new year.
        let end = StreakTest.calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 12))!
        XCTAssertEqual(StreakMath.best(records: StreakTest.run(170, endingOn: end)), 170)
    }

    // MARK: Keeping it

    func testARankIsKeptAfterLosingTheStreak() {
        let records = StreakTest.run(43, endingOn: StreakTest.day(10))
        let mine = MyStreak(records: records, now: now)
        XCTAssertEqual(mine.streak, 0)
        XCTAssertEqual(mine.rank, .gold)
        XCTAssertEqual(mine.ring, 0)
        XCTAssertEqual(mine.goal, "60 days", "toward the next rank I don't have yet")
    }

    func testANewStreakCountsTowardTheNextRankIDontHave() {
        let mine = MyStreak(streak: 15, best: 43, today: [.fajr])
        XCTAssertEqual(mine.rank, .gold)
        XCTAssertEqual(mine.ring, 15.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(mine.progress, "45 more to Platinum")
        XCTAssertEqual(mine.daysLeft(to: .legend), 350)
    }

    func testTheRing() {
        XCTAssertEqual(MyStreak(streak: 43, best: 43, today: [.fajr]).ring, 43.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(MyStreak(streak: 2, best: 2, today: [.fajr]).ring, 2.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(MyStreak(streak: 0, best: 0, today: []).ring, 0)
    }

    func testLegendIsAlwaysFull() {
        let legend = MyStreak(streak: 372, best: 372, today: [.fajr])
        XCTAssertEqual(legend.ring, 1)
        XCTAssertEqual(legend.goal, "Top rank")
        XCTAssertEqual(legend.progress, "372 days")
        let again = MyStreak(streak: 5, best: 372, today: [.fajr])
        XCTAssertEqual(again.ring, 1)
        XCTAssertEqual(again.progress, "best 372 days")
    }

    func testBigNumbersAreReadable() {
        XCTAssertEqual(StreakWords.number(1_024), 1_024.formatted(.number))
        XCTAssertEqual(StreakWords.days(1), "1 day")
    }

    // MARK: The screen for a new rank

    func testANewRankIsShownOnce() {
        XCTAssertNil(memory().rankToCelebrate(best: 2), "never for Starter")
        XCTAssertEqual(memory().rankToCelebrate(best: 3), .bronze)
        memory().rankWasShown(.bronze)
        XCTAssertNil(memory().rankToCelebrate(best: 3))
        XCTAssertNil(memory().rankToCelebrate(best: 9))
        XCTAssertEqual(memory().rankToCelebrate(best: 10), .silver)
    }

    func testUpdatingShowsOnlyTheRankIAlreadyHave() {
        // Nothing remembered, as after an update from a version without ranks.
        XCTAssertNil(memory().shownRank)
        XCTAssertEqual(memory().rankToCelebrate(best: 120), .emerald, "not Bronze, Silver, Gold and Platinum first")
        memory().rankWasShown(.emerald)
        XCTAssertNil(memory().rankToCelebrate(best: 120))
        XCTAssertEqual(memory().rankToCelebrate(best: 200), .diamond)
    }

    func testUpdatingAsAStarterShowsNothing() {
        XCTAssertNil(memory().rankToCelebrate(best: 0))
        XCTAssertNil(memory().rankToCelebrate(best: 2))
    }

    func testARankTakenBackAndEarnedAgainIsNotShownTwice() {
        memory().rankWasShown(.platinum)
        // Today's only prayer was unmarked: 59 days again, and then marked once more.
        XCTAssertNil(memory().rankToCelebrate(best: 59))
        memory().rankWasShown(.gold)
        XCTAssertNil(memory().rankToCelebrate(best: 60))
    }

    func testEveryAccountHasItsOwnMemory() {
        memory("a").rankWasShown(.gold)
        memory("a").litUp(on: "2026-12-24")
        XCTAssertEqual(memory("b").rankToCelebrate(best: 30), .gold)
        XCTAssertFalse(memory("b").hasLitUp(on: "2026-12-24"))
        XCTAssertTrue(memory("a").hasLitUp(on: "2026-12-24"))
        XCTAssertFalse(memory("a").hasLitUp(on: "2026-12-25"), "a new day can light up again")
    }

    // MARK: A friend's rank

    func testAFriendsRankComesFromTheirBestStreak() {
        XCTAssertEqual(StreakEntry(id: "f", name: "F", streak: 4, completedToday: [], bestStreak: 120).rank, .emerald)
        XCTAssertEqual(StreakEntry(id: "f", name: "F", streak: 12, completedToday: [], bestStreak: 3).rank, .silver,
                       "never below the streak now")
    }

    func testAMissingBestStreakFallsBackToTheStreakNow() throws {
        // As a server without ranks sends it.
        let old = #"{"username":"f","streak":31,"completedToday":["fajr"]}"#
        let new = #"{"username":"f","streak":4,"completedToday":[],"bestStreak":101,"somethingNew":1}"#
        let decoder = JSONDecoder()
        let without = try decoder.decode(APIClient.RemoteFriend.self, from: Data(old.utf8))
        XCTAssertNil(without.bestStreak)
        XCTAssertEqual(StreakEntry(id: "f", name: "F", streak: without.streak, completedToday: [],
                                   bestStreak: without.bestStreak).rank, .gold)
        XCTAssertEqual(try decoder.decode(APIClient.RemoteFriend.self, from: Data(new.utf8)).bestStreak, 101)
    }

    func testThePictureToShareCanBeMade() throws {
        let image = try XCTUnwrap(RankShareCard.render(.gold))
        XCTAssertEqual(image.size.width * image.scale, 1_080)
        XCTAssertEqual(image.size.height * image.scale, 1_920)
    }
}

/// Days for the streak tests, in December 2026 (the 24th is a Thursday).
enum StreakTest {
    static let calendar = Calendar(identifier: .gregorian)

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
