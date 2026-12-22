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

    func testRefreshDatesAreRemainingPrayersThenTomorrow() {
        let dates = WidgetSchedule.refreshDates(now: t(6), today: today, tomorrowFajr: tomorrowFajr)
        XCTAssertEqual(dates, [t(12), t(15), t(17), t(19), t(29)])
    }

    func testRefreshDatesLateInDayIsJustTomorrow() {
        let dates = WidgetSchedule.refreshDates(now: t(20), today: today, tomorrowFajr: tomorrowFajr)
        XCTAssertEqual(dates, [t(29)])
    }

    // The new day starts at midnight, so the widgets need an entry there too —
    // otherwise yesterday's checks stay up until Fajr.
    func testRefreshDatesIncludeMidnight() {
        let dates = WidgetSchedule.refreshDates(now: t(20), today: today, tomorrowFajr: tomorrowFajr,
                                                midnight: t(24))
        XCTAssertEqual(dates, [t(24), t(29)])
    }
}
