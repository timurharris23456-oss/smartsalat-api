//
//  SkyBackground.swift
//  salattracker
//
//  The time-of-day sky painted behind the Salat Tracker hero. It is one scene
//  that turns from phase to phase: the colours blend, the sun glides lower
//  through the afternoon and the moon rises at night. Everything is drawn with
//  gradients and simple shapes (no live blurs), scrolling only moves finished
//  pieces around, and the few things that move on their own live in LivingSky.
//
//  It is pinned to the top edge and stretches when the page is pulled down. The
//  sun, moon, stars and clouds move a little slower than the text (parallax).
//

import SwiftUI

struct SkyBackground: View {
    let phase: SkyPhase
    /// The scroll view's coordinate space, for the stretch and the parallax.
    let scrollSpace: String
    var reduceMotion: Bool = false
    /// Whether clouds and stars may move right now.
    var isLive: Bool = true
    /// Goes up each time the day is completed here; sends a glow across the sky.
    var celebration: Int = 0

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                gradient
                horizon(width: size.width)
                stars.modifier(parallax(0.74))
                bodies(in: size).modifier(parallax(0.80))
                clouds.modifier(parallax(0.88))
                CompletionGlow(trigger: celebration, reduceMotion: reduceMotion)
                    .position(x: size.width / 2, y: size.height * 0.45)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(OpenTopRectangle())
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [SkyTone.page.opacity(0), SkyTone.page],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 130)
            }
        }
        .animation(turn, value: phase)
        .accessibilityHidden(true)
    }

    /// How the sky turns: unhurried, and slowest into the "All 5 prayed" night.
    /// It waits a beat so the check that caused it is seen first.
    private var turn: Animation {
        if reduceMotion { return .easeInOut(duration: 0.4) }
        return phase == .allDone ? .easeInOut(duration: 1.8).delay(0.3)
                                 : .easeInOut(duration: 1.1).delay(0.15)
    }

    private func parallax(_ speed: CGFloat) -> Parallax {
        Parallax(speed: reduceMotion ? 1 : speed, space: scrollSpace)
    }

    // MARK: Colours

    private var gradient: some View {
        let space = scrollSpace
        return Rectangle()
            .fill(LinearGradient(stops: Self.stops(for: phase), startPoint: .top, endPoint: .bottom))
            // Pulling down stretches the colours up to the top edge.
            .visualEffect { content, proxy in
                let pull = max(0, proxy.frame(in: .named(space)).minY)
                return content.scaleEffect(y: 1 + pull / max(1, proxy.size.height), anchor: .bottom)
            }
    }

    /// Colours sampled from the mockup, by how far down the sky they sit. Every
    /// sky has six, so one blends smoothly into the next.
    static func stops(for phase: SkyPhase) -> [Gradient.Stop] {
        let sky: [(CGFloat, UInt)] = switch phase {
        case .fajr:
            [(0, 0x0B112F), (0.22, 0x161A40), (0.40, 0x282455),
             (0.55, 0x3F3068), (0.70, 0x86596F), (1, 0xD08A68)]
        case .dhuhr:
            [(0, 0x134077), (0.22, 0x145895), (0.40, 0x216AB1),
             (0.55, 0x4E88C4), (0.70, 0x7BA8D6), (1, 0x9CC3E6)]
        case .asr:
            [(0, 0x26437A), (0.22, 0x445183), (0.40, 0x64668A),
             (0.55, 0x977F7C), (0.70, 0xB07C62), (1, 0xC98F55)]
        case .maghrib:
            [(0, 0x2B1E54), (0.25, 0x6B2E6E), (0.50, 0xB5456B),
             (0.62, 0xCE5855), (0.75, 0xE86B3F), (1, 0xF4993D)]
        case .isha:
            [(0, 0x0A0F26), (0.25, 0x0E1532), (0.50, 0x111A3E),
             (0.65, 0x141D44), (0.80, 0x17204A), (1, 0x1B2450)]
        case .allDone:
            // Deeper at the top, with a hint of warmth at the horizon.
            [(0, 0x060A1C), (0.25, 0x0A0F2A), (0.50, 0x0F1538),
             (0.66, 0x1A1A45), (0.82, 0x3A2B4C), (1, 0x6A4348)]
        }
        return sky.map { Gradient.Stop(color: Color(hex: $0.1), location: $0.0) }
    }

    /// Sunset's soft light along the horizon.
    private func horizon(width: CGFloat) -> some View {
        RadialGradient(colors: [Color(hex: 0xFFD08A).opacity(0.9),
                                Color(hex: 0xF4993D).opacity(0.35), .clear],
                       center: .init(x: 0.5, y: 1.02), startRadius: 0, endRadius: width * 0.72)
            .opacity(phase == .maghrib ? 1 : 0)
    }

    // MARK: Sun and moon

    private func bodies(in size: CGSize) -> some View {
        let w = size.width, h = size.height
        // Out of sight, the sun waits below the horizon and the moon lower down,
        // so each one rises into place and sinks away.
        let sun: (x: CGFloat, y: CGFloat, color: UInt, visible: Bool) = switch phase {
        case .dhuhr: (0.92, 0.36, 0xFFF4CE, true)
        case .asr: (0.83, 0.56, 0xFFE2A6, true)
        case .maghrib: (0.74, 0.98, 0xFFC27A, false)
        case .fajr, .isha, .allDone: (0.92, 0.80, 0xFFE2A6, false)
        }
        let moon: (x: CGFloat, y: CGFloat, visible: Bool) = switch phase {
        case .isha: (0.82, 0.34, true)
        // Out to the side of the wider "All 5 prayed", and above it.
        case .allDone: (0.92, 0.32, true)
        default: (0.82, 0.48, false)
        }
        return ZStack {
            Sun(color: Color(hex: sun.color))
                .frame(width: w * 0.18, height: w * 0.18)
                .position(x: w * sun.x, y: h * sun.y)
                .opacity(sun.visible ? 1 : 0)
            Moon()
                .frame(width: w * 0.10, height: w * 0.10)
                .position(x: w * moon.x, y: h * moon.y)
                .opacity(moon.visible ? 1 : 0)
        }
        // With Reduce Motion they fade in place instead of travelling.
        .id(reduceMotion ? phase : nil)
        .transition(.opacity)
    }

    // MARK: Stars and clouds

    private var stars: some View {
        ZStack {
            if phase == .fajr {
                StarField(count: 14, seed: 1, maxY: 0.42, opacity: 0.45)
                    .transition(.opacity)
            }
            if phase == .isha || phase == .allDone {
                StarField(count: 30, seed: 7, maxY: 0.80, opacity: 0.85)
                    .transition(.opacity)
            }
            // A completed day brings out a few more.
            if phase == .allDone {
                StarField(count: 26, seed: 19, maxY: 0.72, opacity: 0.75)
                    .transition(.opacity)
            }
            if let scene = LivingSkyScene.of(phase), !scene.stars.isEmpty { living(scene) }
        }
    }

    private var clouds: some View {
        ZStack {
            if let scene = LivingSkyScene.of(phase), !scene.clouds.isEmpty { living(scene) }
        }
    }

    private func living(_ scene: LivingSkyScene) -> some View {
        LivingSkyView(scene: scene, moves: !reduceMotion, isRunning: isLive)
            .id(scene)
            .transition(.opacity)
    }
}

// MARK: - Scrolling

/// Moves its content at a fraction of the page's scrolling speed. Only the
/// finished drawing is shifted, so nothing is laid out while scrolling.
private struct Parallax: ViewModifier {
    /// 1 moves with the text; lower values lag behind it.
    let speed: CGFloat
    let space: String

    func body(content: Content) -> some View {
        let speed = speed, space = space
        content.visualEffect { content, proxy in
            let scrolled = proxy.frame(in: .named(space)).minY
            return content.offset(y: max(-36, min(36, -scrolled * (1 - speed))))
        }
    }
}

/// The sky's bounds, open at the top so a pull-down can reach the screen's edge.
private struct OpenTopRectangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - 1000, width: rect.width, height: rect.height + 1000))
    }
}

// MARK: - Pieces

/// The warm light that spreads from the middle of the sky, once, when the fifth
/// prayer is marked, and fades as the night settles in.
private struct CompletionGlow: View {
    let trigger: Int
    let reduceMotion: Bool

    private struct Light {
        var scale: CGFloat = 0.25
        var opacity: Double = 0
    }

    var body: some View {
        Circle()
            .fill(RadialGradient(stops: [
                .init(color: Color(hex: 0xFFA640).opacity(0.50), location: 0),
                .init(color: Color(hex: 0xF7871B).opacity(0.24), location: 0.36),
                .init(color: Color(hex: 0xE8600F).opacity(0.07), location: 0.70),
                .init(color: Color(hex: 0xE8600F).opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: 210))
            .frame(width: 420, height: 420)
            // Adds light to the night, where covering it would look muddy.
            .blendMode(.plusLighter)
            .keyframeAnimator(initialValue: Light(), trigger: trigger) { content, light in
                content
                    .scaleEffect(reduceMotion ? 1 : light.scale)
                    .opacity(light.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    LinearKeyframe(0.25, duration: 0.25)
                    CubicKeyframe(1.0, duration: 1.0)
                    CubicKeyframe(1.75, duration: 1.9)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0.25)
                    CubicKeyframe(1, duration: 0.8)
                    CubicKeyframe(0, duration: 2.1)
                }
            }
            .allowsHitTesting(false)
    }
}

/// A soft-edged sun with a wide halo.
private struct Sun: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let d = geo.size.width
            ZStack {
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: color.opacity(0.80), location: 0),
                        .init(color: color.opacity(0.34), location: 0.42),
                        .init(color: color.opacity(0.09), location: 0.74),
                        .init(color: color.opacity(0), location: 1),
                    ], center: .center, startRadius: 0, endRadius: d * 1.6))
                    .frame(width: d * 3.2, height: d * 3.2)
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: color, location: 0.86),
                        .init(color: color.opacity(0), location: 1),
                    ], center: .center, startRadius: 0, endRadius: d * 0.53))
                    .frame(width: d * 1.06, height: d * 1.06)
            }
            .position(x: d / 2, y: d / 2)
        }
    }
}

/// A crescent moon: a disc with a bite cut out (so the sky shows through) and a
/// faint halo.
private struct Moon: View {
    private let color = Color(hex: 0xF3EEDC)

    var body: some View {
        GeometryReader { geo in
            let d = geo.size.width
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [color.opacity(0.30), color.opacity(0.08), color.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: d * 1.15))
                    .frame(width: d * 2.3, height: d * 2.3)
                    .offset(x: -d * 0.12, y: d * 0.06)
                Crescent().fill(color)
                    .frame(width: d, height: d)
            }
            .position(x: d / 2, y: d / 2)
        }
    }

    private struct Crescent: Shape {
        func path(in rect: CGRect) -> Path {
            let d = rect.width
            let bite = CGRect(x: rect.midX + d * 0.26 - d * 0.42, y: rect.midY - d * 0.12 - d * 0.42,
                              width: d * 0.84, height: d * 0.84)
            return Path(ellipseIn: rect).subtracting(Path(ellipseIn: bite))
        }
    }
}

/// A fixed scatter of small stars in the upper part of the sky, kept clear of the
/// text so none of them reads as a stray dot beside a letter.
struct StarField: View {
    let count: Int
    let seed: UInt64
    let maxY: CGFloat
    let opacity: Double
    /// Where there is text, as fractions of the sky.
    var textAreas = StarField.trackerText
    /// How large the stars are drawn.
    var size: CGFloat = 1

    private static let trackerText = [
        CGRect(x: 0.00, y: 0.10, width: 0.54, height: 0.12),   // logo and name
        CGRect(x: 0.20, y: 0.20, width: 0.60, height: 0.14),   // place, date, label
        CGRect(x: 0.10, y: 0.32, width: 0.80, height: 0.20),   // prayer name
        CGRect(x: 0.34, y: 0.50, width: 0.32, height: 0.13),   // Arabic name
    ]

    var body: some View {
        Canvas { context, size in
            var rng = SplitMix64(seed: seed)
            var placed: [CGPoint] = []
            // The limit only guards against a count that can't fit.
            for _ in 0..<(count * 40) where placed.count < count {
                let spot = CGPoint(x: rng.nextUnit(), y: rng.nextUnit() * maxY)
                let r = (0.8 + CGFloat(rng.nextUnit()) * 1.3) * self.size
                let a = opacity * (0.35 + rng.nextUnit() * 0.65)
                // Evenly scattered: no clumps, which read as dust rather than stars.
                guard !textAreas.contains(where: { $0.contains(spot) }),
                      !placed.contains(where: { hypot($0.x - spot.x, $0.y - spot.y) < 0.07 })
                else { continue }
                let rect = CGRect(x: spot.x * size.width, y: spot.y * size.height, width: r, height: r)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a)))
                placed.append(spot)
            }
        }
    }
}

/// Tiny deterministic PRNG so the star field is stable across redraws.
private struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func nextUnit() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }
}
