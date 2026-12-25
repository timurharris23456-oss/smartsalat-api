//
//  StreakLook.swift
//  salattracker
//
//  The colours of each rank, the dusk while nothing is prayed yet today, and the
//  flame and badge pictures at the sizes the page needs.
//

import CoreImage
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

// MARK: - Pictures

/// The flame and badge pictures, made small once. Drawn straight from the big ones
/// they would look jagged, and a long list would be slow.
enum RankArt {
    private static var ready: [String: UIImage] = [:]

    static func flame(_ rank: StreakRank, size: CGFloat) -> UIImage { picture(rank.flame, size: size) }

    static func badge(_ rank: StreakRank, size: CGFloat) -> UIImage? {
        rank.badge.map { picture($0, size: size) }
    }

    /// The flame that has gone out: dark smoke, the same for every rank, and nothing
    /// like Silver's white one.
    static func smoke(size: CGFloat) -> UIImage {
        remember("smoke \(Int(size.rounded(.up)))") { shrink(smoke, to: size) }
    }

    private static func picture(_ name: String, size: CGFloat) -> UIImage {
        remember("\(name) \(Int(size.rounded(.up)))") { UIImage(named: name).map { shrink($0, to: size) } }
    }

    private static func remember(_ key: String, _ make: () -> UIImage?) -> UIImage {
        if let image = ready[key] { return image }
        let image = make() ?? UIImage()
        ready[key] = image
        return image
    }

    private static func shrink(_ image: UIImage, to size: CGFloat) -> UIImage {
        let side = size.rounded(.up)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(3, max(2, UITraitCollection.current.displayScale))
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            context.cgContext.interpolationQuality = .high
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    /// The flame picture without its colour and most of its light.
    private static let smoke: UIImage = {
        guard let flame = UIImage(named: StreakRank.gold.flame), let input = CIImage(image: flame),
              let filter = CIFilter(name: "CIColorMatrix") else { return UIImage() }
        func light(_ share: CGFloat) -> CIVector { CIVector(x: 0.30 * share, y: 0.59 * share, z: 0.11 * share, w: 0) }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(light(0.44), forKey: "inputRVector")
        filter.setValue(light(0.45), forKey: "inputGVector")
        filter.setValue(light(0.49), forKey: "inputBVector")
        filter.setValue(CIVector(x: -0.075, y: -0.091, z: -0.150, w: 0), forKey: "inputBiasVector")
        // In the picture's own colours, so the numbers mean what they look like.
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        guard let output = filter.outputImage,
              let image = context.createCGImage(output, from: input.extent, format: .RGBA8,
                                                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return UIImage() }
        return UIImage(cgImage: image)
    }()

    /// The light around a lit flame: its own shape, blurred. `size` is the flame's; the
    /// picture is larger by `haloMargin` on every side.
    static func halo(_ rank: StreakRank, size: CGFloat) -> UIImage {
        remember("halo \(rank.rawValue) \(Int(size.rounded(.up)))") {
            guard let flame = UIImage(named: rank.flame) else { return nil }
            let glow = StreakLook.of(rank).glow.ui
            let margin = size * haloMargin
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            let side = size + 2 * margin
            return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
                // Only the shadow lands on the picture; the flame itself is drawn beside it.
                let away = side * 2
                for (blur, alpha) in [(0.21, 0.55), (0.09, 0.60), (0.03, 0.55)] {
                    context.cgContext.setShadow(offset: CGSize(width: away, height: 0), blur: size * blur,
                                                color: glow.withAlphaComponent(alpha).cgColor)
                    flame.draw(in: CGRect(x: margin - away, y: margin, width: size, height: size))
                }
            }
        }
    }

    static let haloMargin: CGFloat = 0.32
}

/// A flame or badge in a line of text or a row.
struct RankPicture: View {
    let image: UIImage
    let size: CGFloat
    /// Makes a dark picture stand out from a dark row.
    private var lift = 0.0

    init(flame rank: StreakRank, size: CGFloat) {
        image = RankArt.flame(rank, size: size)
        self.size = size
    }

    init?(badge rank: StreakRank, size: CGFloat) {
        guard let image = RankArt.badge(rank, size: size) else { return nil }
        self.image = image
        self.size = size
    }

    init(smoke size: CGFloat, lift: Double = 0) {
        image = RankArt.smoke(size: size)
        self.size = size
        self.lift = lift
    }

    var body: some View {
        let picture = Image(uiImage: image).resizable().frame(width: size, height: size).accessibilityHidden(true)
        if lift > 0 { picture.brightness(lift) } else { picture }
    }
}
