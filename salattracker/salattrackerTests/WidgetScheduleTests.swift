//
//  WidgetScheduleTests.swift
//  salattrackerTests
//
//  "Which prayer is next" for the widget timelines, across the day and after
//  Isha (→ tomorrow's Fajr).
//

import XCTest
@testable import salattracker

@MainActor
final class WidgetScheduleTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private func t(_ hour: Double) -> Date { base.addingTimeInterval(hour * 3600) }

    private var today: [Prayer: Date] {
        [.fajr: t(5), .dhuhr: t(12), .asr: t(15), .maghrib: t(17), .isha: t(19)]
    }
    private var tomorrowFajr: Date { t(29) } // next day 05:00

    private func next(_ hour: Double) -> ScheduledPrayer? {
        WidgetSchedule.next(now: t(hour), today: today, tomorrowFajr: tomorrowFajr)
    }

    func testBeforeFajr() {
        XCTAssertEqual(next(4)?.prayer, .fajr)
        XCTAssertEqual(next(4)?.time, t(5))
    }

    func testBetweenPrayers() {
        XCTAssertEqual(next(5.5)?.prayer, .dhuhr)
        XCTAssertEqual(next(12.5)?.prayer, .asr)
        XCTAssertEqual(next(15.5)?.prayer, .maghrib)
        XCTAssertEqual(next(17.5)?.prayer, .isha)
    }

    func testExactlyAtPrayerTimeAdvancesToNext() {
        // At Dhuhr's exact time, Dhuhr is current, so "next" is Asr.
        XCTAssertEqual(next(12)?.prayer, .asr)
    }

    func testAfterIshaRollsToTomorrowFajr() {
        let n = next(19.5)
        XCTAssertEqual(n?.prayer, .fajr)
        XCTAssertEqual(n?.time, tomorrowFajr)
    }

    func testAfterIshaWithoutTomorrowReturnsNil() {
        XCTAssertNil(WidgetSchedule.next(now: t(20), today: today, tomorrowFajr: nil))
    }

    // MARK: Tomorrow's Fajr

    func testOnlyFajrAfterIshaIsTomorrow() {
        XCTAssertEqual(next(4)?.isTomorrow, false)       // this morning's Fajr
        XCTAssertEqual(next(18.9)?.isTomorrow, false)    // Isha
        XCTAssertEqual(next(19)?.isTomorrow, true)       // Isha's time has come
        XCTAssertEqual(next(23.9)?.isTomorrow, true)
    }

    // After midnight the same Fajr is today's: "NEXT", not "TOMORROW".
    func testFajrIsNextAgainAfterMidnight() {
        let newDay = today.mapValues { $0.addingTimeInterval(24 * 3600) }
        let n = WidgetSchedule.next(now: t(24), today: newDay, tomorrowFajr: t(53))
        XCTAssertEqual(n, ScheduledPrayer(prayer: .fajr, time: tomorrowFajr))
        XCTAssertEqual(n?.isTomorrow, false)
    }

    // MARK: When the widgets change

    private func dates(from hour: Double, days: Int = 1, sunrise: Double? = nil, midnight: Double? = nil) -> [Date] {
        let all = (0..<days).map { day in
            WidgetSchedule.Day(times: today.mapValues { $0.addingTimeInterval(Double(day) * 24 * 3600) },
                               sunrise: sunrise.map { t($0 + Double(day) * 24) })
        }
        return WidgetSchedule.refreshDates(now: t(hour), days: all, midnight: midnight.map { t($0) })
    }

    func testRefreshAtEachRemainingPrayer() {
        let dates = dates(from: 6)
        XCTAssertTrue(Set([t(12), t(15), t(17), t(19)]).isSubset(of: dates))
        XCTAssertFalse(dates.contains(t(5)))
        XCTAssertEqual(dates, dates.sorted())
    }

    // The countdown moves up beside the name once it is short.
    func testRefreshWhenACountdownGetsShort() {
        XCTAssertEqual(dates(from: 17.5), [t(18).addingTimeInterval(60), t(19)])
    }

    // Fajr's sky ends at sunrise, not at the next prayer.
    func testRefreshAtSunrise() {
        XCTAssertTrue(dates(from: 5.5, sunrise: 6.5).contains(t(6.5)))
        XCTAssertFalse(dates(from: 7, sunrise: 6.5).contains(t(6.5)))
    }

    // The new day starts at midnight, so the widgets need an entry there too —
    // otherwise yesterday's checks stay up until Fajr.
    func testRefreshAtMidnightAndThroughTheNextDay() {
        let dates = dates(from: 20, days: 2, sunrise: 6.5, midnight: 24)
        XCTAssertEqual(dates.first, t(24))
        XCTAssertTrue(Set([t(29), t(30.5), t(36), t(39), t(41), t(43)]).isSubset(of: dates))
        XCTAssertEqual(dates.last, t(43))
    }

    func testEachMomentOnlyOnce() {
        // "Midnight" on the same moment as a prayer.
        let dates = dates(from: 0, days: 2, midnight: 29)
        XCTAssertEqual(dates.count, Set(dates).count)
    }
}
