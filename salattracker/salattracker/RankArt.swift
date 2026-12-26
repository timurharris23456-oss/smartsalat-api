//
//  RankArt.swift
//  salattracker
//
//  The flame and badge pictures at the sizes the app needs. The widgets have small ones
//  of their own.
//

import CoreImage
import SwiftUI
import UIKit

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
