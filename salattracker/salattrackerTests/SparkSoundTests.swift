//
//  SparkSoundTests.swift
//  salattrackerTests
//
//  When the whoosh plays and when it must not: only with a flying spark, only with
//  the switch on, never in a call, never twice at once, and never in the way.
//

import AVFoundation
import XCTest
@testable import salattracker

/// Stands in for the phone's speaker and writes down what it was asked to do.
private nonisolated final class FakeSpeaker: SparkSoundOutput, @unchecked Sendable {
    enum Event: Equatable { case load, start(Date), fade, stop }
    var events: [Event] = []
    var loads = true
    var starts = true
    var isOnCall = false

    func load() throws {
        events.append(.load)
        if !loads { throw CocoaError(.fileNoSuchFile) }
    }
    func start(at liftOff: Date) -> Bool {
        events.append(.start(liftOff))
        return starts
    }
    func fade(over seconds: TimeInterval) { events.append(.fade) }
    func stop() { events.append(.stop) }
}

@MainActor
final class SparkSoundTests: XCTestCase {
    private let queue = DispatchQueue(label: "SparkSoundTests")
    private let speaker = FakeSpeaker()
    private let liftOff = Date(timeIntervalSinceReferenceDate: 1000)
    private lazy var sound = SparkSound(output: speaker, isOn: { true }, queue: queue)

    /// Everything asked of the speaker so far.
    private var heard: [FakeSpeaker.Event] { queue.sync { speaker.events } }

    private func waitForTheFade() {
        let done = expectation(description: "faded")
        queue.asyncAfter(deadline: .now() + SparkSound.fadeOut + 0.05) { done.fulfill() }
        wait(for: [done], timeout: 2)
    }

    // MARK: Playing it

    func testItStartsWhenTheSparkLiftsOff() {
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load, .start(liftOff)])
    }

    func testLoadedAheadItOnlyHasToStart() {
        sound.prepare()
        sound.prepare()
        XCTAssertEqual(heard, [.load])
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load, .start(liftOff)])
    }

    func testCutShortItFadesAndThenStops() {
        sound.play(at: liftOff)
        sound.end()
        XCTAssertEqual(heard, [.load, .start(liftOff), .fade])
        waitForTheFade()
        XCTAssertEqual(heard, [.load, .start(liftOff), .fade, .stop])
    }

    func testEndingWithNothingPlayingDoesNothing() {
        sound.end()
        sound.play(at: liftOff)
        sound.end()
        sound.end()
        waitForTheFade()
        sound.end()
        XCTAssertEqual(heard, [.load, .start(liftOff), .fade, .stop])
    }

    func testNeverTwoAtOnce() {
        let next = liftOff.addingTimeInterval(1)
        sound.play(at: liftOff)
        sound.play(at: next)
        XCTAssertEqual(heard, [.load, .start(liftOff), .stop, .start(next)])
    }

    func testAnOldFadeNeverSilencesANewFlight() {
        let next = liftOff.addingTimeInterval(1)
        sound.play(at: liftOff)
        sound.end()
        sound.play(at: next)            // before the fade is over
        waitForTheFade()
        XCTAssertEqual(heard, [.load, .start(liftOff), .fade, .stop, .start(next)])
    }

    // MARK: Keeping quiet

    func testSwitchedOffItIsNotEvenLoaded() {
        let sound = SparkSound(output: speaker, isOn: { false }, queue: queue)
        sound.prepare()
        sound.play(at: liftOff)
        sound.end()
        XCTAssertEqual(heard, [])
    }

    func testNotDuringACall() {
        speaker.isOnCall = true
        sound.prepare()
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load])
        queue.sync { speaker.isOnCall = false }
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load, .start(liftOff)])
    }

    func testIfItCannotLoadItStaysQuietAndTriesAgainNextTime() {
        speaker.loads = false
        sound.prepare()
        sound.play(at: liftOff)
        sound.end()
        XCTAssertEqual(heard, [.load, .load])
        queue.sync { speaker.loads = true }
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load, .load, .load, .start(liftOff)])
    }

    func testIfItCannotStartItIsLoadedAfresh() {
        speaker.starts = false
        sound.play(at: liftOff)
        sound.end()                     // nothing to fade
        queue.sync { speaker.starts = true }
        sound.play(at: liftOff)
        XCTAssertEqual(heard, [.load, .start(liftOff), .load, .start(liftOff)])
    }

    // MARK: The switch

    func testTheSwitchIsOnUntilTurnedOff() throws {
        let name = "SparkSoundTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        XCTAssertTrue(SoundEffects.isOn(in: defaults))
        defaults.set(false, forKey: SoundEffects.key)
        XCTAssertFalse(SoundEffects.isOn(in: defaults))
        defaults.set(true, forKey: SoundEffects.key)
        XCTAssertTrue(SoundEffects.isOn(in: defaults))
    }

    // MARK: Which moments have a flight to follow

    private let fajr = SparkSource(prayer: .fajr, place: .row)
    private let isha = SparkSource(prayer: .isha, place: .bubble)
    private let tap = Date(timeIntervalSinceReferenceDate: 500)

    private func afterTheFirstPrayer() -> StreakCounter {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, at: tap)
        return counter
    }

    func testTheFirstPrayerOfTheDayHasOneFromLiftOffToTheEnd() throws {
        var counter = StreakCounter(42)
        XCTAssertNil(counter.flight)
        counter.update(to: 43, tapped: fajr, at: tap)
        let flight = try XCTUnwrap(counter.flight)
        XCTAssertEqual(flight.liftOff, tap.addingTimeInterval(SparkTiming.liftOff))
        // The same one all the way, so the sound isn't started or stopped half way.
        counter.land(flight.id)
        XCTAssertEqual(counter.flight, flight)
        counter.burnOut(flight.id)
        XCTAssertEqual(counter.flight, flight)
        counter.finish(flight.id)
        XCTAssertNil(counter.flight)
    }

    func testTheOtherPrayersHaveNone() throws {
        var counter = afterTheFirstPrayer()
        let flight = try XCTUnwrap(counter.flight)
        counter.update(to: 43, tapped: isha)        // while it still flies: no second one
        XCTAssertEqual(counter.flight, flight)
        counter.land(flight.id)
        counter.finish(flight.id)
        counter.update(to: 43, tapped: isha)
        XCTAssertNil(counter.flight)
    }

    func testUnmarkingHasNoneAndCallsOffTheOneInTheAir() {
        var counter = StreakCounter(43)
        counter.update(to: 42)
        XCTAssertNil(counter.flight)

        counter = afterTheFirstPrayer()
        counter.update(to: 42)
        XCTAssertNil(counter.flight)
    }

    func testMarkingAgainIsAFlightOfItsOwn() throws {
        var counter = afterTheFirstPrayer()
        let first = try XCTUnwrap(counter.flight)
        counter.update(to: 42)
        counter.update(to: 43, tapped: fajr, at: tap)
        XCTAssertNotEqual(try XCTUnwrap(counter.flight), first)
    }

    func testHistoryAndOtherDevicesHaveNone() {
        var counter = StreakCounter(3)
        counter.hold()
        counter.update(to: 46)
        XCTAssertNil(counter.flight)
        counter.release()
        XCTAssertNil(counter.flight)
        counter.update(to: 47)                      // marked on the widget or another phone
        XCTAssertNil(counter.flight)
    }

    func testReduceMotionHasNone() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, style: .calm)
        XCTAssertNotNil(counter.play)               // the chip still glows
        XCTAssertNil(counter.flight)
    }

    func testWithTheChipOutOfSightThereIsNone() {
        var counter = StreakCounter(42)
        counter.update(to: 43, tapped: fajr, style: .plain)
        XCTAssertNil(counter.flight)
    }

    func testLeavingThePageEndsItAtAnyPoint() throws {
        var counter = afterTheFirstPrayer()
        counter.interrupt()
        XCTAssertNil(counter.flight)

        counter = afterTheFirstPrayer()
        counter.land(try XCTUnwrap(counter.flight).id)
        counter.interrupt()
        XCTAssertNil(counter.flight)
    }

    // MARK: The file

    func testItsThudFallsOnTheLanding() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "streak_whoosh", withExtension: "wav"))
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        XCTAssertEqual(Double(file.length) / rate, 1.65, accuracy: 0.001)

        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0],
                                          count: Int(buffer.frameLength))
        let thud = try XCTUnwrap(samples.firstIndex { abs($0) > 0.3 })
        XCTAssertEqual(Double(thud) / rate, SparkTiming.flight, accuracy: 0.015)
        // Over before the flight is, so ending it never cuts anything off.
        let last = try XCTUnwrap(samples.lastIndex { abs($0) > 0.002 })
        XCTAssertLessThan(Double(last) / rate, SparkTiming.flight + SparkTiming.glow)
    }
}
