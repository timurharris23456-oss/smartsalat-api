//
//  SkyPieces.swift
//  salattracker
//
//  What the sky is painted with: its colours at each time of day, the sun, the moon and
//  the stars. Shared by the Salat Tracker and the home screen widgets.
//

import SwiftUI

enum SkyColors {
    /// Colours sampled from the mockup, by how far down the sky they sit. Every
    /// sky has six, so one blends smoothly into the next.
    static func of(_ phase: SkyPhase) -> [(at: CGFloat, color: UInt)] {
        switch phase {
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
    }

    static func stops(for phase: SkyPhase) -> [Gradient.Stop] {
        of(phase).map { Gradient.Stop(color: Color(hex: $0.color), location: $0.at) }
    }
}

/// A soft-edged sun with a wide halo.
struct Sun: View {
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
struct Moon: View {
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
            for star in Self.stars(count: count, seed: seed, maxY: maxY, clearOf: textAreas) {
                let r = (0.8 + star.size * 1.3) * self.size
                let a = opacity * (0.35 + star.light * 0.65)
                let rect = CGRect(x: star.spot.x * size.width, y: star.spot.y * size.height, width: r, height: r)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a)))
            }
        }
    }

    /// Where the stars are, as parts of the sky's width and height.
    static func spots(count: Int, seed: UInt64, maxY: CGFloat, clearOf areas: [CGRect]) -> [CGPoint] {
        stars(count: count, seed: seed, maxY: maxY, clearOf: areas).map(\.spot)
    }

    private static func stars(count: Int, seed: UInt64, maxY: CGFloat,
                              clearOf areas: [CGRect]) -> [(spot: CGPoint, size: CGFloat, light: Double)] {
        var rng = SplitMix64(seed: seed)
        var placed: [(spot: CGPoint, size: CGFloat, light: Double)] = []
        // The limit only guards against a count that can't fit.
        for _ in 0..<(count * 40) where placed.count < count {
            let spot = CGPoint(x: rng.nextUnit(), y: rng.nextUnit() * maxY)
            let size = CGFloat(rng.nextUnit())
            let light = rng.nextUnit()
            // Evenly scattered: no clumps, which read as dust rather than stars.
            guard !areas.contains(where: { $0.contains(spot) }),
                  !placed.contains(where: { hypot($0.spot.x - spot.x, $0.spot.y - spot.y) < 0.07 })
            else { continue }
            placed.append((spot, size, light))
        }
        return placed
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
