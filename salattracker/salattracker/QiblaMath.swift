//
//  QiblaMath.swift
//  salattracker
//
//  All the geometry behind the Qibla page, with no drawing in it. The globe, the
//  lines on top of it and the words above it are worked out here from the same
//  numbers, so the gold line always lies exactly on the map.
//

import CoreGraphics
import CoreLocation
import simd

/// A place on a ball of radius 1, in the axes SceneKit wraps a world map around:
/// y goes through the north pole, z through 0° N 0° E and x through 0° N 90° E.
nonisolated enum GlobePoint {
    static func at(latitude: Double, longitude: Double) -> simd_double3 {
        let lat = latitude * .pi / 180, lon = longitude * .pi / 180
        return simd_double3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
    }
}

/// The shortest way over the earth from someone to the Kaaba.
nonisolated struct QiblaPath: Equatable {
    /// The same point Adhan uses for its Qibla.
    static let kaaba = CLLocationCoordinate2D(latitude: 21.4225241, longitude: 39.8261818)
    static let earthRadius = 6371.0088   // km

    let you: simd_double3
    /// Which way north and east are for them, lying flat on the globe.
    let north: simd_double3
    let east: simd_double3
    /// The Qibla in degrees clockwise from true north, 0..<360.
    let direction: Double
    /// How far around the globe it is, in radians.
    let angle: Double

    init(latitude: Double, longitude: Double) {
        let lat = latitude * .pi / 180, lon = longitude * .pi / 180
        you = GlobePoint.at(latitude: latitude, longitude: longitude)
        north = simd_double3(-sin(lat) * sin(lon), cos(lat), -sin(lat) * cos(lon))
        east = simd_double3(cos(lon), 0, -sin(lon))
        let kaaba = GlobePoint.at(latitude: Self.kaaba.latitude, longitude: Self.kaaba.longitude)
        let bearing = atan2(dot(kaaba, east), dot(kaaba, north)) * 180 / .pi
        direction = bearing < 0 ? bearing + 360 : bearing
        // Exact for the shortest and the longest distances alike.
        angle = atan2(length(cross(you, kaaba)), dot(you, kaaba))
    }

    init(_ place: CLLocationCoordinate2D) {
        self.init(latitude: place.latitude, longitude: place.longitude)
    }

    var kilometers: Double { angle * Self.earthRadius }
    var miles: Double { kilometers / 1.609344 }

    /// The way a compass heading points, lying flat on the globe at `you`.
    func ahead(heading: Double) -> simd_double3 {
        let h = heading * .pi / 180
        return north * cos(h) + east * sin(h)
    }

    /// The place this far along the path, in radians.
    func point(along distance: Double) -> simd_double3 {
        you * cos(distance) + ahead(heading: direction) * sin(distance)
    }
}

/// How the globe is turned, and where things on it are on the screen. Points are
/// measured from the middle of the globe, x to the right and y down.
nonisolated struct GlobePose {
    /// Closer than this, the two places would be on top of each other on the globe.
    static let shortTrip = 300 * 1.609344   // km
    static let shortLine = 110.0
    static let leastGap = 150.0
    static let mostZoom = 3.0

    let path: QiblaPath
    /// The globe's radius on the screen. It stays the same: zooming in magnifies the
    /// map inside the round window.
    let radius: Double
    let zoom: Double
    /// What is in the middle of the globe, and what is up and to the right there.
    let out: simd_double3
    let up: simd_double3
    let right: simd_double3

    /// `left` is how many degrees are left to turn: to the right, or to the left if
    /// it is negative.
    init(path: QiblaPath, left: Double, radius: Double) {
        self.path = path
        self.radius = radius
        let isShort = path.kilometers < Self.shortTrip
        let gap = 2 * radius * sin(path.angle / 2)
        zoom = isShort ? Self.mostZoom : min(Self.mostZoom, max(1, Self.leastGap / gap))
        // The middle is half the way to Makkah, straight ahead.
        let half = isShort ? asin(min(1, Self.shortLine / 2 / (radius * zoom))) : path.angle / 2
        let ahead = path.ahead(heading: path.direction - left)
        let out = path.you * cos(half) + ahead * sin(half)
        let up = ahead * cos(half) - path.you * sin(half)
        let right = cross(up, out)
        let scale = radius * zoom
        (self.out, self.up, self.right) = (out, up, right)
        you = CGPoint(x: 0, y: scale * sin(half))
        let line = Self.line(path: path, left: left, isShort: isShort, you: you, radius: radius) {
            Self.project($0, out: out, up: up, right: right, scale: scale)
        }
        goldLine = line.points
        hidden = line.hidden
    }

    /// Turns the ball so that `out` faces the viewer and `up` points up.
    var rotation: simd_quatd {
        simd_quatd(simd_double3x3(rows: [right, up, out]))
    }

    /// Where you are, straight below the middle.
    let you: CGPoint
    /// From you towards Makkah, as far as it can be seen.
    let goldLine: [CGPoint]
    /// How much of the way to Makkah is behind the globe, in radians.
    let hidden: Double

    /// Makkah, or, when it is behind the globe, where the way there goes out of sight.
    var makkah: CGPoint { goldLine.last ?? you }

    /// Where a place on the map is on the screen, and how far in front (from 1 in the
    /// middle to 0 at the edge; below 0 it is behind the globe).
    func project(_ point: simd_double3) -> (spot: CGPoint, depth: Double) {
        Self.project(point, out: out, up: up, right: right, scale: radius * zoom)
    }

    private static func project(_ point: simd_double3, out: simd_double3, up: simd_double3,
                                right: simd_double3, scale: Double) -> (spot: CGPoint, depth: Double) {
        (CGPoint(x: scale * dot(point, right), y: -scale * dot(point, up)), dot(point, out))
    }

    private static func line(path: QiblaPath, left: Double, isShort: Bool, you: CGPoint, radius: Double,
                             project: (simd_double3) -> (spot: CGPoint, depth: Double))
        -> (points: [CGPoint], hidden: Double) {
        if isShort {
            let turn = left * .pi / 180
            return ([you, CGPoint(x: you.x + shortLine * sin(turn), y: you.y - shortLine * cos(turn))], 0)
        }
        /// The place there, unless the globe or the edge of the window hides it.
        func visible(_ distance: Double) -> CGPoint? {
            let (spot, depth) = project(path.point(along: distance))
            return depth >= 0 && hypot(spot.x, spot.y) <= radius + 0.001 ? spot : nil
        }
        let steps = 72
        var points = [you]
        var seen = 0.0
        for step in 1...steps {
            let distance = path.angle * Double(step) / Double(steps)
            if let spot = visible(distance) {
                points.append(spot)
                seen = distance
                continue
            }
            // It goes out of sight between the last two: find the edge. It can't come
            // back, being less than half way around the earth.
            var hiddenFrom = distance
            for _ in 0..<24 {
                let middle = (seen + hiddenFrom) / 2
                if visible(middle) == nil { hiddenFrom = middle } else { seen = middle }
            }
            if let edge = visible(seen) { points.append(edge) }
            break
        }
        return (points, path.angle - seen)
    }
}

// MARK: - Turning

nonisolated enum Turn {
    /// From one compass direction to another the short way around: more than 0 to the
    /// right, at most 180 either way (and to the right if both ways are as long).
    static func shortest(from: Double, to: Double) -> Double {
        let turn = (to - from).remainder(dividingBy: 360)
        return turn == -180 ? 180 : turn
    }
}

/// Follows the compass without its shaking. A big turn is followed at once, a small
/// one more gently, because that is what noise looks like.
nonisolated struct HeadingSmoother {
    /// Where it is now, in degrees. It keeps counting past 0 and 360.
    private(set) var value = 0.0
    private(set) var hasValue = false
    private var target = 0.0

    var isSettled: Bool { abs(target - value) < 0.02 }

    mutating func aim(at heading: Double) {
        guard heading.isFinite else { return }
        guard hasValue else {
            hasValue = true
            value = heading
            target = heading
            return
        }
        // Always from the last aim, so a quick turn past the far side isn't undone.
        target += Turn.shortest(from: target, to: heading)
    }

    mutating func step(_ seconds: Double) {
        let rest = target - value
        let speed = min(22, 5 + 1.1 * abs(rest))   // the share of the rest made up each second
        value += rest * (1 - exp(-speed * max(0, seconds)))
        if isSettled { value = target }
    }
}

/// What the page says, and when it is felt. It only knows how many degrees are left.
nonisolated struct QiblaGuide {
    enum Stage: Equatable { case far, close, facing }
    enum Feel: Equatable {
        /// A light tick while turning, from 0 (far away) to 1 (almost there).
        case tick(nearness: Double)
        /// Facing the Qibla.
        case arrival
    }
    struct Cue: Equatable {
        var stage: Stage
        var turnsRight: Bool
        var degrees: Int
    }

    static let facingStarts = 3.0, facingEnds = 6.0
    static let closeStarts = 20.0, closeEnds = 21.5

    private(set) var cue: Cue?
    private var lastTick = 0.0
    private var lastTickTime = -Double.infinity

    /// Ticks come every so many degrees, and closer together near the Qibla.
    static func tickGap(at left: Double) -> Double { 2 + 0.085 * abs(left) }
    private static let quickestTick = 0.05   // seconds

    /// Tells it how much is left to turn; answers with what should be felt now.
    mutating func update(left: Double, at time: Double) -> Feel? {
        let distance = abs(left)
        let before = cue
        let stage: Stage
        // Each stage ends a little later than it starts, so nothing flickers.
        if distance <= (before?.stage == .facing ? Self.facingEnds : Self.facingStarts) {
            stage = .facing
        } else if distance <= (before == nil || before?.stage == .far ? Self.closeStarts : Self.closeEnds) {
            stage = .close
        } else {
            stage = .far
        }
        // With your back to it both ways are as long: stay with the one shown.
        let turnsRight = distance > 177 ? before?.turnsRight ?? (left >= 0) : left >= 0
        cue = Cue(stage: stage, turnsRight: turnsRight, degrees: Int(distance.rounded()))

        if stage == .facing {
            lastTick = left
            return before?.stage == .facing ? nil : .arrival
        }
        guard before != nil else {
            lastTick = left
            return nil
        }
        guard abs(Turn.shortest(from: lastTick, to: left)) >= Self.tickGap(at: left),
              time - lastTickTime >= Self.quickestTick else { return nil }
        lastTick = left
        lastTickTime = time
        return .tick(nearness: 1 - min(1, distance / 180))
    }
}

// MARK: - Words and numbers

nonisolated enum QiblaWords {
    static func direction(_ degrees: Double) -> String {
        "\(whole(degrees))° \(["N", "NE", "E", "SE", "S", "SW", "W", "NW"][wind(degrees)])"
    }

    static func spokenDirection(_ degrees: Double) -> String {
        let names = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        return "\(whole(degrees)) degrees, \(names[wind(degrees)])"
    }

    private static func whole(_ degrees: Double) -> Int { Int(degrees.rounded()) % 360 }
    private static func wind(_ degrees: Double) -> Int { Int((degrees / 45).rounded()) % 8 }

    /// Miles where road signs use them, kilometers everywhere else.
    static func distance(_ path: QiblaPath, locale: Locale = .current,
                         width: Measurement<UnitLength>.FormatStyle.UnitWidth = .abbreviated) -> String {
        let usesMiles = locale.measurementSystem == .us || locale.measurementSystem == .uk
        let value = usesMiles ? path.miles : path.kilometers
        let style = Measurement<UnitLength>.FormatStyle(
            width: width, locale: locale, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(value < 10 ? 1 : 0)).locale(locale))
        return style.format(Measurement(value: value, unit: usesMiles ? .miles : .kilometers))
    }
}

/// How far iOS says the compass may be off.
nonisolated enum CompassQuality: Equatable {
    case good, okay, low

    /// `accuracy` is in degrees; below 0 the reading can't be trusted at all.
    init(accuracy: Double) {
        self = accuracy < 0 ? .low : accuracy <= 10 ? .good : accuracy <= 20 ? .okay : .low
    }
}
