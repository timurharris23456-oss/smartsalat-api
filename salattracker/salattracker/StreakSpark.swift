//
//  StreakSpark.swift
//  salattracker
//
//  The first prayer of the day: a spark leaves its check, curves up into the
//  streak chip's flame and lights it. `SparkFlight` is the path, `SparkView` draws
//  it, and the modifiers at the end are what the chip does when it lands. The
//  spark is drawn inside the page's scrolling content, between two measured
//  points, so it stays on course while the page scrolls.
//

import SwiftUI

/// Seconds, counted from the tap unless they say otherwise.
nonisolated enum SparkTiming {
    /// The check has drawn: light gathers on it…
    static let gather = 0.30
    /// …and the spark leaves.
    static let liftOff = 0.35
    static let flight = 0.62
    static let landing = liftOff + flight
    /// After the landing: the last ember is out, and the chip is back to normal.
    static let embers = 0.40
    static let glow = 1.0
}

// MARK: - The path

/// A smooth curve that bows out to the left and then climbs into the flame.
struct SparkFlight: Equatable {
    let start: CGPoint
    let end: CGPoint
    private let bow: CGPoint
    private let climb: CGPoint

    init(from start: CGPoint, to end: CGPoint) {
        self.start = start
        self.end = end
        let distance = hypot(end.x - start.x, end.y - start.y)
        // Leaves to the left as far as there is room, and upwards for the rest, so
        // it also stays on screen from the leftmost bubble.
        let reach = distance * 0.297
        let left = max(0, min(distance * 0.263, 130, start.x - 28))
        bow = CGPoint(x: start.x - left, y: start.y - (reach * reach - left * left).squareRoot())
        climb = CGPoint(x: end.x - min(distance * 0.168, 84), y: end.y + distance * 0.216)
    }

    /// Where the spark is `seconds` after lift-off: easing in, then out.
    func position(after seconds: Double) -> CGPoint {
        let t = min(1, max(0, seconds / SparkTiming.flight))
        let eased = t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t)
        return point(CGFloat(eased))
    }

    func point(_ u: CGFloat) -> CGPoint {
        let v = 1 - u
        let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
        return CGPoint(x: a * start.x + b * bow.x + c * climb.x + d * end.x,
                       y: a * start.y + b * bow.y + c * climb.y + d * end.y)
    }

    /// The area it lights up, so no more than that has to be drawn.
    var bounds: CGRect {
        let points = (0...24).map { point(CGFloat($0) / 24) }
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            .insetBy(dx: -52, dy: -52)
            .integral
    }
}

// MARK: - Drawing

/// Draws one flight, from the light gathering on the check to the last ember.
/// Exists only while it plays.
struct SparkView: View {
    let flight: SparkFlight
    /// When the prayer was tapped.
    let tapped: Date

    var body: some View {
        let area = flight.bounds
        TimelineView(.animation) { timeline in
            Canvas { context, _ in
                context.translateBy(x: -area.minX, y: -area.minY)
                SparkPainter(flight: flight).draw(in: context, at: timeline.date.timeIntervalSince(tapped))
            }
        }
        .frame(width: area.width, height: area.height)
        // It is light, so it brightens what it passes over.
        .blendMode(.plusLighter)
        .position(x: area.midX, y: area.midY)
    }
}

/// Draws a small, invisible piece of a flight once. The first time shapes like
/// these are drawn, the system prepares the graphics code for them, which would
/// otherwise happen in the middle of the day's one flight and make it stutter.
struct SparkWarmUp: View {
    var body: some View {
        Canvas(rendersAsynchronously: true) { context, _ in
            context.opacity = 0.004
            SparkPainter(flight: SparkFlight(from: CGPoint(x: 110, y: 130), to: CGPoint(x: 80, y: 30)))
                .draw(in: context, at: SparkTiming.liftOff + 0.18)
        }
        .frame(width: 160, height: 160)
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The strokes and lights of one moment of the flight.
private struct SparkPainter {
    let flight: SparkFlight

    /// `time` counts from the tap.
    func draw(in context: GraphicsContext, at time: Double) {
        var context = context
        context.blendMode = .plusLighter
        let flown = time - SparkTiming.liftOff
        drawCheckGlow(context, time: time)
        drawTail(context, flown: flown)
        drawEmbers(context, flown: flown)
        drawHead(context, time: time)
    }

    /// The soft orange light on the check as the spark leaves it.
    private func drawCheckGlow(_ context: GraphicsContext, time: Double) {
        let light = ramp(time, SparkTiming.gather, 0.09) * (1 - ramp(time, SparkTiming.liftOff + 0.04, 0.20))
        guard light > 0 else { return }
        glow(context, at: flight.start, radius: 42, [
            .init(color: Self.ember.opacity(0.46 * light), location: 0),
            .init(color: Self.ember.opacity(0.15 * light), location: 0.45),
            .init(color: Self.ember.opacity(0), location: 1),
        ])
    }

    /// White-hot in the middle, with an orange halo. As it lands it turns to gold
    /// and sinks into the flame.
    private func drawHead(_ context: GraphicsContext, time: Double) {
        let sunk = ramp(time, SparkTiming.landing - 0.03, 0.17)
        let light = ramp(time, SparkTiming.gather, 0.07) * (1 - sunk)
        guard light > 0 else { return }
        let head = flight.position(after: time - SparkTiming.liftOff)
        if sunk > 0 {
            glow(context, at: head, radius: 15, [
                .init(color: Self.flame.opacity(0.80 * light), location: 0),
                .init(color: Self.flame.opacity(0.62 * light), location: 0.45),
                .init(color: Self.flame.opacity(0), location: 1),
            ])
        }
        let white = 1 - ramp(time, SparkTiming.landing - 0.03, 0.05)
        glow(context, at: head, radius: 25, [
            .init(color: Self.ember.opacity(0.60 * light), location: 0),
            .init(color: Self.ember.opacity(0.30 * light), location: 0.35),
            .init(color: Self.ember.opacity(0.08 * light), location: 0.70),
            .init(color: Self.ember.opacity(0), location: 1),
        ])
        guard white > 0 else { return }
        glow(context, at: head, radius: 8.5, [
            .init(color: .white.opacity(white), location: 0),
            .init(color: Self.cream.opacity(white), location: 0.30),
            .init(color: Self.gold.opacity(0.62 * white), location: 0.58),
            .init(color: Self.gold.opacity(0), location: 1),
        ])
    }

    /// Where the head has just been: bright and wide behind it, then thinner,
    /// redder and fainter. A line of soft dots, evenly spaced however fast it flew.
    private func drawTail(_ context: GraphicsContext, flown: Double) {
        let span = 0.21, samples = 360
        guard flown > 0, flown < SparkTiming.flight + span else { return }
        let trail = (0...samples).map { flight.position(after: flown - Double($0) / Double(samples) * span) }
        let length = zip(trail, trail.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        let spacing = max(1.6, length / 180)
        var gone = 0.0
        for (index, spot) in trail.enumerated().dropFirst() {
            gone += hypot(spot.x - trail[index - 1].x, spot.y - trail[index - 1].y)
            guard gone >= spacing else { continue }
            let age = Double(index) / Double(samples)
            let color = age < 0.32 ? Self.cream.mixed(with: Self.gold, by: 0.35 + 0.65 * age / 0.32)
                      : age < 0.52 ? Self.gold.mixed(with: Self.ember, by: (age - 0.32) / 0.20)
                                   : Self.ember.mixed(with: Self.coal, by: (age - 0.52) / 0.48)
            let radius = 7.6 - 5.0 * pow(age, 0.75)
            // Dots overlap, so each adds its share of the brightness wanted there.
            let light = min(1, 0.74 * pow(1 - age, 1.7) * gone / (0.9 * radius))
            glow(context, at: spot, radius: radius, [
                .init(color: color.opacity(light), location: 0),
                .init(color: color.opacity(0.55 * light), location: 0.42),
                .init(color: color.opacity(0), location: 1),
            ])
            gone = 0
        }
    }

    /// A few tiny embers left along the way, that fall and go out.
    private func drawEmbers(_ context: GraphicsContext, flown: Double) {
        for ember in Self.embers {
            let age = flown - ember.leaves * SparkTiming.flight
            guard age > 0, age < ember.life else { continue }
            let origin = flight.position(after: ember.leaves * SparkTiming.flight)
            let fall = 8 * age + 0.5 * 150 * age * age
            let spot = CGPoint(x: origin.x + ember.drift * age, y: origin.y + fall)
            let light = 0.85 * pow(1 - age / ember.life, 0.8)
            glow(context, at: spot, radius: ember.size * 2.9, [
                .init(color: Self.cream.opacity(light), location: 0),
                .init(color: Self.gold.opacity(0.75 * light), location: 0.28),
                .init(color: Self.ember.opacity(0.26 * light), location: 0.48),
                .init(color: Self.ember.opacity(0), location: 1),
            ])
        }
    }

    private struct Ember {
        let leaves: Double      // how far into the flight
        let drift: Double       // sideways, points per second
        let size: Double
        let life: Double
    }

    private static let embers = [
        Ember(leaves: 0.16, drift: 10, size: 1.3, life: 0.36),
        Ember(leaves: 0.27, drift: 16, size: 1.6, life: 0.42),
        Ember(leaves: 0.38, drift: 9, size: 1.4, life: 0.38),
        Ember(leaves: 0.48, drift: 20, size: 1.7, life: 0.44),
        Ember(leaves: 0.58, drift: 12, size: 1.4, life: 0.40),
        Ember(leaves: 0.68, drift: 18, size: 1.6, life: 0.40),
        Ember(leaves: 0.80, drift: 8, size: 1.5, life: 0.36),
    ]

    private func glow(_ context: GraphicsContext, at center: CGPoint, radius: Double, _ stops: [Gradient.Stop]) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                            width: radius * 2, height: radius * 2)),
                     with: .radialGradient(Gradient(stops: stops), center: center,
                                           startRadius: 0, endRadius: radius))
    }

    /// 0 before `start`, 1 once `duration` has passed, smooth in between.
    private func ramp(_ time: Double, _ start: Double, _ duration: Double) -> Double {
        let t = min(1, max(0, (time - start) / duration))
        return t * t * (3 - 2 * t)
    }

    // MARK: Colours

    fileprivate struct Tone {
        let red, green, blue: Double
        var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
        func opacity(_ value: Double) -> Color { color.opacity(value) }
        func mixed(with other: Tone, by amount: Double) -> Tone {
            Tone(red: red + (other.red - red) * amount,
                 green: green + (other.green - green) * amount,
                 blue: blue + (other.blue - blue) * amount)
        }
    }

    private static let cream = Tone(red: 1, green: 0.93, blue: 0.76)
    private static let gold = Tone(red: 1, green: 0.74, blue: 0.34)
    private static let flame = Tone(red: 0.86, green: 0.62, blue: 0.06)
    private static let ember = Tone(red: 0.98, green: 0.52, blue: 0.16)
    private static let coal = Tone(red: 0.80, green: 0.30, blue: 0.10)
}

// MARK: - Measuring both ends

/// The centres of the tapped check and of the flame, wherever they really are.
enum SparkEnd { case check, flame }

struct SparkEndsKey: PreferenceKey {
    static let defaultValue: [SparkEnd: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [SparkEnd: Anchor<CGPoint>],
                       nextValue: () -> [SparkEnd: Anchor<CGPoint>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks this view's centre as one end of the flight while `active`.
    func sparkEnd(_ end: SparkEnd, active: Bool) -> some View {
        anchorPreference(key: SparkEndsKey.self, value: .center) { active ? [end: $0] : [:] }
    }
}

// MARK: - Landing

/// The flame flaring up as the spark reaches it, then settling with a small spring.
struct FlameFlare: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { content, scale in
            content.scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: 0.8))
        } keyframes: { _ in
            CubicKeyframe(1.36, duration: 0.05)
            LinearKeyframe(1.33, duration: 0.03)
            SpringKeyframe(1, duration: 0.5, spring: Spring(response: 0.26, dampingRatio: 0.62))
        }
    }
}

/// The chip's own light: it fills with orange as the spark lands, then cools.
/// Three layers, because they sit behind, inside and around the chip.
struct ChipGlow: View {
    enum Layer { case halo, fill, edge }
    let layer: Layer
    let trigger: Int
    let isCalm: Bool

    nonisolated private struct Light {
        var heat: Double = 0    // the glow
        var rim: Double = 0     // the orange edge, which cools last
        var ring: Double = 1    // the ring's way out, 0 to 1
    }

    var body: some View {
        Color.clear.keyframeAnimator(initialValue: Light(), trigger: trigger) { _, light in
            switch layer {
            case .halo: halo(light)
            case .fill: Capsule().fill(Self.orange.opacity((isCalm ? 0.42 : 0.76) * light.heat))
            case .edge: edge(light)
            }
        } keyframes: { _ in
            KeyframeTrack(\.heat) {
                if isCalm {
                    CubicKeyframe(1, duration: 0.25)
                    CubicKeyframe(0, duration: 0.75)
                } else {
                    LinearKeyframe(1, duration: 0.02)
                    LinearKeyframe(0.66, duration: 0.07)
                    LinearKeyframe(0.50, duration: 0.07)
                    LinearKeyframe(0.29, duration: 0.14)
                    LinearKeyframe(0.15, duration: 0.14)
                    LinearKeyframe(0.04, duration: 0.22)
                    LinearKeyframe(0, duration: 0.16)
                }
            }
            KeyframeTrack(\.rim) {
                CubicKeyframe(1, duration: isCalm ? 0.25 : 0.02)
                CubicKeyframe(isCalm ? 0 : 0.45, duration: isCalm ? 0.75 : 0.40)
                CubicKeyframe(0, duration: isCalm ? 0.01 : 0.58)
            }
            KeyframeTrack(\.ring) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.45)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    nonisolated private func halo(_ light: Light) -> some View {
        Ellipse()
            .fill(EllipticalGradient(colors: [Self.orange.opacity(0.42), Self.orange.opacity(0.17),
                                              Self.orange.opacity(0)],
                                     center: .center, startRadiusFraction: 0.08, endRadiusFraction: 0.5))
            .padding(.horizontal, -62)
            .padding(.vertical, -66)
            .blendMode(.plusLighter)
            .opacity((isCalm ? 0.6 : 1) * light.heat)
    }

    nonisolated private func edge(_ light: Light) -> some View {
        // Out quickly, then slower, thinning and fading as it goes.
        let way = 1 - (1 - light.ring) * (1 - light.ring)
        return ZStack {
            Capsule().strokeBorder(Self.orange.opacity(0.75 * light.rim), lineWidth: 1.2)
            if !isCalm {
                Capsule(style: .circular)
                    .stroke(Self.flash.opacity(0.95 * (1 - pow(light.ring, 1.4))), lineWidth: 2.6 - 1.6 * way)
                    // Yellow-hot for its first moment.
                    .overlay(Capsule(style: .circular)
                        .stroke(Self.spark.opacity(max(0, 1 - light.ring * 6)), lineWidth: 2.6))
                    .padding(-12 * way)
            }
        }
    }

    nonisolated private static let orange = Color(hex: 0xF08C3C)
    nonisolated private static let flash = Color(hex: 0xFFE3C8)
    nonisolated private static let spark = Color(hex: 0xFFEE7A)
}

/// A number whose digits roll like a counter's wheels: up and out at the top as
/// it grows, the other way as it falls. Only the digits that change move.
struct RollingNumber: View, Animatable {
    /// Between two whole numbers while it is rolling.
    var value: Double
    @ScaledMetric(relativeTo: .subheadline) private var step: CGFloat = 19

    init(_ number: Int) { value = Double(number) }

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let places = Self.places(in: value)
        HStack(spacing: 0) {
            ForEach((0..<places).reversed(), id: \.self) { place in
                wheel(at: Self.position(of: place, in: value), isLeading: place > 0 && place == places - 1)
            }
        }
        // They leave through the chip's edges, not over them.
        .padding(.vertical, 5)
        .clipped()
        .padding(.vertical, -5)
    }

    private func wheel(at position: Double, isLeading: Bool) -> some View {
        let lower = position.rounded(.down), turned = position - lower
        return Text("0").hidden()
            .overlay {
                digit(Int(lower), isLeading: isLeading)
                    .offset(y: -step * turned)
                    .opacity(1 - turned)
            }
            .overlay {
                if turned > 0.001 {
                    digit(Int(lower) + 1, isLeading: isLeading)
                        .offset(y: step * (1 - turned))
                        .opacity(turned)
                }
            }
            // A new first digit makes room for itself as it comes in.
            .frame(width: isLeading && lower == 0 ? 0 : nil)
    }

    private func digit(_ number: Int, isLeading: Bool) -> some View {
        Text(isLeading && number == 0 ? "" : "\(number % 10)").fixedSize()
    }

    /// How many digits it takes, counting one that is only just coming in.
    static func places(in value: Double) -> Int {
        String(max(0, Int(value.rounded(.up)))).count
    }

    /// Which digit a wheel shows, counting on past 9. The last one turns with the
    /// number; the others only while the wheel beside them goes from 9 to 0.
    static func position(of place: Int, in value: Double) -> Double {
        let value = max(0, value)
        guard place > 0 else { return value }
        let size = pow(10, Double(place))
        let whole = (value / size).rounded(.down)
        return whole + max(0, value - whole * size - (size - 1))
    }
}
