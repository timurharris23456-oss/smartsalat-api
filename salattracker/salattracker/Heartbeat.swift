//
//  Heartbeat.swift
//  salattracker
//
//  The strong BA-BUM felt when the streak's spark lands (with Reduce Motion, when
//  the number rolls). `HeartbeatPattern` holds all its numbers, `Heartbeat` keeps
//  the engine ready, waits for the moment and falls back if the engine can't be
//  used, and `TapticEngine` is the phone's side of it. All on a queue of its own, so
//  it can't hold up a frame, and a slow frame can't hold it up either.
//

import AVFAudio
import CoreHaptics
import UIKit

/// Every number of the heartbeat. Times are in seconds, the rest goes from 0 to 1.
nonisolated enum HeartbeatPattern {
    static let beats = [
        Beat(start: 0,                                      // on the landing
             hit: Feel(intensity: 1.0, sharpness: 0.6),
             buzz: Feel(intensity: 1.0, sharpness: 0.4), buzzLength: 0.12),
        Beat(start: 0.22,
             hit: Feel(intensity: 1.0, sharpness: 0.5),
             buzz: Feel(intensity: 0.9, sharpness: 0.3), buzzLength: 0.14),
    ]
    /// Without Core Haptics, each beat is one heavy impact of this intensity.
    static let impactIntensity = 1.0

    struct Feel: Equatable {
        let intensity: Float
        let sharpness: Float
    }

    /// A hit, and a buzz under it that makes it feel heavy.
    struct Beat: Equatable {
        let start: TimeInterval
        let hit: Feel
        let buzz: Feel
        let buzzLength: TimeInterval
    }

    static var events: [CHHapticEvent] {
        beats.flatMap { beat in
            [CHHapticEvent(eventType: .hapticTransient, parameters: parameters(beat.hit),
                           relativeTime: beat.start),
             // Full strength from end to end and then nothing, so the beats stay apart.
             CHHapticEvent(eventType: .hapticContinuous,
                           parameters: parameters(beat.buzz) + [
                               CHHapticEventParameter(parameterID: .sustained, value: 1),
                               CHHapticEventParameter(parameterID: .attackTime, value: 0),
                               CHHapticEventParameter(parameterID: .releaseTime, value: 0),
                           ],
                           relativeTime: beat.start, duration: beat.buzzLength)]
        }
    }

    private static func parameters(_ feel: Feel) -> [CHHapticEventParameter] {
        [CHHapticEventParameter(parameterID: .hapticIntensity, value: feel.intensity),
         CHHapticEventParameter(parameterID: .hapticSharpness, value: feel.sharpness)]
    }
}

/// What the heartbeat is played on. The tests listen in with one of their own.
nonisolated protocol HeartbeatOutput: AnyObject {
    /// Called when iOS has stopped the engine.
    var onStop: (@Sendable () -> Void)? { get set }
    /// Starts the engine with the heartbeat loaded.
    func start() throws
    /// Plays the heartbeat now.
    func beat() throws
    func stop()
    /// Two heavy impacts, for when the engine can't be used.
    func knock()
}

/// Plays the heartbeat. Its state is only touched on `queue`.
nonisolated final class Heartbeat: @unchecked Sendable {
    static let shared = Heartbeat(output: TapticEngine())

    private let output: HeartbeatOutput
    private let queue: DispatchQueue
    private var isRunning = false
    /// Goes off when the spark lands.
    private var waiting: DispatchSourceTimer?

    init(output: HeartbeatOutput,
         queue: DispatchQueue = DispatchQueue(label: "Heartbeat", qos: .userInteractive)) {
        self.output = output
        self.queue = queue
        // A call, leaving the app: it is started again the next time it is needed.
        output.onStop = { [weak self] in
            queue.async { self?.isRunning = false }
        }
    }

    /// Gets the engine running ahead of time, or running again if iOS stopped it.
    func prepare() {
        queue.async { [self] in _ = start() }
    }

    /// Beats at `moment`, unless it is called off before then. Never two at once.
    func beat(at moment: Date) {
        queue.async { [self] in
            stopWaiting()
            // If iOS has stopped it, there is still time before the landing.
            _ = start()
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(deadline: .now() + max(0, moment.timeIntervalSinceNow),
                           leeway: .nanoseconds(0))
            timer.setEventHandler { [self] in
                stopWaiting()
                beat()
            }
            waiting = timer
            timer.resume()
        }
    }

    /// The spark won't land after all.
    func callOff() {
        queue.async { [self] in stopWaiting() }
    }

    /// Not needed for now: a running engine uses power.
    func rest() {
        queue.async { [self] in
            stopWaiting()
            guard isRunning else { return }
            isRunning = false
            output.stop()
        }
    }

    private func beat() {
        if start(), (try? output.beat()) != nil { return }
        // iOS may have stopped it without saying so yet: once more, from the start.
        isRunning = false
        if start(), (try? output.beat()) != nil { return }
        isRunning = false
        output.knock()
    }

    private func stopWaiting() {
        waiting?.cancel()
        waiting = nil
    }

    private func start() -> Bool {
        if !isRunning { isRunning = (try? output.start()) != nil }
        return isRunning
    }
}

/// The phone's own haptics. Used from the heartbeat's queue only.
private nonisolated final class TapticEngine: HeartbeatOutput, @unchecked Sendable {
    var onStop: (@Sendable () -> Void)?

    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    func start() throws {
        do {
            let engine = try self.engine ?? makeEngine()
            self.engine = engine
            try engine.start()
            // A new one each time: after a reset the old one no longer works.
            player = try engine.makePlayer(with: CHHapticPattern(events: HeartbeatPattern.events,
                                                                 parameters: []))
        } catch {
            discard()
            throw error
        }
    }

    private func makeEngine() throws -> CHHapticEngine {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            throw CHHapticError(.notSupported)
        }
        // Ambient, as for the whoosh, so that starting it never pauses what the user
        // is listening to.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.ambient)
        let engine = try CHHapticEngine(audioSession: session)
        engine.playsHapticsOnly = true
        engine.stoppedHandler = { [weak self] _ in self?.onStop?() }
        engine.resetHandler = { [weak self] in self?.onStop?() }
        return engine
    }

    func beat() throws {
        guard let player else { throw CHHapticError(.engineNotRunning) }
        do {
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            discard()
            throw error
        }
    }

    func stop() {
        engine?.stop()
    }

    func knock() {
        Task { @MainActor in
            let impact = UIImpactFeedbackGenerator(style: .heavy)
            let landing = ContinuousClock.now
            for beat in HeartbeatPattern.beats {
                try? await Task.sleep(until: landing + .seconds(beat.start), tolerance: .zero)
                impact.impactOccurred(intensity: HeartbeatPattern.impactIntensity)
            }
        }
    }

    /// Something is wrong with it: begin with a new one next time.
    private func discard() {
        engine = nil
        player = nil
    }
}
