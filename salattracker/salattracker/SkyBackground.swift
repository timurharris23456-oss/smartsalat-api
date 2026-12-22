//
//  SkyBackground.swift
//  salattracker
//
//  The time-of-day sky painted behind the Salat Tracker hero. Each SkyPhase has
//  its own gradient plus light celestial decoration (stars, sun, moon, clouds).
//  Phases crossfade; nothing animates continuously, so it stays easy on the GPU
//  and respects Reduce Motion (the crossfade is dropped, the look is unchanged).
//  Everything is clipped to the sky's own bounds so no sun or cloud spills into
//  the list below.
//

import SwiftUI

struct SkyBackground: View {
    let phase: SkyPhase
    var reduceMotion: Bool = false

    var body: some View {
        ZStack {
            ForEach(SkyPhase.allCases, id: \.self) { p in
                SkyLayer(phase: p)
                    .opacity(p == phase ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: phase)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// One phase's gradient + decoration, drawn proportionally to its space.
private struct SkyLayer: View {
    let phase: SkyPhase

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                decoration(w: w, h: h)
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    // MARK: Gradients

    private var colors: [Color] {
        switch phase {
        case .fajr:
            [Color(hex: 0x14214E), Color(hex: 0x3B3A6E),
             Color(hex: 0x8C5A86), Color(hex: 0xD98A6B), Color(hex: 0xECAB79)]
        case .dhuhr:
            [Color(hex: 0x2E79C9), Color(hex: 0x4F9BE0),
             Color(hex: 0x8FC6F0), Color(hex: 0xC2E2F6)]
        case .asr:
            [Color(hex: 0x4E7CB0), Color(hex: 0x9E8A73),
             Color(hex: 0xD9A866), Color(hex: 0xF0C77C)]
        case .maghrib:
            [Color(hex: 0x2B1E54), Color(hex: 0x6B2E6E),
             Color(hex: 0xB5456B), Color(hex: 0xE86B3F), Color(hex: 0xF4993D)]
        case .isha, .allDone:
            [Color(hex: 0x0A0F26), Color(hex: 0x111A3E), Color(hex: 0x1B2450)]
        }
    }

    // MARK: Decoration

    @ViewBuilder
    private func decoration(w: CGFloat, h: CGFloat) -> some View {
        switch phase {
        case .fajr:
            Stars(count: 14, seed: 1, maxY: 0.4, opacity: 0.45, in: w, h)
        case .dhuhr:
            SunDisc(color: Color(hex: 0xFFF4CE), at: CGPoint(x: w * 0.82, y: h * 0.13),
                    radius: w * 0.10, glow: w * 0.30)
            // Soft clouds sit between the top row and the name, never on either.
            Cloud(tint: .white.opacity(0.5), scale: 1.0)
                .frame(width: w * 0.44, height: h * 0.07)
                .position(x: w * 0.26, y: h * 0.24)
            Cloud(tint: .white.opacity(0.4), scale: 0.8)
                .frame(width: w * 0.32, height: h * 0.06)
                .position(x: w * 0.76, y: h * 0.29)
        case .asr:
            // A lower sun sitting just above a soft horizon band.
            SunDisc(color: Color(hex: 0xFFE2A6), at: CGPoint(x: w * 0.78, y: h * 0.14),
                    radius: w * 0.09, glow: w * 0.26)
            Cloud(tint: Color(hex: 0xFBE6C4).opacity(0.45), scale: 1.0)
                .frame(width: w * 0.42, height: h * 0.07)
                .position(x: w * 0.26, y: h * 0.24)
        case .maghrib:
            // Sunset: only a soft glow at the horizon, no hard-edged disc.
            RadialGradient(colors: [Color(hex: 0xFFD08A).opacity(0.9),
                                    Color(hex: 0xF4993D).opacity(0.35),
                                    .clear],
                           center: .init(x: 0.5, y: 1.02),
                           startRadius: 0, endRadius: w * 0.72)
            Cloud(tint: Color(hex: 0xE9A77E).opacity(0.42), scale: 1.0)
                .frame(width: w * 0.42, height: h * 0.06)
                .position(x: w * 0.26, y: h * 0.22)
            Cloud(tint: Color(hex: 0xD98A86).opacity(0.38), scale: 0.85)
                .frame(width: w * 0.32, height: h * 0.055)
                .position(x: w * 0.76, y: h * 0.28)
        case .isha, .allDone:
            Stars(count: 26, seed: 7, maxY: 0.8, opacity: 0.85, in: w, h)
            CrescentMoon()
                .frame(width: w * 0.10, height: w * 0.10)
                .position(x: w * 0.82, y: h * 0.30)
        }
    }
}

// MARK: - Pieces

/// A soft sun disc with a radial glow halo (noon / afternoon).
private struct SunDisc: View {
    let color: Color
    let at: CGPoint
    let radius: CGFloat
    let glow: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: glow))
                .frame(width: glow * 2, height: glow * 2)
            Circle()
                .fill(color)
                .frame(width: radius * 2, height: radius * 2)
                .blur(radius: 3)
        }
        .position(at)
    }
}

/// A cloud built from several overlapping, wide-and-thin blurred ellipses.
private struct Cloud: View {
    let tint: Color
    var scale: CGFloat = 1.0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                puff(w * 0.62, h * 0.9, x: w * 0.34, y: h * 0.58)
                puff(w * 0.5, h * 0.75, x: w * 0.58, y: h * 0.48)
                puff(w * 0.7, h * 0.55, x: w * 0.5, y: h * 0.7)
                puff(w * 0.42, h * 0.62, x: w * 0.74, y: h * 0.62)
            }
            .blur(radius: 7 * scale)
        }
    }

    private func puff(_ w: CGFloat, _ h: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Ellipse()
            .fill(tint)
            .frame(width: w, height: h)
            .position(x: x, y: y)
    }
}

/// A crescent moon: a bright disc with an offset disc *masked out* (not painted
/// over), so the sky and stars stay visible through the crescent's bite. A soft
/// glow traces the lit shape.
private struct CrescentMoon: View {
    private let moon = Color(hex: 0xF3EEDC)

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            Circle()
                .fill(moon)
                .overlay {
                    // destinationOut erases the overlap, leaving real transparency.
                    Circle()
                        .fill(Color.black)
                        .frame(width: d * 0.84, height: d * 0.84)
                        .offset(x: d * 0.26, y: -d * 0.12)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .shadow(color: moon.opacity(0.55), radius: d * 0.16)
                .frame(width: d, height: d)
        }
    }
}

/// A deterministic scatter of small stars in the upper part of the sky.
private struct Stars: View {
    let count: Int
    let seed: UInt64
    let maxY: CGFloat
    let opacity: Double
    let w: CGFloat
    let h: CGFloat

    init(count: Int, seed: UInt64, maxY: CGFloat, opacity: Double, in w: CGFloat, _ h: CGFloat) {
        self.count = count; self.seed = seed; self.maxY = maxY
        self.opacity = opacity; self.w = w; self.h = h
    }

    var body: some View {
        Canvas { context, size in
            var rng = SplitMix64(seed: seed)
            for _ in 0..<count {
                let x = CGFloat(rng.nextUnit()) * size.width
                let y = CGFloat(rng.nextUnit()) * size.height * maxY
                let r = 0.8 + CGFloat(rng.nextUnit()) * 1.4
                let a = opacity * (0.4 + rng.nextUnit() * 0.6)
                let rect = CGRect(x: x, y: y, width: r, height: r)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a)))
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
