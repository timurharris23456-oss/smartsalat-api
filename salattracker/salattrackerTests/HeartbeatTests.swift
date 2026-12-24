//
//  HeartbeatTests.swift
//  salattrackerTests
//
//  The heartbeat's numbers, when it beats and when it must not, and that it never
//  depends on an engine iOS may have stopped.
//

import CoreHaptics
import XCTest
@testable import salattracker

/// Stands in for the phone's haptics and writes down what it was asked to do.
private nonisolated final class FakeHaptics: HeartbeatOutput, @unchecked Sendable {
    enum Event: Equatable { case start, beat, stop, knock }
    var events: [Event] = []
    var starts = true
    /// How many beats in a row fail, as when iOS stopped the engine unnoticed.
    var failingBeats = 0
    var lastBeat: Date?
    var onStop: (@Sendable () -> Void)?

    func start() throws {
        events.append(.start)
        if !starts { throw CHHapticError(.notSupported) }
    }
    func beat() throws {
        events.append(.beat)
        lastBeat = Date()
        guard failingBeats > 0 else { return }
        failingBeats -= 1
        throw CHHapticError(.engineNotRunning)
    }
    func stop() { events.append(.stop) }
    func knock() { events.append(.knock) }
}

@MainActor
final class HeartbeatTests: XCTestCase {
    private let queue = DispatchQueue(label: "HeartbeatTests")
    private let haptics = FakeHaptics()
    private lazy var heartbeat = Heartbeat(output: haptics, queue: queue)

    /// Everything asked of the phone so far.
    private var felt: [FakeHaptics.Event] { queue.sync { haptics.events } }

    /// For the tests that aren't about waiting.
    private let now = Date(timeIntervalSinceReferenceDate: 0)

    private func wait(_ seconds: TimeInterval) {
        let done = expectation(description: "waited")
        queue.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: 5)
    }

    private func beatNow() {
        heartbeat.beat(at: now)
        wait(0.05)
    }

    private func iOSStopsTheEngine() { haptics.onStop?() }

    // MARK: The numbers

    func testTwoBeatsOfAHitAndABuzzEach() throws {
        let events = HeartbeatPattern.events
        XCTAssertEqual(events.map(\.type), [.hapticTransient, .hapticContinuous,
                                            .hapticTransient, .hapticContinuous])
        XCTAssertEqual(events.map(\.relativeTime), [0, 0, 0.22, 0.22])
        XCTAssertEqual(events[1].duration, 0.12)
        XCTAssertEqual(events[3].duration, 0.14)

        func values(_ id: CHHapticEvent.ParameterID) -> [Float?] {
            events.map { event in event.eventParameters.first { $0.parameterID == id }?.value }
        }
        XCTAssertEqual(values(.hapticIntensity), [1.0, 1.0, 1.0, 0.9])
        XCTAssertEqual(values(.hapticSharpness), [0.6, 0.4, 0.5, 0.3])
        XCTAssertEqual(HeartbeatPattern.impactIntensity, 1.0)
        XCTAssertNoThrow(try CHHapticPattern(events: events, parameters: []))
    }

    func testTheBeatsStayApart() {
        let beats = HeartbeatPattern.beats
        XCTAssertGreaterThanOrEqual(beats[1].start - (beats[0].start + beats[0].buzzLength), 0.08)
        // Neither buzz fades in or lingers.
        for buzz in HeartbeatPattern.events where buzz.type == .hapticContinuous {
            for id in [CHHapticEvent.ParameterID.attackTime, .releaseTime] {
                XCTAssertEqual(buzz.eventParameters.first { $0.parameterID == id }?.value, 0)
            }
        }
    }

    // MARK: The engine

    func testPreparedAheadItOnlyHasToBeat() {
        heartbeat.prepare()
        heartbeat.prepare()
        XCTAssertEqual(felt, [.start])
        beatNow()
        XCTAssertEqual(felt, [.start, .beat])
    }

    func testPreparingAndRestingAreNeverFelt() {
        heartbeat.prepare()
        heartbeat.rest()
        heartbeat.rest()
        XCTAssertEqual(felt, [.start, .stop])
    }

    func testUnpreparedItStillBeats() {
        beatNow()
        XCTAssertEqual(felt, [.start, .beat])
    }

    func testStoppedByIOSItIsStartedAgain() {
        heartbeat.prepare()
        iOSStopsTheEngine()                 // a call, or the app was left
        XCTAssertEqual(felt, [.start])
        heartbeat.prepare()                 // back on the page
        XCTAssertEqual(felt, [.start, .start])
        iOSStopsTheEngine()                 // and again, with the spark in the air
        beatNow()
        XCTAssertEqual(felt, [.start, .start, .start, .beat])
    }

    func testStoppedUnnoticedItIsStartedAgainAndBeatsOnce() {
        heartbeat.prepare()
        haptics.failingBeats = 1
        beatNow()
        XCTAssertEqual(felt, [.start, .beat, .start, .beat])
    }

    func testAfterRestingItIsStartedAgain() {
        heartbeat.prepare()
        heartbeat.rest()
        beatNow()
        XCTAssertEqual(felt, [.start, .stop, .start, .beat])
    }

    // MARK: The moment

    func testItWaitsForTheLanding() throws {
        let landing = Date().addingTimeInterval(0.3)
        heartbeat.beat(at: landing)
        XCTAssertEqual(felt, [.start])      // ready, but not felt yet
        wait(0.4)
        XCTAssertEqual(felt, [.start, .beat])
        let late = try XCTUnwrap(queue.sync { haptics.lastBeat }).timeIntervalSince(landing)
        XCTAssertGreaterThanOrEqual(late, -0.002)
        XCTAssertLessThan(late, 0.05)
    }

    func testCalledOffInTheAirItIsNotFelt() {
        for callOff in [heartbeat.callOff, heartbeat.rest] {
            heartbeat.beat(at: Date().addingTimeInterval(0.1))
            callOff()
            wait(0.2)
            XCTAssertFalse(felt.contains(.beat))
            XCTAssertFalse(felt.contains(.knock))
        }
    }

    func testANewSparkTakesThePlaceOfTheOldOne() {
        heartbeat.beat(at: Date().addingTimeInterval(0.1))
        heartbeat.beat(at: Date().addingTimeInterval(0.15))
        wait(0.3)
        XCTAssertEqual(felt, [.start, .beat])
    }

    // MARK: Without Core Haptics

    func testWithoutCoreHapticsItKnocksInstead() {
        haptics.starts = false
        heartbeat.prepare()
        XCTAssertFalse(felt.contains(.knock))
        beatNow()
        XCTAssertEqual(felt.filter { $0 == .knock }.count, 1)
        XCTAssertFalse(felt.contains(.beat))
    }

    func testIfItKeepsFailingItKnocksInsteadAndTriesAgainNextTime() {
        haptics.failingBeats = 2
        beatNow()
        XCTAssertEqual(felt, [.start, .beat, .start, .beat, .knock])
        beatNow()
        XCTAssertEqual(felt, [.start, .beat, .start, .beat, .knock, .start, .beat])
    }

    // MARK: Which moments have a heartbeat

    private let fajr = SparkSource(prayer: .fajr, place: .row)
    private let isha = SparkSource(prayer: .isha, place: .bubble)
    private let tap = Date(timeIntervalSinceReferenceDate: 500)

    private func afterTheFirstPrayer() -> StreakCounter {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, at: tap)
        return counter
    }

    func testTheFirstPrayerOfTheDayHasOneOnTheLanding() throws {
        var counter = StreakCounter(42)
        XCTAssertNil(counter.pulse)
        counter.update(to: 43, tapped: fajr, at: tap)
        let pulse = try XCTUnwrap(counter.pulse)
        XCTAssertEqual(pulse.moment, tap.addingTimeInterval(SparkTiming.landing))
        // The same one to the end, so it is never felt twice.
        counter.land(pulse.id)
        XCTAssertEqual(counter.pulse, pulse)
        counter.burnOut(pulse.id)
        XCTAssertEqual(counter.pulse, pulse)
        counter.finish(pulse.id)
        XCTAssertNil(counter.pulse)
    }

    func testTheOtherPrayersHaveNone() throws {
        var counter = afterTheFirstPrayer()
        let pulse = try XCTUnwrap(counter.pulse)
        counter.update(to: 43, tapped: isha)        // with the spark still in the air
        XCTAssertEqual(counter.pulse, pulse)
        counter.land(pulse.id)
        counter.finish(pulse.id)
        counter.update(to: 43, tapped: isha)
        XCTAssertNil(counter.pulse)
    }

    func testCancelledInTheAirThereIsNone() {
        let cancellations: [(inout StreakCounter) -> Void] = [
            { $0.interrupt() },                     // tab changed, app left, chip scrolled away
            { $0.update(to: 42) },                  // unmarked
            { $0.hold() },                          // History opened
        ]
        for cancel in cancellations {
            var counter = afterTheFirstPrayer()
            cancel(&counter)
            XCTAssertNil(counter.pulse)
        }
    }

    func testMarkedAgainItIsANewOne() throws {
        var counter = afterTheFirstPrayer()
        let first = try XCTUnwrap(counter.pulse)
        counter.update(to: 42)
        counter.update(to: 43, tapped: fajr, at: tap)
        XCTAssertNotEqual(try XCTUnwrap(counter.pulse), first)
    }

    func testUnmarkingHistoryAndOtherDevicesHaveNone() {
        var counter = StreakCounter(43)
        counter.update(to: 42)                      // unmarked
        XCTAssertNil(counter.pulse)
        counter.update(to: 43)                      // marked on another device
        XCTAssertNil(counter.pulse)
        counter.hold()
        counter.update(to: 50)                      // a day fixed in History
        counter.release()
        XCTAssertNil(counter.pulse)
    }

    func testWithReduceMotionItIsFeltAsTheNumberRolls() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, style: .calm, at: tap)
        XCTAssertEqual(counter.shown, 43)
        XCTAssertEqual(counter.pulse?.moment, tap)
    }

    func testWithTheChipOutOfSightThereIsNone() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, style: .plain)
        XCTAssertNil(counter.pulse)
    }
}
