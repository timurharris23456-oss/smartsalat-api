//
//  QiblaTests.swift
//  salattrackerTests
//
//  The Qibla page's numbers: where the Qibla is, where things are on the globe, how
//  the compass is followed, and when something is said or felt.
//

import Adhan
import CoreLocation
import simd
import XCTest
@testable import salattracker

@MainActor
final class QiblaTests: XCTestCase {
    private let newYork = QiblaPath(latitude: 40.71, longitude: -74.0)

    private struct Place {
        let name: String, latitude: Double, longitude: Double, direction: Double, miles: Double
        var path: QiblaPath { QiblaPath(latitude: latitude, longitude: longitude) }
    }

    /// Worked out with other formulas (haversine) outside the app.
    private let places = [
        Place(name: "London", latitude: 51.5074, longitude: -0.1278, direction: 118.987, miles: 2978.72),
        Place(name: "Jakarta", latitude: -6.2088, longitude: 106.8456, direction: 295.152, miles: 4921.35),
        Place(name: "Sydney", latitude: -33.8688, longitude: 151.2093, direction: 277.500, miles: 8224.64),
        Place(name: "Cape Town", latitude: -33.9249, longitude: 18.4241, direction: 23.353, miles: 4075.15),
        Place(name: "Honolulu", latitude: 21.3069, longitude: -157.8583, direction: 336.886, miles: 9252.60),
        Place(name: "Jeddah", latitude: 21.4858, longitude: 39.1925, direction: 96.008, miles: 40.98),
        // On both sides of the date line.
        Place(name: "Suva", latitude: -18.1416, longitude: 178.4419, direction: 281.893, miles: 9744.15),
        Place(name: "Apia", latitude: -13.8333, longitude: -171.7667, direction: 288.698, miles: 10295.74),
    ]

    private func assert(_ spot: CGPoint, _ x: Double, _ y: Double, within: Double = 1, _ note: String = "",
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(spot.x, x, accuracy: within, "x \(note)", file: file, line: line)
        XCTAssertEqual(spot.y, y, accuracy: within, "y \(note)", file: file, line: line)
    }

    // MARK: The way to Makkah

    func testFromNewYork() {
        XCTAssertEqual(newYork.direction, 58.5, accuracy: 0.05)
        XCTAssertEqual(newYork.miles, 6404, accuracy: 1)
    }

    func testDirectionsAroundTheWorld() {
        for place in places {
            XCTAssertEqual(place.path.direction, place.direction, accuracy: 0.002, place.name)
            XCTAssertEqual(place.path.miles, place.miles, accuracy: 0.05, place.name)
            // The same as the prayer time library, which the page used before.
            let adhan = Qibla(coordinates: Coordinates(latitude: place.latitude, longitude: place.longitude)).direction
            XCTAssertEqual(place.path.direction, adhan, accuracy: 0.001, place.name)
        }
    }

    func testThePathEndsInMakkah() {
        let kaaba = GlobePoint.at(latitude: 21.4225241, longitude: 39.8261818)
        for path in places.map(\.path) + [newYork] {
            XCTAssertLessThan(length(path.point(along: path.angle) - kaaba), 1e-9)
            XCTAssertLessThan(length(path.point(along: 0) - path.you), 1e-12)
        }
    }

    // MARK: The globe

    func testWhereThingsAreFromNewYork() {
        for left in [64.0, 12, 0, -40, 180] {
            assert(GlobePose(path: newYork, left: left, radius: 172).you, 0, 124)
        }
        assert(GlobePose(path: newYork, left: 64, radius: 172).makkah, 154, -58)
        assert(GlobePose(path: newYork, left: 12, radius: 172).makkah, 36, -122)
        assert(GlobePose(path: newYork, left: 0, radius: 172).makkah, 0, -124)
    }

    func testLeftIsTheMirrorOfRight() {
        for left in [8.0, 40, 100, 150] {
            let right = GlobePose(path: newYork, left: left, radius: 172).makkah
            assert(GlobePose(path: newYork, left: -left, radius: 172).makkah, -right.x, right.y, within: 0.001)
        }
    }

    /// The globe is turned with `rotation`, the lines are drawn with `project`: they
    /// have to agree everywhere, or the gold line slides off the map.
    func testTheBallAndTheLinesAgree() {
        for path in places.map(\.path) + [newYork] {
            for left in stride(from: -180.0, through: 180, by: 30) {
                let pose = GlobePose(path: path, left: left, radius: 172)
                for latitude in stride(from: -80.0, through: 80, by: 40) {
                    for longitude in stride(from: -180.0, to: 180, by: 60) {
                        let point = GlobePoint.at(latitude: latitude, longitude: longitude)
                        let turned = pose.rotation.act(point)
                        let (spot, depth) = pose.project(point)
                        assert(spot, 172 * pose.zoom * turned.x, -172 * pose.zoom * turned.y, within: 1e-6)
                        XCTAssertEqual(depth, turned.z, accuracy: 1e-9)
                    }
                }
            }
        }
    }

    func testFacingItTheGoldLineGoesStraightUp() {
        for path in places.map(\.path) + [newYork] {
            let line = GlobePose(path: path, left: 0, radius: 172).goldLine
            XCTAssertTrue(line.allSatisfy { abs($0.x) < 0.001 })
            XCTAssertLessThan(line.last!.y, line.first!.y)
        }
    }

    func testNothingIsDrawnBehindTheGlobeOrOutsideIt() {
        let farAway = QiblaPath(latitude: -21.4, longitude: -140.2)   // almost the other side of the earth
        for path in places.map(\.path) + [newYork, farAway] {
            for left in stride(from: -180.0, through: 180, by: 5) {
                let pose = GlobePose(path: path, left: left, radius: 172)
                XCTAssertTrue(pose.goldLine.allSatisfy { hypot($0.x, $0.y) <= 172.01 })
                XCTAssertTrue(pose.goldLine.allSatisfy { $0.x.isFinite && $0.y.isFinite })
                XCTAssertEqual(pose.you.x, 0)
                XCTAssertGreaterThan(pose.you.y, 0)
                // On the side to turn to.
                if abs(left) > 1, abs(left) < 179 { XCTAssertEqual(pose.makkah.x > 0, left > 0, "\(left)") }
            }
        }
    }

    func testTurnedAwayFromAFarPlaceMakkahWaitsAtTheEdge() {
        let sydney = places[2].path
        let pose = GlobePose(path: sydney, left: 90, radius: 172)
        XCTAssertGreaterThan(pose.hidden, 0)
        XCTAssertEqual(hypot(pose.makkah.x, pose.makkah.y), 172, accuracy: 0.1)
        XCTAssertGreaterThan(pose.makkah.x, 0)
        XCTAssertEqual(GlobePose(path: sydney, left: 0, radius: 172).hidden, 0)
    }

    /// Turning slowly must never make the Kaaba jump, not even as it goes behind.
    func testMakkahMovesWithoutJumps() {
        for path in places.map(\.path) + [newYork] {
            var before = GlobePose(path: path, left: -180, radius: 172).makkah
            for step in 1...1800 {
                let now = GlobePose(path: path, left: -180 + Double(step) * 0.2, radius: 172).makkah
                XCTAssertLessThan(hypot(now.x - before.x, now.y - before.y), 9, "\(step)")
                before = now
            }
        }
    }

    // MARK: Zooming in

    func testFarAwayIsNotZoomed() {
        XCTAssertEqual(GlobePose(path: newYork, left: 30, radius: 172).zoom, 1)
    }

    func testCloseToMakkahTheTwoStayApart() {
        let cairo = QiblaPath(latitude: 30.0444, longitude: 31.2357)
        let pose = GlobePose(path: cairo, left: 0, radius: 172)
        XCTAssertGreaterThan(pose.zoom, 1)
        XCTAssertLessThanOrEqual(pose.zoom, 3)
        XCTAssertEqual(pose.you.y - pose.makkah.y, min(150, 2 * 172 * 3 * sin(cairo.angle / 2)), accuracy: 0.01)
        let istanbul = QiblaPath(latitude: 41.0082, longitude: 28.9784)
        let zoomed = GlobePose(path: istanbul, left: 0, radius: 172)
        XCTAssertEqual(zoomed.you.y - zoomed.makkah.y, 150, accuracy: 0.01)
    }

    func testVeryCloseTheLineIsShortAndPointsTheRightWay() {
        let jeddah = places[5].path
        let ahead = GlobePose(path: jeddah, left: 0, radius: 172)
        XCTAssertEqual(ahead.zoom, 3)
        assert(ahead.you, 0, 55, within: 0.01)
        assert(ahead.makkah, 0, -55, within: 0.01)
        assert(GlobePose(path: jeddah, left: 90, radius: 172).makkah, 110, 55, within: 0.01)
        assert(GlobePose(path: jeddah, left: -90, radius: 172).makkah, -110, 55, within: 0.01)
        // In Makkah itself.
        let there = GlobePose(path: QiblaPath(latitude: 21.4225, longitude: 39.8262), left: 20, radius: 172)
        XCTAssertTrue(there.makkah.x.isFinite && there.you.y.isFinite)
    }

    // MARK: Following the compass

    func testTheShortWayAround() {
        XCTAssertEqual(Turn.shortest(from: 350, to: 10), 20)
        XCTAssertEqual(Turn.shortest(from: 10, to: 350), -20)
        XCTAssertEqual(Turn.shortest(from: 0, to: 180), 180)
        XCTAssertEqual(Turn.shortest(from: 725, to: 0), -5)
        XCTAssertEqual(Turn.shortest(from: -30, to: 300), -30)
    }

    func testPassingNorthDoesNotSpin() {
        var smoother = HeadingSmoother()
        smoother.aim(at: 358)
        XCTAssertEqual(smoother.value, 358)
        smoother.aim(at: 4)
        for _ in 0..<120 {
            let before = smoother.value
            smoother.step(1 / 60)
            XCTAssertGreaterThanOrEqual(smoother.value, before)
        }
        XCTAssertEqual(smoother.value, 364, accuracy: 0.05)
        XCTAssertTrue(smoother.isSettled)
    }

    func testSmoothButQuick() {
        // A quarter turn is mostly there within a quarter of a second.
        var smoother = HeadingSmoother()
        smoother.aim(at: 0)
        smoother.aim(at: 90)
        for _ in 0..<15 { smoother.step(1 / 60) }
        XCTAssertGreaterThan(smoother.value, 80)
        // Shaking by a degree either way is mostly gone.
        var shaken = HeadingSmoother()
        shaken.aim(at: 100)
        var most = 0.0
        for frame in 0..<240 {
            shaken.aim(at: frame % 2 == 0 ? 101 : 99)
            shaken.step(1 / 60)
            most = max(most, abs(shaken.value - 100))
        }
        XCTAssertLessThan(most, 0.25)
        // Any frame rate ends in the same place, and rubbish is ignored.
        shaken.aim(at: .nan)
        shaken.step(10)
        XCTAssertEqual(shaken.value, 99, accuracy: 0.05)
    }

    // MARK: What is said and felt

    func testStagesDoNotFlicker() {
        var guide = QiblaGuide()
        func stage(_ left: Double) -> QiblaGuide.Stage? {
            _ = guide.update(left: left, at: 0)
            return guide.cue?.stage
        }
        XCTAssertEqual(stage(64), .far)
        XCTAssertEqual(stage(20.5), .far)
        XCTAssertEqual(stage(20), .close)
        XCTAssertEqual(stage(21), .close)
        XCTAssertEqual(stage(22), .far)
        XCTAssertEqual(stage(-3.1), .close)
        XCTAssertEqual(stage(-3), .facing)
        XCTAssertEqual(stage(5.9), .facing)
        XCTAssertEqual(stage(6.1), .close)
        XCTAssertEqual(stage(4), .close)
    }

    func testTheHeartbeatComesOnceEachTime() {
        var guide = QiblaGuide()
        var arrivals = 0
        for left in [40.0, 10, 2.9, 1, -2, 5.5, 0, 2.9, -5.9, 0] where guide.update(left: left, at: 0) == .arrival {
            arrivals += 1
        }
        XCTAssertEqual(arrivals, 1)
        _ = guide.update(left: 9, at: 1)
        XCTAssertEqual(guide.update(left: 1, at: 2), .arrival)
        // Also when the page opens already facing it.
        var fresh = QiblaGuide()
        XCTAssertEqual(fresh.update(left: 0.5, at: 0), .arrival)
    }

    func testTheShorterWayIsShown() {
        var guide = QiblaGuide()
        _ = guide.update(left: 64, at: 0)
        XCTAssertEqual(guide.cue, .init(stage: .far, turnsRight: true, degrees: 64))
        _ = guide.update(left: -40.4, at: 0)
        XCTAssertEqual(guide.cue, .init(stage: .far, turnsRight: false, degrees: 40))
        // With the Qibla right behind you, it doesn't keep changing its mind.
        for left in [-179.0, 179, 180, -178] { _ = guide.update(left: left, at: 0) }
        XCTAssertEqual(guide.cue?.turnsRight, false)
        _ = guide.update(left: 176, at: 0)
        XCTAssertEqual(guide.cue?.turnsRight, true)
    }

    func testTicksGetFasterCloseToTheQibla() {
        /// The ticks felt while turning steadily from one side to the other.
        func ticks(from: Double, to: Double) -> Int {
            var guide = QiblaGuide()
            var count = 0
            let steps = 400
            for step in 0...steps {
                let left = from + (to - from) * Double(step) / Double(steps)
                if case .tick = guide.update(left: left, at: Double(step) * 0.01) { count += 1 }
            }
            return count
        }
        let far = ticks(from: 180, to: 140), middle = ticks(from: 90, to: 50), near = ticks(from: 44, to: 4)
        XCTAssertGreaterThan(far, 0)
        XCTAssertGreaterThan(middle, far)
        XCTAssertGreaterThan(near, middle)
    }

    func testNoTicksWhileHoldingStillOrFacingIt() {
        var guide = QiblaGuide()
        for step in 0..<200 {
            let feel = guide.update(left: 45 + (step % 2 == 0 ? 0.8 : -0.8), at: Double(step))
            XCTAssertNil(feel)
        }
        _ = guide.update(left: 0, at: 300)
        for step in 0..<200 {
            XCTAssertNil(guide.update(left: step % 2 == 0 ? 5 : -5, at: 301 + Double(step)))
        }
    }

    // MARK: Words

    func testDirectionsInWords() {
        XCTAssertEqual(QiblaWords.direction(newYork.direction), "58° NE")
        XCTAssertEqual(QiblaWords.direction(359.8), "0° N")
        XCTAssertEqual(QiblaWords.direction(337.6), "338° N")
        XCTAssertEqual(QiblaWords.direction(277.5), "278° W")
        XCTAssertEqual(QiblaWords.spokenDirection(119), "119 degrees, southeast")
    }

    func testMilesOrKilometers() {
        XCTAssertEqual(QiblaWords.distance(newYork, locale: Locale(identifier: "en_US")), "6,404 mi")
        XCTAssertEqual(QiblaWords.distance(newYork, locale: Locale(identifier: "en_GB")), "6,404 mi")
        XCTAssertEqual(QiblaWords.distance(newYork, locale: Locale(identifier: "en_AU")), "10,306 km")
        XCTAssertEqual(QiblaWords.distance(newYork, locale: Locale(identifier: "en_US"), width: .wide), "6,404 miles")
    }

    func testCompassQuality() {
        XCTAssertEqual([0, 10, 10.1, 20, 20.1, 90, -1].map(CompassQuality.init(accuracy:)),
                       [.good, .good, .okay, .okay, .low, .low, .low])
    }

    // MARK: Layout

    func testTheGlobeIsWhereTheDesignHasIt() {
        // Between the words and the info bar of a 393 x 852 screen. That area starts
        // 188 pt down, so 252 in it is 440 on the screen.
        let spot = GlobeSpot(in: CGSize(width: 393, height: 472), hint: false)
        XCTAssertEqual(spot.radius, 172, accuracy: 0.1)
        XCTAssertEqual(spot.center.y, 252, accuracy: 1)
    }

    func testTheGlobeNeverTouchesAnything() {
        for width in stride(from: 320.0, through: 1024, by: 32) {
            for height in stride(from: 200.0, through: 1000, by: 25) {
                for hint in [false, true] {
                    let spot = GlobeSpot(in: CGSize(width: width, height: height), hint: hint)
                    XCTAssertGreaterThanOrEqual(spot.center.y - spot.radius, GlobeSpot.above - 4.01)
                    XCTAssertLessThanOrEqual(spot.center.y + spot.radius, height - (hint ? GlobeSpot.hintHeight : 0) - 10)
                    XCTAssertLessThan(spot.radius * 2, width)
                }
            }
        }
    }

    // MARK: The compass as a whole

    private final class FakeHeading: HeadingSource {
        var isAvailable = true
        var isRunning = false
        var onReading: ((CompassReading) -> Void)?
        func start() { isRunning = true }
        func stop() { isRunning = false }
    }

    private final class FakeFeeling: QiblaFeeling {
        var ticks = 0, arrivals = 0, isAwake = false
        func prepare() { isAwake = true }
        func tick(nearness: Double) { ticks += 1 }
        func arrive() { arrivals += 1 }
        func rest() { isAwake = false }
    }

    private func makeCompass() -> (QiblaCompass, FakeHeading, FakeFeeling) {
        let source = FakeHeading(), feeling = FakeFeeling()
        let compass = QiblaCompass(source: source, feeling: feeling)
        compass.direction = 58.5
        return (compass, source, feeling)
    }

    private func run(_ compass: QiblaCompass, seconds: Double, from time: Double) {
        for frame in 1...Int(seconds * 60) { compass.advance(1 / 60, at: time + Double(frame) / 60) }
    }

    func testTurningToTheQibla() {
        let (compass, source, feeling) = makeCompass()
        compass.start()
        XCTAssertEqual(compass.state, .waiting)
        source.onReading?(CompassReading(heading: 354.5, accuracy: 5))
        XCTAssertEqual(compass.state, .working)
        XCTAssertEqual(compass.left, 64, accuracy: 0.001)
        XCTAssertEqual(compass.cue, .init(stage: .far, turnsRight: true, degrees: 64))
        XCTAssertEqual(compass.quality, .good)
        XCTAssertEqual(feeling.arrivals, 0)

        source.onReading?(CompassReading(heading: 57.5, accuracy: 15))
        run(compass, seconds: 3, from: 100)
        XCTAssertEqual(compass.cue?.stage, .facing)
        XCTAssertEqual(compass.facing, 1)
        XCTAssertEqual(compass.left, 0, accuracy: 0.001)   // the two lines are one
        XCTAssertEqual(compass.quality, .okay)
        XCTAssertGreaterThan(feeling.ticks, 3)
        XCTAssertEqual(feeling.arrivals, 1)

        source.onReading?(CompassReading(heading: 30, accuracy: 15))
        run(compass, seconds: 3, from: 200)
        XCTAssertEqual(compass.facing, 0)
        XCTAssertEqual(compass.left, 28.5, accuracy: 0.05)
        compass.stop()
    }

    func testTheGoldBlendsInWithoutAJump() {
        let (compass, source, _) = makeCompass()
        compass.start()
        source.onReading?(CompassReading(heading: 50, accuracy: 5))
        source.onReading?(CompassReading(heading: 58.5, accuracy: 5))
        var gold = compass.facing, left = compass.left
        for frame in 1...180 {
            compass.advance(1 / 60, at: Double(frame) / 60)
            XCTAssertLessThan(abs(compass.facing - gold), 0.05)
            XCTAssertLessThan(abs(compass.left - left), 2.5)
            (gold, left) = (compass.facing, compass.left)
        }
        XCTAssertEqual(gold, 1)
        compass.stop()
    }

    func testEverythingStopsWithThePage() {
        let (compass, source, feeling) = makeCompass()
        compass.start()
        XCTAssertTrue(source.isRunning && feeling.isAwake)
        source.onReading?(CompassReading(heading: 58, accuracy: 5))
        XCTAssertEqual(feeling.arrivals, 1)
        compass.stop()
        XCTAssertFalse(source.isRunning || feeling.isAwake)
        XCTAssertNil(source.onReading)
        // Leaving and coming back: it may be felt again.
        compass.start()
        source.onReading?(CompassReading(heading: 58, accuracy: 5))
        XCTAssertEqual(feeling.arrivals, 2)
        compass.stop()
    }

    func testMagneticNorthIsNotGoodEnough() {
        let (compass, source, _) = makeCompass()
        compass.start()
        source.onReading?(CompassReading(heading: nil, accuracy: 5))
        XCTAssertEqual(compass.state, .waiting)
        XCTAssertNil(compass.cue)
        compass.stop()
    }

    func testWithoutACompass() {
        let (compass, source, _) = makeCompass()
        source.isAvailable = false
        compass.start()
        XCTAssertEqual(compass.state, .silent)
        XCTAssertFalse(source.isRunning)
        compass.stop()
    }

    func testTheCompassIsNotKeptAlive() {
        var (compass, source, _): (QiblaCompass?, FakeHeading, FakeFeeling) = makeCompass()
        weak let gone = compass
        compass?.start()
        source.onReading?(CompassReading(heading: 10, accuracy: 5))
        compass?.stop()
        compass = nil
        XCTAssertNil(gone)
        _ = source
    }

    // MARK: The pictures

    func testThePicturesAreThere() {
        let map = UIImage(named: "GlobeMap"), kaaba = UIImage(named: "Kaaba")
        XCTAssertEqual(map?.cgImage?.width, 4096)
        XCTAssertEqual(map?.cgImage?.height, 2048)
        XCTAssertNotNil(kaaba)
    }
}
