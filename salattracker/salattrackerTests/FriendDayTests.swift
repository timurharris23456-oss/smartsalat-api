//
//  FriendDayTests.swift
//  salattrackerTests
//
//  A friend in another time zone: their calendar is about their own today.
//

import XCTest
@testable import salattracker

@MainActor
final class FriendDayTests: XCTestCase {
    private func friend(_ prayed: Set<Prayer> = [], today: String? = nil, isYou: Bool = false) -> StreakEntry {
        StreakEntry(id: "c", name: "Carim", streak: 4, completedToday: prayed, isYou: isYou, today: today)
    }

    // MARK: Which day it is there

    func testTheNewServerSaysIt() {
        XCTAssertEqual(friend(today: "2026-12-29").theirToday(mine: "2026-12-28", known: [:]), "2026-12-29")
        XCTAssertEqual(friend(today: "2026-12-27").theirToday(mine: "2026-12-28", known: ["2026-12-28": .these([.fajr])]), "2026-12-27")
    }

    /// 8 PM in New York, 1 AM in London: Carim has marked something on a day that hasn't
    /// begun here. The live server says nothing about it.
    func testWithTheLiveServerTheirCalendarShowsIt() {
        let known: [String: DayPrayers] = ["2026-12-28": .some(5), "2026-12-29": .some(1)]
        XCTAssertEqual(friend([.fajr]).theirToday(mine: "2026-12-28", known: known), "2026-12-29")
        XCTAssertEqual(friend([.fajr]).theirToday(mine: "2026-12-31", known: ["2027-01-01": .some(1)]), "2027-01-01")
    }

    /// Early in London, and still yesterday in New York.
    func testAFriendWhoIsStillOnYesterday() {
        let known: [String: DayPrayers] = ["2026-12-27": .these([.fajr, .dhuhr]), "2026-12-28": .these([])]
        XCTAssertEqual(friend([.fajr, .dhuhr]).theirToday(mine: "2026-12-28", known: known), "2026-12-27")
    }

    func testOtherwiseItIsMyDay() {
        let known: [String: DayPrayers] = ["2026-12-27": .these([.fajr]), "2026-12-28": .these([.fajr])]
        XCTAssertEqual(friend([.fajr]).theirToday(mine: "2026-12-28", known: known), "2026-12-28")
        XCTAssertEqual(friend([]).theirToday(mine: "2026-12-28", known: ["2026-12-27": .these([])]), "2026-12-28", "nothing to go by")
        XCTAssertEqual(friend([.isha], isYou: true).theirToday(mine: "2026-12-28", known: ["2026-12-29": .some(2)]), "2026-12-28")
    }

    // MARK: Their calendar

    private func day(_ key: String, of entry: StreakEntry, today: String, known: [String: DayPrayers]) -> DayPrayers {
        entry.prayers(on: key, today: today, known: known)
    }

    /// Today's prayers belong to the friend's today, never to my day.
    func testTheirPrayersAreOnTheirDay() {
        let known: [String: DayPrayers] = ["2026-12-28": .these([.fajr, .isha]), "2026-12-29": .these([])]
        let carim = friend([.fajr], today: "2026-12-29")
        XCTAssertEqual(day("2026-12-29", of: carim, today: "2026-12-29", known: known), .these([.fajr]))
        XCTAssertEqual(day("2026-12-28", of: carim, today: "2026-12-29", known: known), .these([.fajr, .isha]))
        XCTAssertEqual(day("2026-12-27", of: carim, today: "2026-12-29", known: known), .these([]))
    }

    /// The live server counts today by an old time zone and may answer with an empty one.
    /// The calendar knows better.
    func testAnEmptyAnswerOfTheLiveServerDoesntHideWhatTheCalendarSays() {
        XCTAssertEqual(day("2026-12-28", of: friend(), today: "2026-12-28", known: ["2026-12-28": .some(3)]), .some(3))
        XCTAssertEqual(day("2026-12-28", of: friend(today: "2026-12-28"), today: "2026-12-28", known: ["2026-12-28": .some(3)]),
                       .these([]), "the new one is right")
    }

    func testTheirTodayCanBeOpenedAndNothingIsCalledMissed() throws {
        let clock = PrayerClock(theirToday: "2027-01-01")
        let days = PrayerMonth(day: "2027-01-01").days(start: "2026-12-01", clock: clock) {
            $0 == "2027-01-01" ? .these([.fajr]) : .these([])
        }
        let today = try XCTUnwrap(days.first { $0.key == "2027-01-01" })
        XCTAssertTrue(today.isToday)
        XCTAssertEqual(days.count(where: \.isToday), 1)
        XCTAssertTrue(clock.over.isEmpty)
        XCTAssertEqual(clock.begun, Set(Prayer.allCases))
    }

    // MARK: A new day here

    func testOnlyThoseWhoAreStillOnTheOldDayStartAgain() {
        let london = friend([.fajr], today: "2026-12-29"), newYork = friend([.fajr], today: "2026-12-28")
        XCTAssertEqual(london.on("2026-12-29"), london)
        XCTAssertEqual(newYork.on("2026-12-29").completedToday, [])
        XCTAssertNil(newYork.on("2026-12-29").today)
        XCTAssertEqual(friend([.fajr]).on("2026-12-29").completedToday, [], "an older server")
    }
}
