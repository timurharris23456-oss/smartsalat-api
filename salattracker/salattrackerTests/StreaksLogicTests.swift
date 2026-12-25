//
//  StreaksLogicTests.swift
//  salattrackerTests
//
//  What the SalatStreaks page shows: the three moods and how one turns into the other,
//  the week row, the prayed count, the right side of each row, when my friend code
//  shows, a friend's month, and the way from the ring to the small card.
//

import XCTest
@testable import salattracker

@MainActor
final class StreaksLogicTests: XCTestCase {
    private let now = StreakTest.day(24, 17)

    private func mine(_ records: [String: DayRecord]) -> MyStreak { MyStreak(records: records, now: now) }

    // MARK: Moods

    func testPrayedToday() {
        let streak = mine(StreakTest.run(43, endingOn: now, prayers: 1))
        XCTAssertEqual(streak.mood, .lit, "one prayer is enough")
        XCTAssertEqual(streak.streak, 43)
        XCTAssertNil(streak.invitation)
        XCTAssertEqual(streak.progress, "17 more to Platinum")
        XCTAssertEqual(StreakLook.of(streak), .of(.gold))
    }

    func testNotPrayedYetToday() {
        let streak = mine(StreakTest.run(42, endingOn: StreakTest.day(23)))
        XCTAssertEqual(streak.mood, .waiting)
        XCTAssertEqual(streak.streak, 42, "the streak so far")
        XCTAssertEqual(streak.invitation, "Pray today to make it 43")
        XCTAssertEqual(streak.rank, .gold, "kept until the day is over")
        XCTAssertEqual(streak.ring, 42.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(StreakLook.of(streak), .dusk)
    }

    func testAnEndedStreak() {
        let streak = mine(StreakTest.run(42, endingOn: StreakTest.day(22)))
        XCTAssertEqual(streak.mood, .ended)
        XCTAssertEqual(streak.streak, 0)
        XCTAssertEqual(streak.invitation, "Pray today to start again")
        XCTAssertEqual(streak.rank, .starter)
        XCTAssertEqual(StreakLook.of(streak), .dusk)
    }

    func testNeverHadAStreak() {
        XCTAssertEqual(mine([:]).mood, .new)
        XCTAssertEqual(mine([:]).invitation, "Pray today to start your streak")
        XCTAssertEqual(mine([DayKey.string(for: now): DayRecord(sunnah: [.fajr])]).mood, .new)
    }

    // MARK: Lighting up

    func testAPrayerMarkedElsewhereStillLightsUpHere() {
        let records = StreakTest.run(43, endingOn: now)
        let current = mine(records)
        let before = MyStreak.beforeToday(records: records, now: now)
        XCTAssertEqual(before.streak, 42)
        XCTAssertEqual(StreakMoment.opening(current, before: before, hasLitUp: false), before)
        XCTAssertEqual(StreakMoment.opening(current, before: before, hasLitUp: true), current)
        XCTAssertEqual(StreakMoment.steps(from: before, to: current, hasLitUp: false, newRank: nil), [.lightUp(current)])
    }

    func testLightingUpPlaysOnceADay() {
        let current = MyStreak(streak: 43, today: [.fajr])
        let before = MyStreak(streak: 42, today: [])
        XCTAssertEqual(StreakMoment.steps(from: before, to: current, hasLitUp: true, newRank: nil), [.change(current)],
                       "unmarked and marked again")
        XCTAssertEqual(StreakMoment.steps(from: current, to: before, hasLitUp: true, newRank: nil), [.change(before)])
        XCTAssertEqual(StreakMoment.steps(from: current, to: current, hasLitUp: true, newRank: nil), [])
    }

    func testASecondPrayerOnlyChangesTheDay() {
        let one = MyStreak(streak: 43, today: [.fajr])
        let two = MyStreak(streak: 43, today: [.fajr, .dhuhr])
        XCTAssertEqual(StreakMoment.steps(from: one, to: two, hasLitUp: true, newRank: nil), [.change(two)])
    }

    func testANewRankFollowsTheLight() {
        let before = MyStreak(streak: 59, today: [])
        let current = MyStreak(streak: 60, today: [.fajr])
        var full = current
        full.rank = .gold
        XCTAssertEqual(StreakMoment.steps(from: before, to: current, hasLitUp: false, newRank: .platinum),
                       [.lightUp(full), .newRank(.platinum), .change(current)])
        XCTAssertEqual(full.ring, 1, "the ring fills up first")
        XCTAssertEqual(full.progress, "Platinum reached")
        XCTAssertEqual(StreakLook.of(full), .of(.gold))
    }

    func testAfterAnUpdateOnlyTheRankIsShown() {
        let waiting = MyStreak(streak: 42, today: [])
        XCTAssertEqual(StreakMoment.steps(from: waiting, to: waiting, hasLitUp: false, newRank: .gold), [.newRank(.gold)])
    }

    // MARK: Week

    func testTheWeekGoesFromSundayToSaturday() {
        var records = StreakTest.run(2, endingOn: now, prayers: 3)          // Wednesday and today
        records[DayKey.string(for: StreakTest.day(20))] = DayRecord(fard: Set(Prayer.allCases))
        records[DayKey.string(for: StreakTest.day(19))] = DayRecord(fard: Set(Prayer.allCases))   // last week
        let week = StreakDay.week(records: records, now: now)
        XCTAssertEqual(week.map(\.prayed.count), [5, 0, 0, 3, 3, 0, 0])
        XCTAssertEqual(week.map(\.flame), [.lit, .dark, .dark, .lit, .lit, .none, .none])
        XCTAssertEqual(week.map(\.isToday), [false, false, false, false, true, false, false])
        XCTAssertEqual(week.map(\.isFuture), [false, false, false, false, false, true, true])
        XCTAssertEqual(week[4].name, "Today")
        XCTAssertEqual(week[4].spoken, "Today, 3 of 5 prayed")
    }

    func testTheWeekOnASundayAndASaturday() {
        let sunday = StreakDay.week(records: [:], now: StreakTest.day(20, 0, 1))
        XCTAssertEqual(sunday.firstIndex(where: \.isToday), 0)
        XCTAssertEqual(sunday.filter(\.isFuture).count, 6)
        let saturday = StreakDay.week(records: [:], now: StreakTest.day(26, 23, 59))
        XCTAssertEqual(saturday.firstIndex(where: \.isToday), 6)
        XCTAssertTrue(saturday.allSatisfy { !$0.isFuture })
    }

    func testANewDayBeginsAtMidnight() {
        let records = StreakTest.run(3, endingOn: now)
        XCTAssertEqual(MyStreak(records: records, now: StreakTest.day(24, 23, 59)).mood, .lit)
        let after = MyStreak(records: records, now: StreakTest.day(25, 0, 0))
        XCTAssertEqual(after.mood, .waiting)
        XCTAssertEqual(after.streak, 3)
        XCTAssertEqual(StreakDay.week(records: records, now: StreakTest.day(25, 0, 0)).firstIndex(where: \.isToday), 5)
    }

    // MARK: The current prayer

    private let times: [Prayer: Date] = [.fajr: StreakTest.day(24, 5, 50), .dhuhr: StreakTest.day(24, 12, 8),
                                         .asr: StreakTest.day(24, 14, 41), .maghrib: StreakTest.day(24, 16, 53),
                                         .isha: StreakTest.day(24, 18, 25)]

    private func moment(_ hour: Int, _ minute: Int = 0) -> PrayerMoment {
        PrayerMoment(now: StreakTest.day(24, hour, minute), times: times, sunrise: StreakTest.day(24, 7, 21),
                     tomorrowFajr: StreakTest.day(25, 5, 51))
    }

    func testTheMomentsOfADay() {
        XCTAssertEqual(moment(0, 30), .beforeFajr(StreakTest.day(24, 5, 50)))
        XCTAssertEqual(moment(6), .current(.fajr, ends: StreakTest.day(24, 7, 21)))
        XCTAssertEqual(moment(9), .afterFajr)
        XCTAssertEqual(moment(13), .current(.dhuhr, ends: StreakTest.day(24, 14, 41)))
        XCTAssertEqual(moment(15), .current(.asr, ends: StreakTest.day(24, 16, 53)))
        XCTAssertEqual(moment(17, 9), .current(.maghrib, ends: StreakTest.day(24, 18, 25)))
        XCTAssertEqual(moment(22), .current(.isha, ends: StreakTest.day(25, 5, 51)))
        XCTAssertEqual(PrayerMoment(now: now, times: [:], sunrise: nil, tomorrowFajr: nil), .unknown)
    }

    private func friend(_ id: String, _ prayed: Set<Prayer>, nudged: Set<Prayer> = [],
                        privacy: FriendPrivacy = .full, isYou: Bool = false) -> StreakEntry {
        StreakEntry(id: id, name: id, streak: 5, completedToday: prayed, isYou: isYou, nudgedToday: nudged, privacy: privacy)
    }

    func testThePrayedCountIncludesMe() {
        let entries = [friend("you", [.maghrib], isYou: true), friend("a", [.maghrib]), friend("b", [.fajr]),
                       friend("c", [.maghrib, .fajr]), friend("d", []), friend("e", [.maghrib])]
        XCTAssertEqual(PrayerCount.title(moment(17, 9), entries: entries, isFriday: false), "Maghrib · 4 of 6 prayed")
        XCTAssertEqual(PrayerCount.time(moment(17, 9), now: StreakTest.day(24, 17, 9)), "ends in 1:16")
    }

    func testBetweenSunriseAndDhuhrTheCountIsAboutFajr() {
        let entries = [friend("you", [], isYou: true), friend("a", [.fajr]), friend("b", [.fajr])]
        XCTAssertEqual(PrayerCount.title(moment(9), entries: entries, isFriday: false), "Fajr · 2 of 3 prayed")
        XCTAssertNil(PrayerCount.time(moment(9), now: StreakTest.day(24, 9)))
    }

    func testOtherHeaders() {
        let entries = [friend("you", [], isYou: true), friend("a", [.dhuhr])]
        XCTAssertEqual(PrayerCount.title(moment(13), entries: entries, isFriday: true), "Jumu'ah · 1 of 2 prayed")
        XCTAssertEqual(PrayerCount.title(moment(13), entries: [entries[0]], isFriday: false), "Dhuhr", "alone")
        XCTAssertEqual(PrayerCount.title(moment(1), entries: entries, isFriday: false), "Fajr is next")
        XCTAssertEqual(PrayerCount.time(moment(5, 10), now: StreakTest.day(24, 5, 10)), "in 40 min")
        XCTAssertEqual(PrayerCount.time(moment(5, 49), now: StreakTest.day(24, 5, 49).addingTimeInterval(50)), "in 1 min")
    }

    func testSomeoneWhoSharesOnlyTheStreakIsNotCounted() {
        let entries = [friend("you", [.maghrib], isYou: true), friend("a", []), friend("b", [], privacy: .streakOnly)]
        XCTAssertEqual(PrayerCount.title(moment(17), entries: entries, isFriday: false), "Maghrib · 1 of 2 prayed")
    }

    // MARK: The right side of a row

    func testWhatAFriendsRowShows() {
        XCTAssertEqual(RowAction(for: friend("a", [.maghrib]), at: moment(17)), .prayed)
        XCTAssertEqual(RowAction(for: friend("a", [.asr]), at: moment(17)), .nudge(.maghrib))
        XCTAssertEqual(RowAction(for: friend("a", [], nudged: [.maghrib]), at: moment(17)), .nudged)
        XCTAssertEqual(RowAction(for: friend("a", [], nudged: [.asr]), at: moment(17)), .nudge(.maghrib), "nudged for another prayer")
        XCTAssertEqual(RowAction(for: friend("a", [], privacy: .streakOnly), at: moment(17)), .none)
    }

    func testWhatMyRowShows() {
        XCTAssertEqual(RowAction(for: friend("you", [.maghrib], isYou: true), at: moment(17)), .prayed)
        XCTAssertEqual(RowAction(for: friend("you", [.asr], isYou: true), at: moment(17)), .mark(.maghrib))
    }

    func testNoButtonsWithoutACurrentPrayer() {
        for moment in [moment(9), moment(1), .unknown] {
            XCTAssertEqual(RowAction(for: friend("a", []), at: moment), .none)
            XCTAssertEqual(RowAction(for: friend("a", [], nudged: [.fajr]), at: moment), .none)
            XCTAssertEqual(RowAction(for: friend("you", [], isYou: true), at: moment), .none)
        }
        XCTAssertEqual(RowAction(for: friend("a", [.fajr]), at: moment(9)), .prayed)
    }

    // MARK: Friend code

    func testTheCodeShowsWithFewerThanThreeFriends() {
        XCTAssertEqual((0...4).map(StreaksList.showsCode), [true, true, true, false, false])
        XCTAssertEqual((0...2).map(StreaksList.showsInvitation), [true, false, false])
        XCTAssertEqual(StreakWords.code("583267"), "583 267")
    }

    // MARK: A month

    func testTheDaysOfAMonth() {
        let month = PrayerMonth(containing: now)
        XCTAssertEqual(month.key, "2026-12")
        XCTAssertEqual(month.dayCount, 31)
        XCTAssertEqual(month.moved(by: 1).key, "2027-01")
        XCTAssertEqual(month.moved(by: -10).key, "2026-02")
        XCTAssertEqual(month.moved(by: -10).dayCount, 28)
        XCTAssertTrue(month.moved(by: -1).isBefore(month))
        XCTAssertFalse(month.isBefore(month))
        var sundays = Calendar(identifier: .gregorian)
        sundays.firstWeekday = 1
        XCTAssertEqual(PrayerMonth(containing: now, calendar: sundays).leadingBlanks, 2, "December 1, 2026 is a Tuesday")
        sundays.firstWeekday = 2
        XCTAssertEqual(PrayerMonth(containing: now, calendar: sundays).leadingBlanks, 1)
    }

    func testTheColorsOfAMonth() {
        let month = PrayerMonth(containing: now)
        let counts = ["2026-12-03": 5, "2026-12-04": 4, "2026-12-12": 2, "2026-12-24": 3]
        func mark(_ day: Int, start: String? = "2026-12-03") -> PrayerMonth.Mark {
            month.mark(day, counts: counts, start: start, today: "2026-12-24")
        }
        XCTAssertEqual(mark(3), .all)
        XCTAssertEqual(mark(4), .missedOne)
        XCTAssertEqual(mark(12), .missedMore)
        XCTAssertEqual(mark(13), .missedMore, "none at all")
        XCTAssertEqual(mark(24), .today, "still open")
        XCTAssertEqual(mark(25), .blank)
        XCTAssertEqual(mark(2), .blank, "before they started")
        XCTAssertEqual(mark(2, start: nil), .missedMore)
    }

    // MARK: Layout

    private let layout = StreaksLayout(size: CGSize(width: 393, height: 852), top: 59, bottom: 111)

    func testTheSizesOfTheDesign() {
        XCTAssertEqual(layout.k, 1, accuracy: 0.001)
        XCTAssertEqual(layout.ring.x, 196.5)
        XCTAssertEqual(layout.ring.y, 246)
        XCTAssertEqual(layout.ringRadius, 112)
        XCTAssertEqual(layout.ringLine, 11)
        XCTAssertEqual(layout.flame.y, 224)
        XCTAssertEqual(layout.flameSize, 166)
    }

    func testALongListCanAlwaysBeScrolledUntilTheRingIsSmall() {
        let room = layout.size.height - layout.bottom - layout.listTop
        XCTAssertEqual(layout.filler(listHeight: room), 0, "a list that fits doesn't scroll")
        for extra in [1, 100, 250] as [CGFloat] {
            XCTAssertEqual(extra + layout.filler(listHeight: room + extra), layout.travel, accuracy: 0.01)
        }
        XCTAssertEqual(layout.filler(listHeight: room + 900), 0)
    }

    func testScrollingRestsWithTheRingLargeOrSmall() {
        XCTAssertEqual(layout.rest(-20), -20)
        XCTAssertEqual(layout.rest(30), 0)
        XCTAssertEqual(layout.rest(layout.travel - 30), layout.travel)
        XCTAssertEqual(layout.rest(layout.travel + 200), layout.travel + 200)
        XCTAssertEqual(layout.progress(0), 0)
        XCTAssertEqual(layout.progress(layout.travel), 1)
        XCTAssertEqual(layout.progress(-50), 0)
    }

    func testEverythingFitsOnOtherScreens() {
        for (size, top) in [(CGSize(width: 375, height: 667), 20), (CGSize(width: 440, height: 956), 62),
                            (CGSize(width: 820, height: 1_180), 24)] as [(CGSize, CGFloat)] {
            let layout = StreaksLayout(size: size, top: top, bottom: 90)
            XCTAssertGreaterThan(layout.ring.x - layout.ringRadius, 20)
            XCTAssertLessThan(layout.listTop, size.height - 90, "the list begins on the screen at \(size)")
            XCTAssertGreaterThan(layout.travel, 0)
        }
        let sideways = StreaksLayout(size: CGSize(width: 852, height: 393), top: 0, bottom: 80, pins: false)
        XCTAssertEqual(sideways.progress(200), 0)
        XCTAssertEqual(sideways.rest(50), 50)
        XCTAssertEqual(sideways.filler(listHeight: 2_000), 0)
    }

    /// The flame that has gone out must never look like Silver's bright one.
    func testTheDarkFlameIsDarkerThanEveryLitOne() throws {
        func brightness(_ image: UIImage) throws -> Double {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.interpolationQuality = .medium
            // The heart of the flame.
            let full = try XCTUnwrap(image.cgImage)
            let size = CGFloat(full.width)
            let heart = try XCTUnwrap(full.cropping(to: CGRect(x: size * 0.45, y: size * 0.62, width: size * 0.1, height: size * 0.1)))
            context.draw(heart, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])
        }
        let dark = try brightness(RankArt.smoke(size: 166))
        XCTAssertGreaterThan(dark, 30, "it is there")
        for rank in StreakRank.allCases {
            XCTAssertLessThan(dark * 2, try brightness(RankArt.flame(rank, size: 166)), rank.name)
        }
    }
}
