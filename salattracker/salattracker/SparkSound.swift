//
//  SparkSound.swift
//  salattracker
//
//  The whoosh that flies with the streak's spark. It starts as the spark lifts off,
//  and its thud, 0.62 s in, falls on the landing. `SparkSound` decides whether it
//  plays; `Speaker` is the phone's side of it. Everything happens on a queue of its
//  own, so neither loading nor starting it can hold up a frame, and whatever goes
//  wrong here only means silence. In the app only: the widget has no part in it.
//

import AVFoundation
import CallKit

/// The "Sound effects" switch in Settings. On until it is turned off.
nonisolated enum SoundEffects {
    static let key = "soundEffects"
    static let isOnByDefault = true

    static func isOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? isOnByDefault
    }
}

/// What the sound is played on. The tests listen in with one of their own.
nonisolated protocol SparkSoundOutput: AnyObject {
    /// Gets the sound ready to start without delay.
    func load() throws
    /// Whether the phone is in a call, or ringing.
    var isOnCall: Bool { get }
    /// Starts the sound so that its beginning is heard at `liftOff`, and says
    /// whether that worked.
    func start(at liftOff: Date) -> Bool
    func fade(over seconds: TimeInterval)
    /// Silent at once, and back to the beginning.
    func stop()
}

/// Plays the sound for one flight at a time. Its state is only touched on `queue`.
nonisolated final class SparkSound: @unchecked Sendable {
    static let shared = SparkSound(output: Speaker())

    /// How quickly it goes quiet when a flight is cut short.
    static let fadeOut: TimeInterval = 0.12

    private let output: SparkSoundOutput
    private let isOn: @Sendable () -> Bool
    private let queue: DispatchQueue

    private enum State { case silent, playing, fading }

    private var isLoaded = false
    private var state = State.silent
    /// Counts the flights, so the end of an old fade can't silence a new one.
    private var flights = 0

    init(output: SparkSoundOutput,
         isOn: @escaping @Sendable () -> Bool = { SoundEffects.isOn() },
         queue: DispatchQueue = DispatchQueue(label: "SparkSound", qos: .userInitiated)) {
        self.output = output
        self.isOn = isOn
        self.queue = queue
    }

    /// Loads the sound ahead of the day's first prayer.
    func prepare() {
        queue.async { [self] in
            if isOn() { _ = load() }
        }
    }

    /// A spark is about to lift off.
    func play(at liftOff: Date) {
        queue.async { [self] in
            flights += 1
            // Never two at once.
            if state != .silent { silence() }
            guard isOn(), !output.isOnCall, load() else { return }
            if output.start(at: liftOff) {
                state = .playing
            } else {
                // Something is wrong with it: load it afresh next time.
                isLoaded = false
            }
        }
    }

    /// The flight is over, or was cut short.
    func end() {
        queue.async { [self] in
            guard state == .playing else { return }
            state = .fading
            output.fade(over: Self.fadeOut)
            queue.asyncAfter(deadline: .now() + Self.fadeOut) { [self, flight = flights] in
                if flight == flights { silence() }
            }
        }
    }

    private func silence() {
        output.stop()
        state = .silent
    }

    private func load() -> Bool {
        if !isLoaded { isLoaded = (try? output.load()) != nil }
        return isLoaded
    }
}

/// The phone's speaker, or whatever is plugged in or connected.
private nonisolated final class Speaker: SparkSoundOutput {
    private var player: AVAudioPlayer?

    func load() throws {
        // Ambient: quiet when the phone is on silent, and mixed in with whatever the
        // user is listening to. Without it nothing may play, since any other kind of
        // session would pause their audio.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.ambient)
        try session.setActive(true)
        guard let url = Bundle.main.url(forResource: "streak_whoosh", withExtension: "wav") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let player = try AVAudioPlayer(contentsOf: url)
        player.prepareToPlay()
        self.player = player
    }

    var isOnCall: Bool {
        // Apple doesn't accept apps that use CallKit in mainland China.
        guard Locale.current.region != .chinaMainland else { return false }
        return CXCallObserver().calls.contains { !$0.hasEnded }
    }

    func start(at liftOff: Date) -> Bool {
        let session = AVAudioSession.sharedInstance()
        guard let player, (try? session.setActive(true)) != nil else { return false }
        player.setVolume(1, fadeDuration: 0)
        player.currentTime = 0
        player.prepareToPlay()
        // Bluetooth is heard late, so it has to start early.
        let latency = session.outputLatency
        // Both clocks read together, or whatever comes between them delays the thud.
        let now = player.deviceCurrentTime
        let delay = liftOff.timeIntervalSinceNow - latency
        if delay > 0 { return player.play(atTime: now + delay) }
        // Late: join in where it should be by now, or not at all once it would miss
        // the landing.
        guard -delay < SparkTiming.flight / 2 else { return false }
        player.currentTime = -delay
        return player.play()
    }

    func fade(over seconds: TimeInterval) {
        player?.setVolume(0, fadeDuration: seconds)
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
    }
}
