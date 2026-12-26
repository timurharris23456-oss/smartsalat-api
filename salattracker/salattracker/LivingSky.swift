//
//  LivingSky.swift
//  salattracker
//
//  The parts of the sky that move on their own: clouds that drift a few points
//  a minute and a handful of stars that twinkle. They are plain Core Animation
//  layers (small pre-drawn images), so the system moves them at a low frame rate
//  and the app itself does no work per frame. They freeze whenever the tracker
//  isn't being looked at, and never move with Reduce Motion or Low Power Mode on.
//

import SwiftUI
import UIKit

/// What drifts or twinkles in a sky. Positions and sizes are fractions of the sky.
struct LivingSkyScene: Hashable {
    struct Cloud: Hashable {
        var tint: UInt
        var opacity: CGFloat
        var center: CGPoint
        var size: CGSize
        /// How far it wanders to each side, in points, and how long one way takes.
        var drift: CGFloat
        var period: Double
    }

    struct Star: Hashable {
        var center: CGPoint
        /// Width of the four-pointed sparkle, in points.
        var size: CGFloat
        var opacity: CGFloat
        var period: Double
    }

    var clouds: [Cloud] = []
    var stars: [Star] = []

    /// The dawn behind the login screens: a rose cloud on the horizon and three
    /// stars at the edges, clear of the logo and the titles.
    static let login = LivingSkyScene(
        clouds: [
            Cloud(tint: 0xC9708E, opacity: 0.34, center: CGPoint(x: 0.86, y: 0.622),
                  size: CGSize(width: 0.95, height: 0.075), drift: 12, period: 58),
            Cloud(tint: 0xB8625E, opacity: 0.26, center: CGPoint(x: 0.16, y: 0.685),
                  size: CGSize(width: 0.90, height: 0.060), drift: 9, period: 47),
        ],
        stars: [
            Star(center: CGPoint(x: 0.93, y: 0.145), size: 8, opacity: 0.75, period: 7.5),
            Star(center: CGPoint(x: 0.30, y: 0.132), size: 6, opacity: 0.60, period: 6.0),
            Star(center: CGPoint(x: 0.75, y: 0.128), size: 7, opacity: 0.55, period: 9.0),
        ])

    static let loginClouds = LivingSkyScene(clouds: login.clouds)

    /// The moving pieces of each sky, or nil when nothing moves in it. Clouds sit
    /// beside the Arabic name and stars in open sky, never behind text. They also
    /// stay clear of the glass pills: glass redraws its blur whenever something
    /// moves behind it.
    static func of(_ phase: SkyPhase) -> LivingSkyScene? {
        switch phase {
        case .fajr:
            LivingSkyScene(stars: [
                Star(center: CGPoint(x: 0.09, y: 0.36), size: 7, opacity: 0.55, period: 6.5),
                Star(center: CGPoint(x: 0.90, y: 0.30), size: 8, opacity: 0.60, period: 8.0),
            ])
        case .dhuhr:
            LivingSkyScene(clouds: [
                Cloud(tint: 0xFFFFFF, opacity: 0.80, center: CGPoint(x: 0.12, y: 0.545),
                      size: CGSize(width: 0.50, height: 0.125), drift: 9, period: 46),
                Cloud(tint: 0xFFFFFF, opacity: 0.56, center: CGPoint(x: 0.91, y: 0.555),
                      size: CGSize(width: 0.40, height: 0.10), drift: 12, period: 58),
            ])
        case .asr:
            LivingSkyScene(clouds: [
                Cloud(tint: 0xFBE6C4, opacity: 0.50, center: CGPoint(x: 0.12, y: 0.545),
                      size: CGSize(width: 0.50, height: 0.12), drift: 10, period: 52),
            ])
        case .maghrib:
            LivingSkyScene(clouds: [
                Cloud(tint: 0xF2B489, opacity: 0.74, center: CGPoint(x: 0.12, y: 0.545),
                      size: CGSize(width: 0.52, height: 0.115), drift: 9, period: 50),
                Cloud(tint: 0xE39A92, opacity: 0.66, center: CGPoint(x: 0.90, y: 0.53),
                      size: CGSize(width: 0.46, height: 0.095), drift: 12, period: 62),
            ])
        case .isha, .allDone:
            LivingSkyScene(stars: [
                Star(center: CGPoint(x: 0.08, y: 0.42), size: 9, opacity: 0.95, period: 7.0),
                Star(center: CGPoint(x: 0.27, y: 0.60), size: 7, opacity: 0.80, period: 5.5),
                Star(center: CGPoint(x: 0.93, y: 0.55), size: 8, opacity: 0.90, period: 8.5),
                Star(center: CGPoint(x: 0.72, y: 0.61), size: 6, opacity: 0.70, period: 6.2),
                Star(center: CGPoint(x: 0.15, y: 0.235), size: 6, opacity: 0.70, period: 9.0),
            ])
        }
    }
}

struct LivingSkyView: UIViewRepresentable {
    let scene: LivingSkyScene
    /// False leaves everything in place, perfectly still (Reduce Motion).
    var moves: Bool = true
    /// False freezes the motion where it is, to pick up again later.
    var isRunning: Bool = true

    func makeUIView(context: Context) -> LivingSkyUIView {
        LivingSkyUIView(scene: scene, moves: moves, isRunning: isRunning)
    }

    func updateUIView(_ view: LivingSkyUIView, context: Context) {
        view.moves = moves
        view.isRunning = isRunning
    }
}

final class LivingSkyUIView: UIView {
    private let scene: LivingSkyScene
    private(set) var cloudLayers: [CALayer] = []
    private(set) var starLayers: [CALayer] = []

    var moves: Bool { didSet { if moves != oldValue { updateAnimations() } } }
    var isRunning: Bool { didSet { if isRunning != oldValue { updateClock() } } }

    /// The clouds cover about a pixel a second, so the lowest rate a screen offers
    /// looks the same as a high one and costs a fraction of the power.
    private static let frameRate = CAFrameRateRange(minimum: 8, maximum: 10, preferred: 8)

    init(scene: LivingSkyScene, moves: Bool, isRunning: Bool) {
        self.scene = scene
        self.moves = moves
        self.isRunning = isRunning
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        cloudLayers = scene.clouds.map { cloud in
            piece(SkyArt.cloud(tint: cloud.tint), opacity: cloud.opacity)
        }
        starLayers = scene.stars.map { star in
            piece(SkyArt.sparkle, opacity: star.opacity)
        }
        updateAnimations()
        updateClock()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func piece(_ image: CGImage?, opacity: CGFloat) -> CALayer {
        let piece = CALayer()
        piece.contents = image
        piece.opacity = Float(opacity)
        // No surprise fades or slides when the layout changes.
        piece.actions = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
        layer.addSublayer(piece)
        return piece
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        for (piece, cloud) in zip(cloudLayers, scene.clouds) {
            piece.bounds.size = CGSize(width: size.width * cloud.size.width,
                                       height: size.height * cloud.size.height)
            piece.position = CGPoint(x: size.width * cloud.center.x, y: size.height * cloud.center.y)
        }
        for (piece, star) in zip(starLayers, scene.stars) {
            piece.bounds.size = CGSize(width: star.size, height: star.size)
            piece.position = CGPoint(x: size.width * star.center.x, y: size.height * star.center.y)
        }
    }

    private func updateAnimations() {
        (cloudLayers + starLayers).forEach { $0.removeAllAnimations() }
        guard moves else { return }
        for (piece, cloud) in zip(cloudLayers, scene.clouds) {
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.isAdditive = true
            drift.fromValue = -cloud.drift
            drift.toValue = cloud.drift
            start(drift, on: piece, period: cloud.period)
        }
        for (piece, star) in zip(starLayers, scene.stars) {
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = star.opacity
            twinkle.toValue = star.opacity * 0.3
            start(twinkle, on: piece, period: star.period / 2)
        }
    }

    private func start(_ animation: CABasicAnimation, on piece: CALayer, period: Double) {
        animation.duration = period
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.preferredFrameRateRange = Self.frameRate
        // Kept when the app goes to the background, so it can carry on after.
        animation.isRemovedOnCompletion = false
        // Tied to the clock, so a sky that is shown again carries on from where
        // it would be instead of starting over.
        animation.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: period * 2)
        piece.add(animation, forKey: "living")
    }

    /// Stop or restart this view's own time (the standard layer pause).
    private func updateClock() {
        if isRunning {
            guard layer.speed == 0 else { return }
            let pausedAt = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        } else if layer.speed != 0 {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        }
    }
}

/// Small images for the moving pieces, drawn once. They're soft shapes, so a low
/// resolution is plenty and nothing needs a live blur.
enum SkyArt {
    private static var clouds: [UInt: CGImage] = [:]

    /// A long, flat cloud: overlapping soft ovals with a flatter underside.
    static func cloud(tint: UInt) -> CGImage? {
        if let ready = clouds[tint] { return ready }
        let puffs: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, a: CGFloat)] = [
            (0.50, 0.60, 1.00, 0.52, 0.55), (0.36, 0.52, 0.56, 0.62, 0.50),
            (0.60, 0.46, 0.46, 0.58, 0.44), (0.74, 0.60, 0.42, 0.44, 0.38),
            (0.22, 0.62, 0.40, 0.38, 0.34),
        ]
        let size = CGSize(width: 400, height: 120)
        let image = draw(size) { context in
            for puff in puffs {
                glow(in: context, color: Color(hex: tint),
                     center: CGPoint(x: puff.x * size.width, y: puff.y * size.height),
                     radius: CGSize(width: puff.w * size.width / 2, height: puff.h * size.height / 2),
                     alpha: puff.a)
            }
        }
        clouds[tint] = image
        return image
    }

    /// A four-pointed sparkle with a soft core.
    static let sparkle: CGImage? = {
        let side: CGFloat = 48
        let mid = CGPoint(x: side / 2, y: side / 2)
        return draw(CGSize(width: side, height: side)) { context in
            glow(in: context, color: .white, center: mid,
                 radius: CGSize(width: side / 2, height: side * 0.05), alpha: 0.95)
            glow(in: context, color: .white, center: mid,
                 radius: CGSize(width: side * 0.05, height: side / 2), alpha: 0.95)
            glow(in: context, color: .white, center: mid,
                 radius: CGSize(width: side * 0.17, height: side * 0.17), alpha: 1)
        }
    }()

    private static func draw(_ size: CGSize, _ drawing: @escaping (CGContext) -> Void) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { drawing($0.cgContext) }.cgImage
    }

    /// An oval that fades smoothly to nothing at its edge.
    private static func glow(in context: CGContext, color: Color, center: CGPoint,
                             radius: CGSize, alpha: CGFloat) {
        let base = UIColor(color)
        let colors = [1, 0.62, 0.2, 0].map { base.withAlphaComponent(alpha * $0).cgColor }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors as CFArray,
                                        locations: [0, 0.4, 0.75, 1]) else { return }
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: 1, y: radius.height / radius.width)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: radius.width, options: [])
        context.restoreGState()
    }
}
