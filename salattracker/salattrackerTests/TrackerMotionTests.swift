//
//  TrackerMotionTests.swift
//  salattrackerTests
//
//  The Salat Tracker's moments (what a tap leads to), the living sky (that it
//  really rests) and what the store knows before the first frame.
//

import XCTest
@testable import salattracker

@MainActor
final class TrackerMotionTests: XCTestCase {

    // MARK: What a tap leads to

    func testMarkingOneOfSeveralIsAPlainMark() {
        XCTAssertEqual(MarkMoment.tapping(.fajr, marked: []), .mark)
        XCTAssertEqual(MarkMoment.tapping(.isha, marked: [.fajr, .dhuhr, .asr]), .mark)
    }

    func testTheFifthPrayerCompletesTheDayWhicheverItIs() {
        for last in Prayer.allCases {
            let others = Set(Prayer.allCases).subtracting([last])
            XCTAssertEqual(MarkMoment.tapping(last, marked: others), .complete)
        }
    }

    func testTakingAMarkBackNeverCelebrates() {
        XCTAssertEqual(MarkMoment.tapping(.asr, marked: Set(Prayer.allCases)), .unmark)
        // Four marked, and one of those four is tapped: not a completion.
        XCTAssertEqual(MarkMoment.tapping(.fajr, marked: [.fajr, .dhuhr, .asr, .maghrib]), .unmark)
    }

    // MARK: Living sky

    private func sky(_ phase: SkyPhase, moves: Bool = true, isRunning: Bool = true) throws -> LivingSkyUIView {
        let scene = try XCTUnwrap(LivingSkyScene.of(phase))
        let view = LivingSkyUIView(scene: scene, moves: moves, isRunning: isRunning)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 400)
        view.layoutIfNeeded()
        return view
    }

    func testEveryPieceMovesSlowlyAndAtALowFrameRate() throws {
        for phase in SkyPhase.allCases {
            let view = try sky(phase)
            let pieces = view.cloudLayers + view.starLayers
            XCTAssertFalse(pieces.isEmpty, "\(phase)")
            for piece in pieces {
                let motion = try XCTUnwrap(piece.animation(forKey: "living"), "\(phase)")
                XCTAssertLessThanOrEqual(motion.preferredFrameRateRange.maximum, 30)
                XCTAssertGreaterThanOrEqual(motion.duration, 2.5)
            }
        }
    }

    func testReduceMotionLeavesTheSkyInPlaceButStill() throws {
        let view = try sky(.dhuhr, moves: false)
        XCTAssertEqual(view.cloudLayers.count, 2)
        for cloud in view.cloudLayers {
            XCTAssertNil(cloud.animationKeys())
            XCTAssertGreaterThan(cloud.bounds.width, 0)
        }
        // Turned on in Settings while the app is open.
        let moving = try sky(.isha)
        moving.moves = false
        XCTAssertTrue(moving.starLayers.allSatisfy { ($0.animationKeys() ?? []).isEmpty })
    }

    func testPausingStopsTheClockAndResumingCarriesOnFromThere() throws {
        let view = try sky(.dhuhr)
        view.isRunning = false
        XCTAssertEqual(view.layer.speed, 0)
        let frozen = view.layer.convertTime(CACurrentMediaTime(), from: nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(view.layer.convertTime(CACurrentMediaTime(), from: nil), frozen, accuracy: 0.001)

        view.isRunning = true
        XCTAssertEqual(view.layer.speed, 1)
        // No jump: 0.2 s passed while paused, and none of it shows.
        XCTAssertEqual(view.layer.convertTime(CACurrentMediaTime(), from: nil), frozen, accuracy: 0.05)
    }

    func testASkyThatStartsPausedStaysPaused() throws {
        XCTAssertEqual(try sky(.isha, isRunning: false).layer.speed, 0)
    }

    // MARK: First frame

    /// The first frame is drawn before `start()` runs, so a new store must already
    /// know the saved place; it used to show another city's times for a moment.
    func testANewStoreKnowsTheSavedPlaceStraightAway() throws {
        let defaults = AppGroup.defaults
        let keys = ["savedLatitude", "savedLongitude", "selectedCityData"]
        let before = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { defaults.set(value, forKey: key) } }

        // Somewhere in this device's time zone, but no city from the app's list.
        let longitude = Double(TimeZone.current.secondsFromGMT()) / 3600 * 15 + 3
        defaults.removeObject(forKey: "selectedCityData")
        defaults.set(41.25, forKey: "savedLatitude")
        defaults.set(longitude, forKey: "savedLongitude")
        let store = PrayerStore()
        XCTAssertEqual(store.currentCoordinate.latitude, 41.25, accuracy: 0.0001)
        XCTAssertEqual(store.currentCoordinate.longitude, longitude, accuracy: 0.0001)
        XCTAssertTrue(store.hasPreciseLocation)

        let city = try XCTUnwrap(City.all.first)
        defaults.set(try JSONEncoder().encode(city), forKey: "selectedCityData")
        XCTAssertEqual(PrayerStore().selectedCity?.name, city.name)
    }
}
