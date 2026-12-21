//
//  SkyBackground.swift
//  salattracker
//
//  The time-of-day sky painted behind the Salat Tracker hero. Each SkyPhase has
//  its own gradient plus light celestial decoration (stars, sun, moon, clouds).
//  Phases crossfade; nothing animates continuously, so it stays easy on the GPU
//  and respects Reduce Motion (the crossfade is dropped, the look is unchanged).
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
            Stars(count: 14, seed: 1, maxY: 0.45, opacity: 0.5, in: w, h)
        case .dhuhr:
            Sun(color: Color(hex: 0xFFF4CE), at: CGPoint(x: w * 0.78, y: h * 0.26),
                radius: w * 0.14, glow: w * 0.30)
            Clouds(in: w, h, tint: .white.opacity(0.8))
        case .asr:
            Sun(color: Color(hex: 0xFFE2A6), at: CGPoint(x: w * 0.74, y: h * 0.42),
                radius: w * 0.13, glow: w * 0.34)
            Clouds(in: w, h, tint: Color(hex: 0xFBE6C4).opacity(0.75))
        case .maghrib:
            Sun(color: Color(hex: 0xFFC773), at: CGPoint(x: w * 0.5, y: h * 0.96),
                radius: w * 0.22, glow: w * 0.5)
            Clouds(in: w, h, tint: Color(hex: 0xE9A77E).opacity(0.65))
        case .isha, .allDone:
            Stars(count: 26, seed: 7, maxY: 0.8, opacity: 0.85, in: w, h)
            CrescentMoon(skyColor: Color(hex: 0x0E1636))
                .frame(width: w * 0.16, height: w * 0.16)
                .position(x: w * 0.76, y: h * 0.26)
        }
    }
}

// MARK: - Pieces

/// A soft sun disc with a radial glow halo.
private struct Sun: View {
    let color: Color
    let at: CGPoint
    let radius: CGFloat
    let glow: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.9), color.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: glow))
                .frame(width: glow * 2, height: glow * 2)
            Circle()
                .fill(color)
                .frame(width: radius * 2, height: radius * 2)
                .blur(radius: 2)
        }
        .position(at)
    }
}

/// A couple of soft, blurred clouds.
private struct Clouds: View {
    let w: CGFloat
    let h: CGFloat
    let tint: Color

    init(in w: CGFloat, _ h: CGFloat, tint: Color) {
        self.w = w; self.h = h; self.tint = tint
    }

    var body: some View {
        ZStack {
            cloud(width: w * 0.42, height: h * 0.10)
                .position(x: w * 0.30, y: h * 0.40)
            cloud(width: w * 0.32, height: h * 0.08)
                .position(x: w * 0.68, y: h * 0.58)
        }
    }

    private func cloud(width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(tint)
            .frame(width: width, height: height)
            .blur(radius: 10)
    }
}

/// A crescent moon: a bright disc with an offset sky-colored disc cut out.
private struct CrescentMoon: View {
    let skyColor: Color

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .fill(Color(hex: 0xF3EEDC))
                    .shadow(color: Color(hex: 0xF3EEDC).opacity(0.5), radius: 8)
                Circle()
                    .fill(skyColor)
                    .frame(width: d * 0.84, height: d * 0.84)
                    .offset(x: d * 0.26, y: -d * 0.12)
            }
            .frame(width: d, height: d)
            .compositingGroup()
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
