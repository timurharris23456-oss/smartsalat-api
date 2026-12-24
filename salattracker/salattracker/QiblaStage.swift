//
//  QiblaStage.swift
//  salattracker
//
//  Everything behind and around the words of the Qibla page: the night sky, the
//  globe with its light and shade, the way you face, the way to Makkah and the Kaaba.
//  All of it follows two numbers, how far there is left to turn and how golden the
//  page is, so every state blends into the next. The numbers in here were measured
//  from the design.
//

import SwiftUI

/// The page's colors, from blue (far away) through lilac (close) to gold (facing).
nonisolated struct QiblaMood: Equatable {
    /// From 0 to 1 as the Qibla comes close, and as it is faced.
    let close: Double
    let facing: Double

    init(left: Double, facing: Double) {
        let turned = min(1, max(0, (52 - abs(left)) / 38))
        close = turned * turned * (3 - 2 * turned)
        self.facing = facing
    }

    func blend(_ far: GlobeColor, _ near: GlobeColor, _ gold: GlobeColor) -> GlobeColor {
        far.blended(with: near, by: close).blended(with: gold, by: facing)
    }

    /// The light around the globe.
    var rim: GlobeColor {
        blend(GlobeColor(0.38, 0.51, 1), GlobeColor(0.70, 0.65, 0.78), GlobeColor(1, 0.68, 0.34))
    }
    /// The light on the globe itself, along its upper edge.
    var edge: GlobeColor {
        blend(GlobeColor(0.36, 0.486, 1), GlobeColor(0.68, 0.68, 1), GlobeColor(0.95, 0.70, 0.99))
    }
    /// What the map is multiplied with.
    var tint: GlobeColor {
        blend(GlobeColor(1, 1, 1), GlobeColor(1.45, 1.08, 1), GlobeColor(2.15, 1.24, 1.02))
    }
    /// The same for the sea where the light doesn't reach.
    var sea: GlobeColor {
        blend(GlobeColor(1, 1, 1), GlobeColor(0.92, 0.95, 1), GlobeColor(0.72, 0.80, 0.96))
    }
    /// The dots on the land.
    var dots: GlobeColor {
        blend(GlobeColor(0.64, 0.73, 1), GlobeColor(0.84, 0.80, 1), GlobeColor(1, 0.82, 0.80))
    }
}

// MARK: - Sky

struct QiblaSky: View {
    let compass: QiblaCompass
    /// Without a working compass the night stays blue.
    let followsCompass: Bool

    var body: some View {
        let mood = followsCompass ? QiblaMood(left: compass.left, facing: compass.facing)
            : QiblaMood(left: 180, facing: 0)
        ZStack {
            Self.far
            Self.close.opacity(mood.close)
            Self.facing.opacity(mood.facing)
            QiblaStars()
        }
        .animation(.easeOut(duration: 0.45), value: followsCompass)
        .accessibilityHidden(true)
    }

    private static let far = sky([
        (0, 0x040516), (0.06, 0x050618), (0.18, 0x05071C), (0.235, 0x090B24), (0.30, 0x0B0E2D),
        (0.36, 0x0E1135), (0.50, 0x12143E), (0.65, 0x141644), (0.72, 0x13143C), (0.765, 0x131234),
        (0.82, 0x10102A), (0.88, 0x100E23), (0.94, 0x0E0B16), (1, 0x0B080F),
    ])
    private static let close = sky([
        (0, 0x08061A), (0.06, 0x09071C), (0.18, 0x0D0920), (0.235, 0x110D28), (0.29, 0x171232),
        (0.36, 0x1B153A), (0.50, 0x241A42), (0.60, 0x2A1D46), (0.70, 0x2B1D41), (0.765, 0x271835),
        (0.82, 0x201428), (0.88, 0x1C1121), (0.94, 0x130D17), (1, 0x0F0A10),
    ])
    private static let facing = sky([
        (0, 0x0F0A21), (0.06, 0x100B22), (0.12, 0x140C24), (0.18, 0x1B1028), (0.235, 0x23132D),
        (0.29, 0x2C1A32), (0.36, 0x362036), (0.50, 0x4A2A3C), (0.60, 0x562E40), (0.70, 0x552C3E),
        (0.765, 0x452333), (0.82, 0x361C29), (0.88, 0x2A1621), (0.94, 0x190F17), (1, 0x100B11),
    ])

    private static func sky(_ stops: [(CGFloat, UInt)]) -> LinearGradient {
        LinearGradient(stops: stops.map { Gradient.Stop(color: Color(hex: $0.1), location: $0.0) },
                       startPoint: .top, endPoint: .bottom)
    }
}

/// They stay where they are, so they are drawn once.
private struct QiblaStars: View {
    var body: some View {
        ZStack {
            StarField(count: 60, seed: 41, maxY: 0.98, opacity: 0.62, textAreas: Self.words)
            StarField(count: 64, seed: 12, maxY: 0.98, opacity: 0.44, textAreas: Self.words)
                .colorMultiply(Color(hex: 0xFFDDB8))
        }
    }

    private static let words = [
        CGRect(x: 0.32, y: 0.06, width: 0.36, height: 0.06),   // the place
        CGRect(x: 0.12, y: 0.12, width: 0.76, height: 0.10),   // what to do
        CGRect(x: 0.04, y: 0.77, width: 0.92, height: 0.10),   // the numbers
    ]
}

// MARK: - Globe

/// The globe with everything on and around it. It draws outside its frame, which is
/// exactly as large as the globe.
struct QiblaStage: View, Animatable {
    let compass: QiblaCompass
    let path: QiblaPath
    let map: UIImage
    var radius: CGFloat
    /// Whether anything may move on its own.
    let isLive: Bool

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    var body: some View {
        let mood = QiblaMood(left: compass.left, facing: compass.facing)
        let pose = GlobePose(path: path, left: compass.left, radius: radius)
        ZStack {
            QiblaRays(radius: radius).opacity(mood.facing)
            GlobeHalo(radius: radius, color: mood.rim.color)
                .opacity(1 - 0.12 * mood.close * (1 - mood.facing))
            QiblaGlobe(map: map, pose: pose, tint: mood.tint, sea: mood.sea, dots: mood.dots,
                       glow: 0.45 + 0.25 * mood.close + 0.30 * mood.facing)
                .frame(width: radius * 2, height: radius * 2)
                .clipShape(Circle())
            GlobeShade(radius: radius)
            GlobeRim(radius: radius, color: mood.edge.color)
            QiblaLines(pose: pose, facing: mood.facing)
            QiblaMarks(pose: pose, facing: mood.facing, isLive: isLive)
        }
        .frame(width: radius * 2, height: radius * 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Brighter at the top, a little to the left.
private struct GlobeLightFall: View {
    let radius: CGFloat
    /// Half the width of what it is laid over.
    let reach: CGFloat

    var body: some View {
        let start = 0.5 - 0.5 * radius / (2 * reach), end = 0.5 + radius / (2 * reach)
        LinearGradient(colors: [.black, .black.opacity(0.33)],
                       startPoint: UnitPoint(x: 0.44, y: start), endPoint: UnitPoint(x: 0.60, y: end))
    }
}

/// The soft glow outside the globe.
private struct GlobeHalo: View {
    let radius: CGFloat
    let color: Color

    private static let reach: CGFloat = 62
    /// How bright it is this far from the edge.
    private static let falloff: [(CGFloat, Double)] = [
        (0, 1), (2, 0.96), (4, 0.86), (7, 0.68), (10, 0.55), (14, 0.42), (20, 0.29), (28, 0.17), (36, 0.09), (46, 0.035), (62, 0),
    ]

    var body: some View {
        let outer = radius + Self.reach
        RadialGradient(stops: Self.falloff.map {
            Gradient.Stop(color: color.opacity($0.1), location: $0.0 / Self.reach)
        }, center: .center, startRadius: radius - 0.5, endRadius: outer)
            .frame(width: outer * 2, height: outer * 2)
            .mask { GlobeLightFall(radius: radius, reach: outer) }
    }
}

/// Makes the flat picture round. It doesn't turn with the globe.
private struct GlobeShade: View {
    let radius: CGFloat

    var body: some View {
        // White, 78% gray and 26% gray, multiplied: the same as this much black.
        RadialGradient(stops: [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0.22), location: 0.45),
            .init(color: .black.opacity(0.74), location: 1),
        ], center: UnitPoint(x: 0.5 - 0.45 / 2, y: 0.5 - 0.5 / 2), startRadius: 0, endRadius: radius * 1.75)
            .frame(width: radius * 2, height: radius * 2)
            .clipShape(Circle())
    }
}

/// Light falling on the globe along its edge, from above and a little from the left.
private struct GlobeRim: View {
    let radius: CGFloat
    let color: Color

    private static let depth: CGFloat = 42
    private static let falloff: [(CGFloat, Double)] = [
        (42, 0), (31, 0.12), (20, 0.30), (12, 0.43), (6, 0.60), (2, 0.78), (0, 0.85),
    ]

    var body: some View {
        RadialGradient(stops: Self.falloff.map {
            Gradient.Stop(color: color.opacity($0.1), location: 1 - $0.0 / Self.depth)
        }, center: .center, startRadius: radius - Self.depth, endRadius: radius)
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0.10),
                    .init(color: .black.opacity(0.78), location: 0.325),
                    .init(color: .black.opacity(0.38), location: 0.625),
                    .init(color: .black.opacity(0.26), location: 0.79),
                    .init(color: .black.opacity(0.17), location: 0.97),
                ], startPoint: UnitPoint(x: 0.325, y: 0.03), endPoint: UnitPoint(x: 0.675, y: 0.97))
            }
            .frame(width: radius * 2, height: radius * 2)
            .clipShape(Circle())
    }
}

/// Light from behind the top of the globe. Only its strength ever changes.
private struct QiblaRays: View {
    let radius: CGFloat

    /// Degrees between the rays, and the first one's end, clockwise from the right.
    /// They don't add up to a full circle: the rest is behind the globe.
    private static let gap = 20.4, first = 127.6, count = 17
    private static let gold = Color(hex: 0xFFD8A8)
    /// Each ray has a sharper and a softer side, with a little light left in between.
    private static let shape: [(Double, Double)] = [
        (0, 0.14), (0.10, 0.33), (0.20, 0.87), (0.27, 1), (0.36, 0.95), (0.50, 0.64), (0.66, 0.35), (0.82, 0.18),
    ]

    var body: some View {
        let reach = radius * 1.72
        AngularGradient(stops: (0..<Self.count).flatMap { ray in
            Self.shape.map { Gradient.Stop(color: Self.gold.opacity($0.1),
                                           location: (Double(ray) + $0.0) * Self.gap / 360) }
        } + [.init(color: Self.gold.opacity(0), location: Double(Self.count) * Self.gap / 360)],
                        center: .center, startAngle: .degrees(Self.first), endAngle: .degrees(Self.first + 360))
            .mask {
                RadialGradient(stops: [
                    .init(color: .black.opacity(0.24), location: 0),
                    .init(color: .black.opacity(0.195), location: 0.27),
                    .init(color: .black.opacity(0.166), location: 0.44),
                    .init(color: .black.opacity(0.120), location: 0.575),
                    .init(color: .black.opacity(0.066), location: 0.71),
                    .init(color: .black.opacity(0.034), location: 0.845),
                    .init(color: .black.opacity(0), location: 1),
                ], center: .center, startRadius: 0, endRadius: reach)
            }
            .frame(width: reach * 2, height: reach * 2)
            .offset(y: -radius * 0.805)
    }
}

// MARK: - Lines

/// The way you face, and the way to Makkah.
private struct QiblaLines: View {
    let pose: GlobePose
    let facing: Double

    private static let margin: CGFloat = 24
    private static let gold = Color(hex: 0xFBC05B)
    private static let core = Color(hex: 0xFDEFCB)
    private static let orange = Color(hex: 0xFF9828)

    var body: some View {
        let side = (pose.radius + Self.margin) * 2
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)

            var ahead = Path()
            ahead.move(to: pose.you)
            ahead.addLine(to: CGPoint(x: 0, y: -pose.radius + 1.5))
            context.stroke(ahead, with: .color(.white.opacity(1 - facing)),
                           style: StrokeStyle(lineWidth: 3.6, lineCap: .round, dash: [0.01, 9.5]))

            var way = Path()
            way.addLines(pose.goldLine)
            func draw(_ width: CGFloat, _ color: Color) {
                context.stroke(way, with: .color(color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            let calm = 1 - 0.75 * facing
            for (width, strength) in Self.glow { draw(width, Self.orange.opacity(strength * calm)) }
            let wider = 1 + 0.2 * facing
            draw(5 * wider, Self.gold)
            draw(3.2 * wider, Self.core.opacity(0.5))
            draw(2 * wider, Self.core)
        }
        .frame(width: side, height: side)
    }

    /// Many faint strokes on top of each other: a soft glow without a blur, which would
    /// have to be worked out again for every frame. Together they fall off like a bell.
    private static let glow: [(CGFloat, Double)] = {
        func bell(_ distance: Double) -> Double { 0.55 * exp(-distance * distance / 92) }
        var strokes: [(CGFloat, Double)] = []
        for step in 0..<18 {
            let outer = 21 - Double(step)
            strokes.append((outer * 2, 1 - (1 - bell(outer - 0.5)) / (1 - bell(outer + 0.5))))
        }
        return strokes
    }()
}

// MARK: - Kaaba and you

private struct QiblaMarks: View {
    let pose: GlobePose
    let facing: Double
    let isLive: Bool

    var body: some View {
        let scale = pose.radius / 172
        let isHidden = smooth(pose.hidden / 0.35)
        let size = (62 + 16 * facing - 8 * isHidden) * scale
        let kaaba = self.kaaba(scale: scale, isHidden: isHidden)
        let name = CGPoint(x: pose.you.x, y: pose.you.y + 32.5)
        // With the Kaaba right behind you, the name moves out of its way.
        let crowding = smooth((66 - hypot(kaaba.x - name.x, kaaba.y - name.y)) / 22)
        ZStack {
            QiblaYou(isLive: isLive).offset(x: pose.you.x, y: pose.you.y)
            KaabaMark(size: size)
                .opacity(1 - 0.35 * isHidden)
                .offset(x: kaaba.x, y: kaaba.y)
            QiblaYouName().opacity(1 - crowding).offset(x: name.x, y: name.y)
            QiblaYouName().opacity(crowding).offset(x: name.x, y: pose.you.y - 32.5)
        }
    }

    /// The picture stands on the spot instead of covering it, and never leaves the
    /// screen at the sides of the globe. Behind you it hangs lower, clear of your dot.
    private func kaaba(scale: Double, isHidden: Double) -> CGPoint {
        let most = pose.radius - 8 * scale
        let lower = isHidden * smooth(pose.makkah.y / (0.8 * pose.radius))
        return CGPoint(x: min(most, max(-most, pose.makkah.x)),
                       y: pose.makkah.y - (14 - 13 * lower) * scale)
    }

    private func smooth(_ value: Double) -> Double {
        let share = min(1, max(0, value))
        return share * share * (3 - 2 * share)
    }
}

private struct KaabaMark: View {
    let size: CGFloat

    private static let gold = Color(hex: 0xF0B45F)

    var body: some View {
        RadialGradient(stops: [
            .init(color: Self.gold.opacity(0.85), location: 0),
            .init(color: Self.gold.opacity(0.62), location: 0.44),
            .init(color: Self.gold.opacity(0.38), location: 0.60),
            .init(color: Self.gold.opacity(0.16), location: 0.77),
            .init(color: Self.gold.opacity(0), location: 1),
        ], center: .center, startRadius: 0, endRadius: size * 0.97)
            .frame(width: size * 1.94, height: size * 1.94)
            .overlay {
                Image("Kaaba")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            }
    }
}

private struct QiblaYou: View {
    let isLive: Bool

    var body: some View {
        ZStack {
            QiblaPulse(isLive: isLive)
            Ellipse().fill(.white.opacity(0.15)).frame(width: 53, height: 38)
            Ellipse().fill(.white.opacity(0.24)).frame(width: 36, height: 25)
            Circle().fill(.white).frame(width: 18, height: 18)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            Circle().fill(Color(hex: 0xF29A1F)).frame(width: 11, height: 11)
        }
    }
}

/// A ring that slowly spreads over the ground around you.
private struct QiblaPulse: View {
    let isLive: Bool
    private static let period = 3.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isLive)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate / Self.period
            let share = isLive ? time - time.rounded(.down) : 1
            let grown = 1 - pow(1 - share, 2)
            Ellipse()
                .stroke(.white.opacity(0.34 * (1 - share) * min(1, share * 6)), lineWidth: 1.5)
                .frame(width: 30 + 42 * grown, height: (30 + 42 * grown) * 0.71)
        }
        .frame(width: 72, height: 52)
    }
}

private struct QiblaYouName: View {
    var body: some View {
        Text("You")
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 26)
            .background(Color(hex: 0x0F0F26).opacity(0.82), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1))
    }
}
