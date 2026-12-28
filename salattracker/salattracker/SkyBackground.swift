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
            .fill(LinearGradient(stops: SkyColors.stops(for: phase), startPoint: .top, endPoint: .bottom))
            // Pulling down stretches the colours up to the top edge.
            .visualEffect { content, proxy in
                let pull = max(0, proxy.frame(in: .named(space)).minY)
                return content.scaleEffect(y: 1 + pull / max(1, proxy.size.height), anchor: .bottom)
            }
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
        let k = Pad.isPad ? min(w, 800) : w   // no giant sun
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
                .frame(width: k * 0.18, height: k * 0.18)
                .position(x: w * sun.x, y: h * sun.y)
                .opacity(sun.visible ? 1 : 0)
            Moon()
                .frame(width: k * 0.10, height: k * 0.10)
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
