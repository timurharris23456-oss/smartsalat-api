//
//  WidgetSky.swift
//  SalatWidgets
//
//  What is behind the home screen widgets: the Salat Tracker's sky at this time of day, or
//  the colours of my rank. Only gradients and small shapes, no blurs, because widgets get
//  little memory.
//

import SwiftUI
import WidgetKit

/// The sky at one time of day, with its clouds and stars.
struct WidgetSky: View {
    let phase: SkyPhase
    let stars: WidgetLook.Stars
    /// The middle of a cloud and its width, as parts of the widget. Nil where it would be
    /// behind text.
    var cloud: UnitPoint?
    var cloudWidth: CGFloat = 0.72
    /// How much of the height the sky has before it turns into the dark page. 1: all of it.
    var depth: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .top) {
                WidgetLook.page.color
                gradient.frame(height: size.height * depth)
                    .overlay(alignment: .bottom) {
                        if depth < 1 {
                            LinearGradient(colors: [WidgetLook.page.color.opacity(0), WidgetLook.page.color],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: size.height * depth * 0.52)
                        }
                    }
                if let cloud, let tint = cloudTint {
                    Cloud(tint: tint)
                        .frame(width: size.width * cloudWidth, height: size.width * cloudWidth * 0.34)
                        .position(x: size.width * cloud.x, y: size.height * cloud.y)
                }
                starField(stars, phase)
            }
        }
    }

    private var gradient: some View {
        LinearGradient(stops: WidgetLook.sky(phase).map(\.gradient), startPoint: .top, endPoint: .bottom)
    }

    private var cloudTint: Color? {
        switch phase {
        case .dhuhr: .white.opacity(0.34)
        case .asr: Color(hex: 0xFFE3C2).opacity(0.26)
        case .maghrib: Color(hex: 0xFF7A5C).opacity(0.20)
        case .fajr, .isha, .allDone: nil
        }
    }
}

/// The colours of my rank, or the calm dusk, with a light where the flame is.
struct WidgetRankSky: View {
    let look: StreakLook
    let stars: WidgetLook.Stars
    /// The light's middle and how far it reaches, as a part of the height.
    let light: UnitPoint
    var reach: CGFloat = 0.8
    var strength = 0.45

    var body: some View {
        // A pale light (Silver) needs less than a deep one, or white text on it gets lost.
        let strength = strength * min(1, 0.36 / look.glow.luminance)
        GeometryReader { geo in
            ZStack {
                LinearGradient(stops: WidgetLook.rank(look).map(\.gradient), startPoint: .top, endPoint: .bottom)
                RadialGradient(stops: [
                    .init(color: look.glow.color.opacity(strength), location: 0),
                    .init(color: look.glow.color.opacity(strength * 0.40), location: 0.45),
                    .init(color: look.glow.color.opacity(0), location: 1),
                ], center: light, startRadius: 0, endRadius: geo.size.height * reach)
                .opacity(look.isDusk ? 0.25 : 1)
                starField(stars, .maghrib)
            }
        }
    }
}

private func starField(_ stars: WidgetLook.Stars, _ phase: SkyPhase) -> some View {
    StarField(count: stars.count(for: phase), seed: stars.seed, maxY: stars.maxY,
              opacity: phase == .isha || phase == .allDone ? 0.75 : 0.55, textAreas: stars.areas, size: 0.75)
}

/// A soft cloud from a few round gradients.
private struct Cloud: View {
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let puffs: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, opacity: Double)] = [
                (0.50, 0.62, 1.00, 0.60, 0.75), (0.36, 0.50, 0.56, 0.72, 0.60), (0.62, 0.44, 0.46, 0.70, 0.55),
            ]
            ForEach(puffs, id: \.x) { puff in
                Ellipse()
                    .fill(EllipticalGradient(colors: [tint, tint.opacity(0)]))
                    .opacity(puff.opacity)
                    .frame(width: geo.size.width * puff.width, height: geo.size.height * puff.height)
                    .position(x: geo.size.width * puff.x, y: geo.size.height * puff.y)
            }
        }
    }
}

/// The sun or the moon at the top right. Dawn has neither, like the Salat Tracker.
/// It belongs to the content: on a tinted home screen the background is gone.
struct WidgetSun: View {
    let phase: SkyPhase
    let size: CGFloat

    var body: some View {
        Group {
            switch phase {
            case .dhuhr: Sun(color: Color(hex: 0xFFF7DC))
            case .asr: Sun(color: Color(hex: 0xFFEBBB))
            case .maghrib: Sun(color: Color(hex: 0xFFDFA6))
            case .isha, .allDone: Moon().padding(size * 0.08)
            case .fajr: Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The sun sinks through the afternoon: how much lower it is than at noon, in points.
    static func drop(_ phase: SkyPhase) -> CGFloat {
        switch phase {
        case .asr: 5
        case .maghrib: 13
        default: 0
        }
    }
}
