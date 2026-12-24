//
//  StreakCounter.swift
//  salattracker
//
//  Which number the streak chip shows, and when. The streak itself is saved the
//  moment a prayer is marked; only the number on the chip waits for the spark to
//  land. Plain values and no drawing, so every way it can be interrupted is
//  covered by tests (StreakCounterTests).
//

import Foundation

/// Where a prayer was tapped: its row in the list, or its bubble in the sky.
struct SparkSource: Hashable {
    enum Place { case row, bubble }
    let prayer: Prayer
    let place: Place
}

struct StreakCounter: Equatable {
    /// How a raised streak is shown.
    enum Style {
        case spark      // a spark carries it to the chip
        case calm       // Reduce Motion: the chip glows, nothing flies
        case plain      // the chip can't be seen: only the number
    }

    /// One raise being played, from the tap until the chip has stopped glowing.
    struct Play: Equatable, Identifiable {
        enum Stage { case flying, landed, glowing }
        let id: Int
        let source: SparkSource
        let start: Date
        /// Whether a spark flies, or (with Reduce Motion) the chip only glows.
        let flies: Bool
        fileprivate(set) var stage: Stage

        /// Whether there is a spark to draw (its last embers outlive the landing).
        var hasSpark: Bool { stage != .glowing }
    }

    /// A spark's flight as its sound follows it.
    struct Flight: Equatable {
        let id: Int
        let liftOff: Date
    }

    /// The heartbeat of a raise, and when it is felt.
    struct Pulse: Equatable {
        let id: Int
        let moment: Date
    }

    /// The real streak, always up to date.
    private(set) var actual: Int
    /// The number on the chip.
    private(set) var shown: Int
    private(set) var play: Play?
    /// While History is open, changes wait until it has closed.
    private(set) var isHeld = false

    // Each goes up by one when its moment comes, to set off what belongs to it.
    private(set) var landings = 0   // the flare, the ring
    private(set) var glows = 0      // the chip's glow, also with Reduce Motion
    private(set) var raises = 0     // the VoiceOver announcement, however it was shown

    private var plays = 0

    init(_ streak: Int) {
        actual = streak
        shown = streak
    }

    /// The number, once nothing is moving or waiting any more.
    var settled: Int? { play == nil && !isHeld ? shown : nil }

    /// There from the tap until the chip has stopped glowing, and gone at once if
    /// that is cut short. The sound plays for as long as it is there.
    var flight: Flight? {
        guard let play, play.flies else { return nil }
        return Flight(id: play.id, liftOff: play.start.addingTimeInterval(SparkTiming.liftOff))
    }

    /// There as long as `play` is, so it is gone at once if a spark is called off.
    /// Felt as the spark lands or, with Reduce Motion, as the number rolls.
    var pulse: Pulse? {
        guard let play else { return nil }
        return Pulse(id: play.id, moment: play.start.addingTimeInterval(play.flies ? SparkTiming.landing : 0))
    }

    /// The saved streak changed. `source` is the mark that did it, if it was a tap
    /// on this page; anything else (unmarking, History, another device) just
    /// changes the number.
    mutating func update(to streak: Int, tapped source: SparkSource? = nil,
                         style: Style = .spark, at now: Date = Date()) {
        guard streak != actual else { return }
        let rose = streak > actual
        actual = streak
        // Whatever was playing was about the old number.
        play = nil
        guard !isHeld else { return }
        guard rose, let source else {
            shown = streak
            return
        }
        plays += 1
        switch style {
        case .spark:
            play = Play(id: plays, source: source, start: now, flies: true, stage: .flying)
        case .calm:
            play = Play(id: plays, source: source, start: now, flies: false, stage: .glowing)
            glows += 1
            arrive()
        case .plain:
            arrive()
        }
    }

    /// The spark reached the flame.
    mutating func land(_ id: Int) {
        guard play?.id == id, play?.stage == .flying else { return }
        play?.stage = .landed
        landings += 1
        glows += 1
        arrive()
    }

    /// The last ember went out; only the chip still glows.
    mutating func burnOut(_ id: Int) {
        guard play?.id == id, play?.stage == .landed else { return }
        play?.stage = .glowing
    }

    /// The chip stopped glowing.
    mutating func finish(_ id: Int) {
        guard play?.id == id, play?.stage != .flying else { return }
        play = nil
    }

    /// The page can't be seen any more: no more waiting for a spark.
    mutating func interrupt() {
        let wasFlying = play?.stage == .flying
        play = nil
        if wasFlying { arrive() }
    }

    /// History opened: what is changed there shows once it has closed.
    mutating func hold() {
        interrupt()
        isHeld = true
    }

    mutating func release() {
        isHeld = false
        shown = actual
    }

    private mutating func arrive() {
        shown = actual
        raises += 1
    }
}
