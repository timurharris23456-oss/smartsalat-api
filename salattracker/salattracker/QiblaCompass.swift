//
//  QiblaCompass.swift
//  salattracker
//
//  Follows the phone's compass for the Qibla page: `CompassSensor` is the phone's
//  side of it, `QiblaCompass` smooths what it says, frame by frame, and gives the
//  ticks and the heartbeat. Everything rests as soon as it is stopped.
//

import CoreLocation
import Observation
import QuartzCore
import UIKit

struct CompassReading: Equatable {
    /// Degrees from true north, or nil while only magnetic north is known.
    let heading: Double?
    /// How far off it may be, in degrees; below 0 it can't be trusted.
    let accuracy: Double
}

/// Where headings come from: the phone, or a preview or test standing in for it.
@MainActor
protocol HeadingSource: AnyObject {
    var isAvailable: Bool { get }
    var onReading: ((CompassReading) -> Void)? { get set }
    func start()
    func stop()
}

/// The phone's compass.
@MainActor
final class CompassSensor: NSObject, HeadingSource {
    var onReading: ((CompassReading) -> Void)?
    var isAvailable: Bool { CLLocationManager.headingAvailable() }

    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.headingFilter = 0.5
        // iOS only works out true north for a manager that also follows the location.
        // Roughly is enough for that, and hardly uses any power.
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = 5000
        return manager
    }()
    private var isRunning = false

    func start() {
        guard isAvailable, !isRunning else { return }
        isRunning = true
        matchOrientation()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        manager.stopUpdatingHeading()
        manager.stopUpdatingLocation()
    }

    /// "Ahead" is the top of the page, also when it is shown sideways.
    private func matchOrientation() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let orientation: CLDeviceOrientation = switch scene?.interfaceOrientation {
        case .landscapeLeft: .landscapeRight    // the two count from opposite sides
        case .landscapeRight: .landscapeLeft
        case .portraitUpsideDown: .portraitUpsideDown
        default: .portrait
        }
        if manager.headingOrientation != orientation { manager.headingOrientation = orientation }
    }
}

extension CompassSensor: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let reading = CompassReading(
            heading: newHeading.trueHeading >= 0 && newHeading.headingAccuracy >= 0 ? newHeading.trueHeading : nil,
            accuracy: newHeading.headingAccuracy)
        Task { @MainActor in
            guard self.isRunning else { return }
            self.matchOrientation()
            self.onReading?(reading)
        }
    }

    // Only here so that iOS keeps true north up to date; LocationManager is the one
    // that says where the app is.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// The light ticks and the heartbeat.
@MainActor
protocol QiblaFeeling: AnyObject {
    func prepare()
    func tick(nearness: Double)
    func arrive()
    func rest()
}

@MainActor
final class QiblaHaptics: QiblaFeeling {
    private let ticker = UIImpactFeedbackGenerator(style: .light)

    func prepare() {
        ticker.prepare()
        Heartbeat.shared.prepare()
    }

    func tick(nearness: Double) {
        // Coming close: awake already, unless another page has put it to rest since.
        if nearness > 0.7 { Heartbeat.shared.prepare() }
        ticker.impactOccurred(intensity: 0.45 + 0.35 * nearness)
        ticker.prepare()
    }

    func arrive() { Heartbeat.shared.beat(at: Date()) }
    func rest() { Heartbeat.shared.rest() }
}

/// What the page shows of the compass. `left` and `facing` change with every frame
/// while turning; the rest only when there is something new to say.
@MainActor
@Observable
final class QiblaCompass {
    enum State: Equatable {
        case waiting
        case working
        /// Nothing is coming from the compass, or there is none.
        case silent
        /// It works, but iOS can't tell where true north is.
        case noTrueNorth
    }

    /// The degrees left to turn, as drawn: to the right, or to the left below 0.
    private(set) var left = 0.0
    /// From 0 to 1 as the page turns golden on facing the Qibla, and back.
    private(set) var facing = 0.0
    private(set) var cue: QiblaGuide.Cue?
    private(set) var quality: CompassQuality?
    private(set) var state = State.waiting

    var hasSensor: Bool { source.isAvailable }

    /// Where the Qibla is, in degrees from true north.
    @ObservationIgnored var direction = 0.0 { didSet { if direction != oldValue { wake() } } }

    @ObservationIgnored private let source: HeadingSource
    @ObservationIgnored private let feeling: QiblaFeeling
    @ObservationIgnored private var smoother = HeadingSmoother()
    @ObservationIgnored private var guide = QiblaGuide()
    @ObservationIgnored private var blend = 0.0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastFrame: CFTimeInterval?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var knowsOnlyMagneticNorth = false

    static let blendTime = 0.7
    static let patience = Duration.seconds(4)

    init(source: HeadingSource, feeling: QiblaFeeling) {
        self.source = source
        self.feeling = feeling
    }

    func start() {
        guard link == nil else { return }
        guard source.isAvailable else {
            state = .silent
            return
        }
        // Coming back is a new start: the page begins with whatever way the phone
        // points now, and facing the Qibla is felt again.
        smoother = HeadingSmoother()
        guide = QiblaGuide()
        knowsOnlyMagneticNorth = false
        if state != .working { state = .waiting }
        feeling.prepare()
        source.onReading = { [weak self] in self?.take($0) }
        source.start()
        let link = CADisplayLink(target: FrameTarget { [weak self] in self?.frame(at: $0) },
                                 selector: #selector(FrameTarget.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
        deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled, let self, !self.smoother.hasValue else { return }
            self.state = self.knowsOnlyMagneticNorth ? .noTrueNorth : .silent
        }
    }

    func stop() {
        deadline?.cancel()
        deadline = nil
        guard let link else { return }
        link.invalidate()
        self.link = nil
        lastFrame = nil
        source.stop()
        source.onReading = nil
        feeling.rest()
    }

    func restart() {
        stop()
        start()
    }

    func take(_ reading: CompassReading) {
        let quality = CompassQuality(accuracy: reading.accuracy)
        if quality != self.quality { self.quality = quality }
        guard let heading = reading.heading else {
            if reading.accuracy >= 0 { knowsOnlyMagneticNorth = true }
            return
        }
        let isFirst = !smoother.hasValue
        smoother.aim(at: heading)
        if isFirst { advance(0, at: CACurrentMediaTime()) }   // no frame turned the old way
        if state != .working { state = .working }
        wake()
    }

    private func wake() {
        guard let link, smoother.hasValue, link.isPaused else { return }
        lastFrame = nil
        link.isPaused = false
    }

    private func frame(at time: CFTimeInterval) {
        // After a rest, or a slow frame, go on from here instead of jumping ahead.
        let seconds = min(0.05, lastFrame.map { time - $0 } ?? 1.0 / 60)
        lastFrame = time
        advance(seconds, at: time)
        // Nothing moves any more: no reason to draw another frame.
        if smoother.isSettled, blend == (guide.cue?.stage == .facing ? 1 : 0) { link?.isPaused = true }
    }

    /// One step in time. The display link calls it; so do the tests.
    func advance(_ seconds: Double, at time: Double) {
        smoother.step(seconds)
        let rest = Turn.shortest(from: smoother.value, to: direction)
        let feel = guide.update(left: rest, at: time)
        let isFacing = guide.cue?.stage == .facing
        blend = min(1, max(0, blend + (isFacing ? seconds : -seconds) / Self.blendTime))
        let eased = blend * blend * (3 - 2 * blend)
        if facing != eased { facing = eased }
        // Facing it, the globe settles exactly on the Qibla, so the two lines really
        // become one instead of trembling next to each other.
        left = rest * (1 - eased)
        if cue != guide.cue { cue = guide.cue }

        switch feel {
        case .tick(let nearness): feeling.tick(nearness: nearness)
        case .arrival: feeling.arrive()
        case nil: break
        }
    }
}

/// A display link holds on to its target; this keeps the compass itself free.
@MainActor
private final class FrameTarget: NSObject {
    private let onFrame: (CFTimeInterval) -> Void
    init(_ onFrame: @escaping (CFTimeInterval) -> Void) { self.onFrame = onFrame }
    @objc func tick(_ link: CADisplayLink) { onFrame(link.targetTimestamp) }
}
