//
//  StreakFlame.swift
//  salattracker
//
//  The big flame in the ring. It sways a little and a few sparks float up from it.
//  Like the living sky, these are plain Core Animation layers: the system moves them
//  at a low frame rate and the app does no work per frame. They stop whenever the page
//  isn't being looked at and never move with Reduce Motion on.
//

import SwiftUI
import UIKit

struct StreakFlame: UIViewRepresentable {
    let rank: StreakRank
    let isLit: Bool
    /// The picture's size; the light around it reaches further.
    let size: CGFloat
    /// False leaves everything in place, perfectly still (Reduce Motion).
    var moves = true
    /// False freezes it where it is, to pick up again later.
    var isRunning = true
    /// How much of its light and sparks are left (none in the small card).
    var air: CGFloat = 1

    func makeUIView(context: Context) -> StreakFlameView {
        let view = StreakFlameView()
        view.show(rank: rank, isLit: isLit, size: size, animated: false)
        view.moves = moves
        view.isRunning = isRunning
        view.air = air
        return view
    }

    func updateUIView(_ view: StreakFlameView, context: Context) {
        view.show(rank: rank, isLit: isLit, size: size, animated: context.transaction.animation != nil)
        view.moves = moves
        view.isRunning = isRunning
        view.air = air
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StreakFlameView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class StreakFlameView: UIView {
    private struct Look: Equatable {
        var rank: StreakRank
        var isLit: Bool
        var size: CGFloat
    }

    /// A spark, in shares of the flame's size: where it starts and ends beside the
    /// middle, how high, how large (in points) and how long it floats.
    private struct Spark {
        var from: CGFloat, to: CGFloat
        var start: CGFloat, end: CGFloat
        var width: CGFloat
        var isWhite: Bool
        var seconds: Double
        var delay: Double
    }

    private static let sparks: [Spark] = [
        Spark(from: 0.10, to: 0.16, start: 0.34, end: 0.02, width: 3.0, isWhite: true, seconds: 7.0, delay: 0.55),
        Spark(from: 0.20, to: 0.31, start: 0.46, end: 0.10, width: 2.4, isWhite: true, seconds: 8.5, delay: 0.30),
        Spark(from: -0.20, to: -0.30, start: 0.44, end: 0.10, width: 2.4, isWhite: false, seconds: 7.8, delay: 0.70),
        Spark(from: -0.24, to: -0.45, start: 0.62, end: 0.26, width: 2.8, isWhite: false, seconds: 9.0, delay: 0.50),
        Spark(from: 0.02, to: 0.09, start: 0.26, end: -0.04, width: 2.0, isWhite: true, seconds: 6.4, delay: 0.15),
        Spark(from: 0.26, to: 0.42, start: 0.60, end: 0.30, width: 2.0, isWhite: false, seconds: 8.2, delay: 0.85),
        Spark(from: -0.12, to: -0.19, start: 0.30, end: 0.03, width: 1.8, isWhite: true, seconds: 7.2, delay: 0.05),
    ]

    private static let frameRate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
    /// The flame stands on this point of its picture and sways about it.
    private static let foot = CGPoint(x: 0.5, y: 0.87)

    private let body = CALayer()
    private let smoke = CALayer()
    private let fire = CALayer()
    private let halo = CALayer()
    private let flame = CALayer()
    private let reveal = CAGradientLayer()
    private let sky = CALayer()
    private let sparkLayers = StreakFlameView.sparks.map { _ in CALayer() }
    private var look: Look?

    var moves = false { didSet { if moves != oldValue { updateAnimations() } } }
    var isRunning = true { didSet { if isRunning != oldValue { updateClock() } } }
    var air: CGFloat = 1 {
        didSet {
            guard air != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            halo.opacity = Float(air)
            sky.opacity = Float(air)
            CATransaction.commit()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.addSublayer(body)
        layer.addSublayer(sky)
        body.addSublayer(smoke)
        body.addSublayer(fire)
        fire.addSublayer(halo)
        fire.addSublayer(flame)
        for picture in [smoke, flame, halo] {
            picture.contentsGravity = .resizeAspect
            picture.minificationFilter = .trilinear
        }
        // The fire rises from the foot of the flame to its tip.
        reveal.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        reveal.startPoint = CGPoint(x: 0.5, y: 0)
        reveal.endPoint = CGPoint(x: 0.5, y: 1)
        for spark in sparkLayers {
            spark.opacity = 0
            sky.addSublayer(spark)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(rank: StreakRank, isLit: Bool, size: CGFloat, animated: Bool) {
        let new = Look(rank: rank, isLit: isLit, size: size)
        guard new != look else { return }
        let old = look
        look = new
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if old?.size != size { arrange(size) }
        if old?.rank != rank || old?.size != size {
            flame.contents = RankArt.flame(rank, size: size).cgImage
            halo.contents = RankArt.halo(rank, size: size).cgImage
            let glow = StreakLook.of(rank).glow
            for (layer, spark) in zip(sparkLayers, Self.sparks) {
                layer.backgroundColor = glow.mixed(spark.isWhite ? 0.75 : 0.15, .white).ui.cgColor
            }
        }
        if old?.size != size { smoke.contents = RankArt.smoke(size: size).cgImage }
        if old?.isLit != isLit { light(isLit, animated: animated && old != nil) }
        CATransaction.commit()
        updateAnimations()
    }

    private func arrange(_ size: CGFloat) {
        let box = CGRect(x: 0, y: 0, width: size, height: size)
        body.bounds = box
        body.anchorPoint = Self.foot
        body.position = CGPoint(x: size * Self.foot.x, y: size * Self.foot.y)
        let margin = size * RankArt.haloMargin
        for layer in [fire, flame, sky] { layer.frame = box }
        // Smoke is a little smaller than fire.
        smoke.frame = CGRect(x: size * 0.0425, y: size * 0.053, width: size * 0.915, height: size * 0.915)
        halo.frame = box.insetBy(dx: -margin, dy: -margin)
        for (layer, spark) in zip(sparkLayers, Self.sparks) {
            let width = spark.width * size / 166
            layer.bounds = CGRect(x: 0, y: 0, width: width, height: width)
            layer.cornerRadius = width / 2
            layer.position = Self.spot(of: spark, at: 0.62, size)
        }
    }

    // MARK: Lighting up

    private func light(_ isLit: Bool, animated: Bool) {
        smoke.opacity = isLit ? 0 : 1
        fire.opacity = isLit ? 1 : 0
        fire.mask = nil
        guard animated, let size = look?.size else { return }
        guard isLit, moves else {
            fade(smoke, isLit ? [1, 0] : [0, 1], 0.6)
            fade(fire, isLit ? [0, 1] : [1, 0], 0.6)
            return
        }
        let margin = size * RankArt.haloMargin
        reveal.frame = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: -margin, dy: -margin)
        reveal.locations = [-0.5, 0]
        fire.mask = reveal
        let rise = CABasicAnimation(keyPath: "locations")
        rise.fromValue = [0.86, 1.10]
        rise.toValue = [-0.5, 0]
        rise.duration = 1.5
        rise.timingFunction = CAMediaTimingFunction(controlPoints: 0.35, 0, 0.25, 1)
        // Without the mask again once it has done its work.
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.look?.isLit == true else { return }
            self.fire.mask = nil
        }
        reveal.add(rise, forKey: "rise")
        fade(fire, [0, 1], 0.5)
        fade(smoke, [1, 1, 0], 1.7)
    }

    private func fade(_ layer: CALayer, _ values: [Float], _ seconds: Double) {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = values
        fade.duration = seconds
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "fade")
    }

    // MARK: Moving

    private static func spot(of spark: Spark, at time: CGFloat, _ size: CGFloat) -> CGPoint {
        // Out to the side at first, then mostly up.
        let aside = spark.from + (spark.to - spark.from) * (1 - (1 - time) * (1 - time))
        let height = spark.start + (spark.end - spark.start) * time
        return CGPoint(x: size * (0.5 + aside), y: size * height)
    }

    private func updateAnimations() {
        guard let look else { return }
        body.removeAnimation(forKey: "sway")
        body.removeAnimation(forKey: "stretch")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, spark) in zip(sparkLayers, Self.sparks) {
            layer.removeAnimation(forKey: "float")
            // Without motion, the sparks simply hang where they would be.
            layer.opacity = look.isLit && !moves ? (spark.isWhite ? 0.8 : 0.7) : 0
        }
        CATransaction.commit()
        guard moves else { return }
        // Smoke hangs nearly still; fire sways.
        sway("transform.rotation.z", by: look.isLit ? 0.020 : 0.007, seconds: 2.7, key: "sway")
        sway("transform.scale.y", by: look.isLit ? 0.013 : 0.004, seconds: 1.9, key: "stretch")
        guard look.isLit else { return }
        for (layer, spark) in zip(sparkLayers, Self.sparks) { float(layer, spark, look.size) }
    }

    private func sway(_ path: String, by amount: Double, seconds: Double, key: String) {
        let sway = CABasicAnimation(keyPath: path)
        sway.isAdditive = true
        sway.fromValue = -amount
        sway.toValue = amount
        sway.autoreverses = true
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        start(sway, on: body, seconds: seconds, delay: 0.5, key: key)
    }

    private func float(_ layer: CALayer, _ spark: Spark, _ size: CGFloat) {
        let path = CAKeyframeAnimation(keyPath: "position")
        path.values = stride(from: 0, through: 1, by: 0.125).map {
            NSValue(cgPoint: Self.spot(of: spark, at: $0, size))
        }
        path.calculationMode = .cubic
        let glow = CAKeyframeAnimation(keyPath: "opacity")
        glow.values = [0, 0, 0.95, 0.75, 0]
        glow.keyTimes = [0, 0.18, 0.42, 0.72, 1]
        let group = CAAnimationGroup()
        group.animations = [path, glow]
        start(group, on: layer, seconds: spark.seconds, delay: spark.delay, key: "float")
    }

    private func start(_ animation: CAAnimation, on layer: CALayer, seconds: Double, delay: Double, key: String) {
        animation.duration = seconds
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = Self.frameRate
        // Kept when the app goes to the background, so it can carry on after.
        animation.isRemovedOnCompletion = false
        animation.timeOffset = seconds * delay
        layer.add(animation, forKey: key)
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
