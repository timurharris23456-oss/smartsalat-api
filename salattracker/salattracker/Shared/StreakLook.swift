//
//  StreakLook.swift
//  salattracker
//
//  The colours of each rank, and the dusk while nothing is prayed yet today. Shared by
//  the SalatStreaks page and the widgets.
//

import SwiftUI
import UIKit

/// A colour that can be mixed.
struct Tint: Equatable {
    var r: Double, g: Double, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r / 255, g / 255, b / 255) }
    init(hex: UInt) { self.init(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) }

    static let white = Tint(255, 255, 255)

    func mixed(_ share: Double, _ other: Tint) -> Tint {
        var tint = self
        tint.r += (other.r - r) * share
        tint.g += (other.g - g) * share
        tint.b += (other.b - b) * share
        return tint
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var ui: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
}

struct StreakLook: Equatable {
    /// The page's colour below the sky.
    static let page = Tint(hex: 0x15100D)

    /// From the top of the screen down to the page's colour.
    let sky: [Tint]
    /// The light of the flame and the ring.
    let glow: Tint
    let isDusk: Bool

    private init(_ sky: [UInt], glow: Tint, isDusk: Bool = false) {
        self.sky = sky.map { Tint(hex: $0) }
        self.glow = glow
        self.isDusk = isDusk
    }

    /// Nothing prayed yet today: calm and blue, for every rank.
    static let dusk = StreakLook([0x0F1030, 0x232350, 0x3A3258, 0x231D2C], glow: Tint(130, 130, 172), isDusk: true)

    static func of(_ rank: StreakRank) -> StreakLook {
        switch rank {
        case .starter: StreakLook([0x1B0F3A, 0x4A1C4E, 0x8F3539, 0x4A2119], glow: Tint(255, 130, 40))
        case .bronze: StreakLook([0x1A1030, 0x46243E, 0x85452F, 0x40241A], glow: Tint(232, 128, 66))
        case .silver: StreakLook([0x10122E, 0x343A66, 0x727CA6, 0x363A52], glow: Tint(205, 218, 255))
        case .gold: StreakLook([0x1D1236, 0x5D2F4C, 0xB0642A, 0x553218], glow: Tint(255, 176, 46))
        case .platinum: StreakLook([0x0B1430, 0x1C4460, 0x2F828C, 0x1B4048], glow: Tint(110, 222, 228))
        case .emerald: StreakLook([0x0B1430, 0x14413F, 0x1F7F4E, 0x163F2A], glow: Tint(74, 224, 134))
        case .diamond: StreakLook([0x0A0F34, 0x17307C, 0x2867D2, 0x182F58], glow: Tint(84, 164, 255))
        case .legend: StreakLook([0x150A38, 0x4A1A7C, 0xA23394, 0x4B1F3C], glow: Tint(226, 96, 240))
        }
    }

    static func of(_ mine: MyStreak) -> StreakLook { mine.isLit ? .of(mine.rank) : .dusk }

    /// The sky's colours and how far down the screen each one sits, from the full page
    /// (0) to the list scrolled up under the small card (1).
    func stops(collapsed: Double = 0) -> [Gradient.Stop] {
        let page = Self.page
        let full: [(Tint, Double)] = [(sky[0], 0), (sky[1], 0.20), (sky[2], 0.42), (sky[3], 0.56), (page, 0.70)]
        let small: [(Tint, Double)] = [
            (sky[1].mixed(0.3, sky[0]), 0), (sky[2].mixed(0.45, sky[1]).mixed(0.25, page), 0.15),
            (sky[2].mixed(0.45, sky[1]).mixed(0.25, page).mixed(0.35, sky[3]), 0.205), (sky[3].mixed(0.15, page), 0.262), (page, 0.52),
        ]
        return zip(full, small).map { full, small in
            Gradient.Stop(color: full.0.mixed(collapsed, small.0).color,
                          location: full.1 + (small.1 - full.1) * collapsed)
        }
    }

    /// The colours of a sheet over the page.
    var sheet: LinearGradient {
        let top = sky[1].mixed(0.49, sky[0]).mixed(0.05, sky[2]).mixed(0.24, Self.page)
        return LinearGradient(stops: [
            .init(color: top.color, location: 0),
            .init(color: top.mixed(0.14, Self.page).color, location: 0.16),
            .init(color: top.mixed(0.60, Self.page).mixed(0.02, .white).color, location: 0.40),
            .init(color: sheetBottom, location: 0.80),
        ], startPoint: .top, endPoint: .bottom)
    }

    var sheetBottom: Color { Self.page.mixed(0.03, .white).color }

    /// Along the ring from its start to the light at its end.
    var ring: [Gradient.Stop] {
        let ends = isDusk ? 0.05 : 0.30
        return [.init(color: glow.mixed(ends, .white).color, location: 0),
                .init(color: glow.color, location: 0.45),
                .init(color: glow.mixed(ends * 1.3, .white).color, location: 1)]
    }

    /// The prayers of a day in the week row.
    var segment: Color { glow.mixed(glow.r > 0.75 && glow.b > 0.95 && glow.g > 0.8 ? 0.55 : 0, .white).color }
}

/// Colours that are the same for every rank.
enum StreakTone {
    static let text = Color.white
    static let subtle = Color.white.opacity(0.72)
    static let gold = LinearGradient(colors: [Color(hex: 0xFFCB72), Color(hex: 0xF2A02E)],
                                     startPoint: .top, endPoint: .bottom)
    static let onGold = Color(hex: 0x2A1606)
    static let goldText = Color(hex: 0xFFC34D)
    static let goldEdge = Color(hex: 0xD9A13C)
    static let good = Color(hex: 0x4ED08C)
    static let bar = Color(hex: 0x55D797)
    static let card = LinearGradient(colors: [.white.opacity(0.115), .white.opacity(0.07)],
                                     startPoint: .top, endPoint: .bottom)
    static let edge = Color.white.opacity(0.075)
    static let button = Color.white.opacity(0.14)
}
