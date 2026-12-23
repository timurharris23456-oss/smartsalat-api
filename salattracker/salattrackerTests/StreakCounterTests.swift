//
//  StreakCounterTests.swift
//  salattrackerTests
//
//  The number on the streak chip: it waits for the spark, and is never wrong
//  afterwards, whatever interrupts it. Plus the path the spark takes.
//

import XCTest
@testable import salattracker

@MainActor
final class StreakCounterTests: XCTestCase {
    private let row = SparkSource(prayer: .fajr, place: .row)
    private let bubble = SparkSource(prayer: .isha, place: .bubble)

    /// A counter at 42 whose first prayer of the day has just been marked.
    private func flying(from source: SparkSource? = nil) throws -> (StreakCounter, id: Int) {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: source ?? row)
        return (counter, try XCTUnwrap(counter.play?.id))
    }

    // MARK: The normal run

    func testTheOldNumberStaysUntilTheSparkLands() throws {
        var (counter, id) = try flying()
        XCTAssertEqual(counter.actual, 43)
        XCTAssertEqual(counter.shown, 42)
        XCTAssertEqual(counter.landings, 0)

        counter.land(id)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.landings, 1)
        XCTAssertEqual(counter.glows, 1)
        XCTAssertEqual(counter.raises, 1)
    }

    func testItRemembersWhichCheckWasTapped() throws {
        XCTAssertEqual(try flying(from: row).0.play?.source, row)
        XCTAssertEqual(try flying(from: bubble).0.play?.source, bubble)
    }

    func testTheMilestonePromptWaitsForTheWholeAnimation() throws {
        var (counter, id) = try flying()
        XCTAssertNil(counter.settled)
        counter.land(id)
        XCTAssertNil(counter.settled)
        counter.burnOut(id)
        XCTAssertNil(counter.settled)
        XCTAssertEqual(counter.play?.hasSpark, false)
        counter.finish(id)
        XCTAssertEqual(counter.settled, 43)
    }

    func testMarkingMorePrayersWhileItFliesChangesNothing() throws {
        var (counter, id) = try flying()
        let before = counter
        counter.update(to: 43, tapped: bubble)      // same streak: one prayer a day keeps it
        XCTAssertEqual(counter, before)
        counter.land(id)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.landings, 1)
    }

    // MARK: Unmarking

    func testUnmarkingRollsBackWithoutASpark() throws {
        var (counter, id) = try flying()
        counter.land(id)
        counter.finish(id)
        counter.update(to: 42, tapped: nil)
        XCTAssertEqual(counter.shown, 42)
        XCTAssertNil(counter.play)
        XCTAssertEqual(counter.landings, 1)
        XCTAssertEqual(counter.raises, 1)
    }

    func testUnmarkingInMidAirCallsTheSparkOff() throws {
        var (counter, id) = try flying()
        counter.update(to: 42)
        XCTAssertEqual(counter.shown, 42)
        XCTAssertNil(counter.play)
        // Its landing, if it still comes, is ignored.
        counter.land(id)
        XCTAssertEqual(counter.shown, 42)
        XCTAssertEqual(counter.landings, 0)
    }

    func testMarkingAndUnmarkingQuicklyLeavesOneSparkAndTheRightNumber() {
        var counter = StreakCounter(42)
        var old: [Int] = []
        for _ in 0..<5 {
            counter.update(to: 43, tapped: row)
            old.append(counter.play!.id)
            counter.update(to: 42)
        }
        counter.update(to: 43, tapped: bubble)
        let current = counter.play!.id
        XCTAssertFalse(old.contains(current))
        XCTAssertEqual(counter.shown, 42)

        for id in old { counter.land(id); counter.burnOut(id); counter.finish(id) }
        XCTAssertEqual(counter.shown, 42)
        XCTAssertEqual(counter.play?.id, current)

        counter.land(current)
        counter.land(current)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.landings, 1)
    }

    func testRemarkingWhileTheChipStillGlowsStartsAgainFromTheOldNumber() throws {
        var (counter, id) = try flying()
        counter.land(id)
        counter.update(to: 42)
        counter.update(to: 43, tapped: row)
        XCTAssertEqual(counter.shown, 42)
        XCTAssertNotEqual(counter.play?.id, id)
        counter.finish(id)
        XCTAssertNotNil(counter.play)
    }

    // MARK: Interruptions

    func testAnInterruptionShowsTheNewNumberAtOnce() throws {
        var (counter, id) = try flying()
        counter.interrupt()
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.settled, 43)
        XCTAssertEqual(counter.landings, 0)
        counter.land(id)
        XCTAssertEqual(counter.landings, 0)
    }

    func testInterruptingAtRestDoesNothing() {
        var counter = StreakCounter(42)
        counter.interrupt()
        XCTAssertEqual(counter, StreakCounter(42))
    }

    func testAChipOutOfSightJustGetsTheNumber() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: row, style: .plain)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertNil(counter.play)
        XCTAssertEqual(counter.glows, 0)
        XCTAssertEqual(counter.raises, 1)
    }

    // MARK: Other ways the streak changes

    func testAChangeFromAnotherDeviceHasNoSpark() {
        var counter = StreakCounter(3)
        counter.update(to: 9)
        XCTAssertEqual(counter.shown, 9)
        XCTAssertNil(counter.play)
        XCTAssertEqual(counter.raises, 0)
    }

    func testFixingADayInHistoryShowsOnceItHasClosed() {
        var counter = StreakCounter(3)
        counter.hold()
        counter.update(to: 46)
        XCTAssertEqual(counter.shown, 3)
        XCTAssertNil(counter.settled)
        counter.release()
        XCTAssertEqual(counter.shown, 46)
        XCTAssertEqual(counter.settled, 46)
        XCTAssertNil(counter.play)
        XCTAssertEqual(counter.landings, 0)
    }

    func testOpeningHistoryInMidAirKeepsTheRightNumber() throws {
        var (counter, id) = try flying()
        counter.hold()
        XCTAssertEqual(counter.shown, 43)
        counter.land(id)
        counter.update(to: 42)          // today unmarked in History
        XCTAssertEqual(counter.shown, 43)
        counter.release()
        XCTAssertEqual(counter.shown, 42)
    }

    // MARK: Reduce Motion

    func testReduceMotionGlowsWithoutASparkOrAWait() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: row, style: .calm)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.play?.hasSpark, false)
        XCTAssertEqual(counter.landings, 0)
        XCTAssertEqual(counter.glows, 1)
        XCTAssertNil(counter.settled)
        counter.finish(counter.play!.id)
        XCTAssertEqual(counter.settled, 43)
    }

    /// Any order of events at all: at rest, the chip shows the saved streak.
    func testNoOrderOfEventsLeavesAWrongNumber() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            var counter = StreakCounter(10)
            var ids: [Int] = [], log: [Int] = []
            for _ in 0..<14 {
                let event = Int.random(in: 0...8, using: &random)
                log.append(event)
                switch event {
                case 0, 1: counter.update(to: 11, tapped: [row, bubble].randomElement()!)
                case 2: counter.update(to: 10)
                case 3: counter.update(to: 11, tapped: row, style: [.calm, .plain].randomElement()!)
                case 4: if let id = ids.randomElement() { counter.land(id) }
                case 5: if let id = ids.randomElement() { counter.burnOut(id); counter.finish(id) }
                case 6: counter.interrupt()
                case 7: counter.hold()
                default: counter.release()
                }
                if let id = counter.play?.id { ids.append(id) }
                let isWaiting = counter.play?.stage == .flying || counter.isHeld
                if !isWaiting { XCTAssertEqual(counter.shown, counter.actual, "\(log)") }
            }
            counter.release()
            counter.interrupt()
            XCTAssertEqual(counter.shown, counter.actual, "\(log)")
        }
    }

    // MARK: The rolling digits

    /// What the wheels read, left to right, when nothing is moving.
    private func digits(_ value: Double) -> [Double] {
        (0..<RollingNumber.places(in: value)).reversed()
            .map { RollingNumber.position(of: $0, in: value).truncatingRemainder(dividingBy: 10) }
    }

    func testTheWheelsReadTheNumber() {
        XCTAssertEqual(digits(0), [0])
        XCTAssertEqual(digits(7), [7])
        XCTAssertEqual(digits(43), [4, 3])
        XCTAssertEqual(digits(100), [1, 0, 0])
        XCTAssertEqual(digits(365), [3, 6, 5])
    }

    func testOnlyTheDigitsThatChangeTurn() {
        XCTAssertEqual(digits(42.5), [4, 2.5])
        XCTAssertEqual(digits(39.5), [3.5, 9.5])
        XCTAssertEqual(digits(9.25), [0.25, 9.25])
        XCTAssertEqual(digits(199.5), [1.5, 9.5, 9.5])
        XCTAssertEqual(digits(-0.01), [0])          // a spring may swing past zero
    }

    // MARK: The path

    /// Rough places for a check and the flame on phones from the SE to the Pro Max.
    private var flights: [(name: String, width: CGFloat, flight: SparkFlight)] {
        [CGFloat(375), 390, 402, 440].flatMap { width in
            let flame = CGPoint(x: width - 128, y: 80)
            return [("first row", CGPoint(x: width - 48, y: 500)),
                    ("last row", CGPoint(x: width - 48, y: 830)),
                    ("first bubble", CGPoint(x: 50, y: 345)),
                    ("middle bubble", CGPoint(x: width / 2, y: 345)),
                    ("last bubble", CGPoint(x: width - 50, y: 345))]
                .map { ("\($0.0) at \(Int(width))", width, SparkFlight(from: $0.1, to: flame)) }
        }
    }

    func testItLeavesTheCheckAndLandsOnTheFlame() {
        for (name, _, flight) in flights {
            XCTAssertEqual(flight.position(after: -1), flight.start, name)
            XCTAssertEqual(flight.position(after: 0), flight.start, name)
            let landed = flight.position(after: SparkTiming.flight)
            XCTAssertEqual(landed.x, flight.end.x, accuracy: 0.01, name)
            XCTAssertEqual(landed.y, flight.end.y, accuracy: 0.01, name)
            XCTAssertEqual(flight.position(after: 5), landed, name)
        }
    }

    func testItBowsLeftAndStaysOnScreen() {
        for (name, width, flight) in flights {
            let points = (0...60).map { flight.point(CGFloat($0) / 60) }
            // Out to the left first, if only a little where there is no room.
            XCTAssertLessThan(points[2].x, flight.start.x, name)
            for point in points {
                XCTAssertGreaterThan(point.x, 20, name)
                XCTAssertLessThan(point.x, width - 20, name)
                XCTAssertGreaterThan(point.y, 60, name)
                XCTAssertTrue(flight.bounds.contains(point), name)
            }
            // It only ever climbs, and comes into the flame from below.
            for (a, b) in zip(points, points.dropFirst()) { XCTAssertLessThan(b.y, a.y, name) }
        }
    }

    func testItSpeedsUpAndSlowsDown() {
        let flight = flights[0].flight
        func step(_ a: Double, _ b: Double) -> CGFloat {
            let p = flight.position(after: a * SparkTiming.flight), q = flight.position(after: b * SparkTiming.flight)
            return hypot(q.x - p.x, q.y - p.y)
        }
        XCTAssertGreaterThan(step(0.45, 0.55), 3 * step(0, 0.1))
        XCTAssertGreaterThan(step(0.45, 0.55), 3 * step(0.9, 1))
    }
}
