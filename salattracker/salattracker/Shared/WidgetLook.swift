//
//  WidgetLook.swift
//  salattracker
//
//  The colours behind the home screen widgets and the places their stars keep clear of.
//  Plain values without any drawing, so tests can check that white text is easy to read on
//  all of them (WidgetLookTests).
//

import SwiftUI

extension Tint {
    /// How bright it looks, from 0 (black) to 1 (white).
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// How well white text stands out on it. 4.5 is what small text needs.
    var contrastWithWhite: Double { 1.05 / (luminance + 0.05) }

    /// The same colour, taken towards a darker one only as far as white text needs.
    func readable(towards dark: Tint) -> Tint {
        var tint = self
        for _ in 0..<40 where tint.contrastWithWhite < 4.6 { tint = tint.mixed(0.04, dark) }
        return tint
    }
}

enum WidgetLook {
    struct Stop: Equatable {
        let at: Double
        let tint: Tint
        var gradient: Gradient.Stop { .init(color: tint.color, location: at) }
    }

    /// Under the sky of the Full Day widget.
    static let page = Tint(hex: 0x140F1A)

    // MARK: The sky

    /// The Salat Tracker's sky, a little darker towards the bottom.
    static func sky(_ phase: SkyPhase) -> [Stop] {
        // In the tracker the lower sky lies behind the page; here it has small white text on
        // it. Only the last bit, below all text, is as bright as there.
        let colors: [(Double, UInt)] = switch phase {
        case .fajr: top(of: phase) + [(0.56, 0x41306A), (0.74, 0x84527A), (textEnd, 0xA35D77), (1, 0xB86D78)]
        case .dhuhr: top(of: phase) + [(0.60, 0x2869B2), (0.78, 0x2B72B9), (textEnd, 0x2F78BE), (1, 0x3E8BCB)]
        case .asr: top(of: phase) + [(0.56, 0x7F656E), (0.74, 0x9A6A57), (textEnd, 0xA06640), (1, 0xBE8049)]
        // Without the page over it, more of the evening's purple is left at the top.
        case .maghrib: [(0, 0x2F1B5E), (0.22, 0x55277A), (0.42, 0x7F3482), (0.58, 0xAA456E),
                        (0.76, 0xC04C5B), (textEnd, 0xC4503D), (1, 0xDC6C3C)]
        case .isha: top(of: phase) + [(0.65, 0x14194A), (0.82, 0x1A1D52), (1, 0x221F5A)]
        case .allDone: top(of: phase) + [(0.66, 0x17184A), (0.82, 0x231E52), (1, 0x3A2B4C)]
        }
        return colors.map { Stop(at: $0.0, tint: Tint(hex: $0.1)) }
    }

    /// No widget has text further down than this part of its height.
    static let textEnd = 0.92

    private static func top(of phase: SkyPhase) -> [(Double, UInt)] {
        SkyColors.of(phase).prefix(3).map { (Double($0.at), $0.color) }
    }

    // MARK: My rank

    /// The colours of a rank, or the dusk while nothing is prayed yet today.
    static func rank(_ look: StreakLook) -> [Stop] {
        let sky = look.sky
        let bottom = look.isDusk ? sky[1].mixed(0.35, sky[2]) : sky[2]
        return [Stop(at: 0, tint: sky[0]),
                Stop(at: 0.42, tint: sky[1].readable(towards: sky[0])),
                Stop(at: 0.92, tint: bottom.readable(towards: sky[0]))]
    }

    // MARK: Stars

    /// A fixed scatter of stars for one widget. The areas are where it has text, pictures
    /// or buttons, as parts of its width and height.
    struct Stars {
        let count: Int
        let seed: UInt64
        let maxY: CGFloat
        let areas: [CGRect]

        func spots(for phase: SkyPhase) -> [CGPoint] {
            StarField.spots(count: count(for: phase), seed: seed, maxY: maxY, clearOf: areas)
        }

        /// None in daylight, a few at dawn and dusk.
        func count(for phase: SkyPhase) -> Int {
            switch phase {
            case .dhuhr, .asr: 0
            case .fajr, .maghrib: count / 2
            case .isha, .allDone: count
            }
        }
    }

    static let nextStars = Stars(count: 12, seed: 5, maxY: 0.46, areas: [
        area(0.00, 0.00, 0.62, 0.21),   // "NEXT" or "TOMORROW"
        area(0.00, 0.35, 1.00, 0.65),   // name, time, countdown
        area(0.68, 0.04, 0.32, 0.34),   // sun or moon
    ])
    static let progressStars = Stars(count: 12, seed: 11, maxY: 0.50, areas: [
        area(0.18, 0.04, 0.64, 0.68),   // ring
        area(0.00, 0.74, 1.00, 0.26),   // next prayer
    ])
    static let streakStars = Stars(count: 7, seed: 3, maxY: 0.60, areas: [
        area(0.08, 0.05, 0.40, 0.50),   // flame
        area(0.42, 0.12, 0.58, 0.46),   // number
        area(0.00, 0.68, 1.00, 0.32),   // words, bar and badge
    ])
    static let todayStars = Stars(count: 22, seed: 8, maxY: 0.30, areas: [
        area(0.00, 0.06, 0.67, 0.24),   // name and countdown
        area(0.77, 0.05, 0.23, 0.23),   // streak
        area(0.00, 0.30, 1.00, 0.70),   // prayers
    ])
    static let friendsStars = Stars(count: 18, seed: 21, maxY: 0.21, areas: [
        area(0.00, 0.03, 0.40, 0.20),   // title
        area(0.00, 0.21, 1.00, 0.79),   // rows
    ])
    static let fullDayStars = Stars(count: 26, seed: 14, maxY: 0.33, areas: [
        area(0.00, 0.02, 0.44, 0.11),   // logo and name
        area(0.76, 0.02, 0.24, 0.10),   // streak
        area(0.00, 0.12, 0.66, 0.22),   // prayer, time, countdown
        area(0.74, 0.14, 0.22, 0.20),   // sun or moon
    ])

    private static func area(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}
