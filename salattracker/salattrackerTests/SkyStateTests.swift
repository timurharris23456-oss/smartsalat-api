//
//  SkyStateTests.swift
//  salattrackerTests
//
//  Pure tests for SkyModel.state — which sky/hero shows across the day.
//

import XCTest
@testable import salattracker

@MainActor
final class SkyStateTests: XCTestCase {

    // A fixed day of prayer times, all on 2026-12-20, in UTC for stable math.
    private let cal = Calendar(identifier: .gregorian)
    private var day: DateComponents {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 20
        c.timeZone = TimeZone(identifier: "UTC")
        return c
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        var c = day
        c.hour = hour; c.minute = minute
        var calendar = cal
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: c)!
    }

    // Fajr 06:00, sunrise 07:15, Dhuhr 12:00, Asr 14:30, Maghrib 17:00, Isha 18:30.
    private var times: [Prayer: Date] {
        [.fajr: at(6), .dhuhr: at(12), .asr: at(14, 30),
         .maghrib: at(17), .isha: at(18, 30)]
    }
    private var sunrise: Date { at(7, 15) }
    private var tomorrowFajr: Date {
        var c = day; c.day = 21; c.hour = 6
        var calendar = cal; calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: c)!
    }

    private func state(now: Date, marked: Set<Prayer> = []) -> SkyState {
        SkyModel.state(now: now, times: times, sunrise: sunrise,
                       tomorrowFajr: tomorrowFajr, marked: marked)
    }

    // Before Fajr: the hero looks ahead to Fajr under a dawn sky.
    func testBeforeFajr() {
        let s = state(now: at(4))
        XCTAssertEqual(s.phase, .fajr)
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .fajr)
        XCTAssertEqual(s.countdownTo, times[.fajr])
    }

    // In the Fajr window, Fajr not yet marked: "TIME FOR Fajr", ends at sunrise.
    func testFajrWindowUnmarked() {
        let s = state(now: at(6, 30))
        XCTAssertEqual(s.phase, .fajr)
        XCTAssertEqual(s.mode, .current)
        XCTAssertEqual(s.prayer, .fajr)
        XCTAssertEqual(s.countdownTo, sunrise)
    }

    // After sunrise, before Dhuhr, Fajr marked: no current window → next is Dhuhr.
    func testMidMorningNextDhuhr() {
        let s = state(now: at(9), marked: [.fajr])
        XCTAssertEqual(s.phase, .dhuhr)
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .dhuhr)
        XCTAssertEqual(s.countdownTo, times[.dhuhr])
    }

    /// The tutorial: "The prayer that's now or coming up next glows orange, until you
    /// mark Isha." Every five minutes of the day, with everything that can be marked by then.
    func testWhatTheTutorialSaysAboutTheOrangeGlow() throws {
        let step = try XCTUnwrap(OnboardingCoordinator().steps.first { $0.spotlight == .prayer })
        XCTAssertTrue(step.message.hasSuffix("The prayer that's now or coming up next glows orange, until you mark Isha."))
        for minute in stride(from: 0, to: 24 * 60, by: 5) {
            let now = at(0, minute)
            let begun = Prayer.allCases.filter { times[$0]! <= now }
            for choice in 0..<(1 << begun.count) {
                let marked = Set(begun.enumerated().filter { choice & (1 << $0.offset) != 0 }.map(\.element))
                let s = state(now: now, marked: marked)
                // Glows in the list only if it's today's, as in SkyTrackerBody.featured.
                let glowing = s.prayer.flatMap { s.prayerTime == times[$0] ? $0 : nil }
                XCTAssertEqual(glowing == nil, marked.contains(.isha), "minute \(minute), \(marked)")
                guard let glowing else { continue }
                let isNow = begun.last == glowing && !(glowing == .fajr && now >= sunrise)
                let isNext = glowing == Prayer.allCases.first { times[$0]! > now }
                XCTAssertTrue(isNow || isNext, "\(glowing) at minute \(minute), \(marked)")
                XCTAssertFalse(marked.contains(glowing))
            }
        }
    }

    // In the Dhuhr window, unmarked: "TIME FOR Dhuhr", ends at Asr.
    func testDhuhrWindowUnmarked() {
        let s = state(now: at(13), marked: [.fajr])
        XCTAssertEqual(s.phase, .dhuhr)
        XCTAssertEqual(s.mode, .current)
        XCTAssertEqual(s.prayer, .dhuhr)
        XCTAssertEqual(s.countdownTo, times[.asr])
    }

    // In the Asr window but Asr already marked: fall through to next (Maghrib).
    func testCurrentMarkedFallsToNext() {
        let s = state(now: at(15), marked: [.fajr, .dhuhr, .asr])
        XCTAssertEqual(s.phase, .maghrib)
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .maghrib)
        XCTAssertEqual(s.countdownTo, times[.maghrib])
    }

    // All five marked, any time: celebrate, point at tomorrow's Fajr.
    func testAllDone() {
        let s = state(now: at(19), marked: Set(Prayer.allCases))
        XCTAssertEqual(s.phase, .allDone)
        XCTAssertEqual(s.mode, .allDone)
        XCTAssertNil(s.prayer)
        XCTAssertEqual(s.countdownTo, tomorrowFajr)
        XCTAssertEqual(s.prayerTime, tomorrowFajr)
    }

    // After Isha, Isha unmarked: Isha's window runs to the rollover → "TIME FOR".
    func testAfterIshaUnmarked() {
        let s = state(now: at(21), marked: [.fajr, .dhuhr, .asr, .maghrib])
        XCTAssertEqual(s.phase, .isha)
        XCTAssertEqual(s.mode, .current)
        XCTAssertEqual(s.prayer, .isha)
        XCTAssertEqual(s.countdownTo, tomorrowFajr)
    }

    // After Isha, Isha marked but an earlier prayer was missed (4/5): the day
    // isn't complete and nothing is upcoming today → look to tomorrow's Fajr.
    func testAfterIshaMarkedButIncomplete() {
        let s = state(now: at(21), marked: [.dhuhr, .asr, .maghrib, .isha])
        XCTAssertEqual(s.phase, .fajr)
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .fajr)
        XCTAssertEqual(s.prayerTime, tomorrowFajr)
    }

    // Missing times (not computed yet): neutral Fajr placeholder, no crash.
    func testMissingTimes() {
        let s = SkyModel.state(now: at(10), times: [:], sunrise: nil,
                               tomorrowFajr: nil, marked: [])
        XCTAssertEqual(s.phase, .fajr)
        XCTAssertEqual(s.mode, .next)
    }

    // Minutes after midnight a new day has begun: its Fajr is next, and nothing
    // from yesterday (not even an unmarked Isha) is treated as current.
    func testJustAfterMidnight() {
        let s = state(now: at(0, 5))
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .fajr)
        XCTAssertEqual(s.countdownTo, times[.fajr])
    }

    // On the exact minute a prayer starts, it is current.
    func testExactlyAtAPrayerTime() {
        let s = state(now: at(17), marked: [.fajr, .dhuhr, .asr])
        XCTAssertEqual(s.mode, .current)
        XCTAssertEqual(s.prayer, .maghrib)
        XCTAssertEqual(s.countdownTo, times[.isha])
    }

    // After sunrise an unmarked Fajr is over: the hero looks ahead to Dhuhr.
    func testMissedFajrAfterSunrise() {
        let s = state(now: at(7, 15))
        XCTAssertEqual(s.mode, .next)
        XCTAssertEqual(s.prayer, .dhuhr)
    }

    // The rows draw AM/PM smaller, whatever kind of space the system puts there.
    func testTrackerTimeSplitsOffThePeriod() {
        let parts = trackerTime(at(17, 2), in: TimeZone(identifier: "UTC")!)
        XCTAssertFalse(parts.clock.contains(where: \.isWhitespace))
        XCTAssertTrue(parts.clock.hasSuffix("02"))
        if parts.clock == "5:02" { XCTAssertEqual(parts.period, "PM") }   // 12-hour locales
        XCTAssertEqual(trackerTime(nil, in: .current).clock, "--:--")
    }
}
