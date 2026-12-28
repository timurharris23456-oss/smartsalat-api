//
//  OnboardingCoordinator.swift
//  salattracker
//
//  Where the tutorial is: three pages to set up the app, four tips on its real pages and
//  a last page. It starts by itself once on every phone; Settings can play it again.
//

import Combine
import SwiftUI

/// One stop on the real pages of the app. Every sentence has to be true there.
enum Tip: Int, CaseIterable {
    case mark, history, qibla, streaks

    var tab: AppTab {
        switch self {
        case .mark, .history: .tracker
        case .qibla: .qibla
        case .streaks: .streaks
        }
    }

    var title: String {
        switch self {
        case .mark: "Prayed? Tap this circle"
        case .history: "Forgot to mark one?"
        case .qibla: "Find the Qibla"
        case .streaks: "Grow your flame"
        }
    }

    var message: String {
        switch self {
        case .mark: "It turns green and counts for today. Pray at least one a day to keep your streak."
        case .history: "Open History, pick the day and fix it."
        case .qibla: "Turn your \(Pad.device) until the line points to the Kaaba and the globe glows."
        case .streaks: "Your rank goes up as your streak grows. Tap the top button to add friends."
        }
    }

    var next: Tip? { Tip(rawValue: rawValue + 1) }
    var previous: Tip? { Tip(rawValue: rawValue - 1) }
}

/// The circle to try out in the first tip. It lives only here: it is never a prayer of
/// the store, so nothing can save it, count it or send it.
struct Practice: Equatable {
    let prayer: Prayer
    /// No prayer can be marked right now, so this row only shows how it works.
    let isExample: Bool
    var isMarked = false

    /// The newest prayer that can be marked now. Otherwise the next one to come, or the
    /// last one of a day that is complete.
    static func now(_ now: Date, times: [Prayer: Date], marked: Set<Prayer>) -> Practice {
        let open = Prayer.allCases.filter { !marked.contains($0) }
        if let prayer = open.last(where: { times[$0].map { $0 <= now } ?? false }) {
            return Practice(prayer: prayer, isExample: false)
        }
        return Practice(prayer: open.first ?? .isha, isExample: true)
    }
}

@MainActor
final class OnboardingCoordinator: ObservableObject {
    enum Phase {
        case inactive
        case location, notifications, friends
        case tips
        case ready
    }

    // Announced once they have changed, not just before it as `@Published` does. A step
    // often ends together with an answer from iOS or the server, while the app is drawing
    // itself again; a screen drawn in between would keep showing the step before.
    let objectWillChange = ObservableObjectPublisher()

    private(set) var phase = Phase.inactive { didSet { objectWillChange.send() } }
    private(set) var tip = Tip.mark { didSet { objectWillChange.send() } }
    private(set) var practice: Practice? { didSet { objectWillChange.send() } }
    /// Where the Qibla tip's card begins on the screen, so that the globe stays above it.
    var cardTop: CGFloat? { didSet { if cardTop != oldValue { objectWillChange.send() } } }

    /// Saved on people's phones since the first tutorial, so it may never change: it is
    /// how the app knows not to show them this one.
    nonisolated static let completedKey = "hasCompletedOnboarding"

    /// Whether a tutorial has been finished on this phone.
    nonisolated static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    var isActive: Bool { phase != .inactive }
    var isOnTips: Bool { phase == .tips }

    /// The page of the app that has to be behind it.
    var tab: AppTab? {
        switch phase {
        case .tips: tip.tab
        case .ready: .tracker
        case .inactive, .location, .notifications, .friends: nil
        }
    }

    // MARK: - From page to page

    /// Only for someone new, and once nothing else has to be asked first.
    func startIfNew(isSignedIn: Bool, needsAccountSetup: Bool) {
        guard !Self.hasCompleted, !isActive, isSignedIn, !needsAccountSetup else { return }
        start()
    }

    func start() {
        tip = .mark
        practice = nil
        cardTop = nil
        go(to: .location)
        #if DEBUG
        // `-TUTORIAL 5` starts at the fifth of the eight pages.
        switch UserDefaults.standard.integer(forKey: "TUTORIAL") {
        case 2: phase = .notifications
        case 3: phase = .friends
        case let page where (4...7).contains(page): (tip, phase) = (Tip.allCases[page - 4], .tips)
        case 8: phase = .ready
        default: break
        }
        #endif
    }

    /// After one of the three pages.
    func next() {
        switch phase {
        case .location: go(to: .notifications)
        case .notifications: go(to: .friends)
        case .friends: go(to: .tips)
        case .inactive, .tips, .ready: break
        }
    }

    func nextTip() {
        if let next = tip.next { show(next) } else { skipTips() }
    }

    func previousTip() {
        if let previous = tip.previous { show(previous) }
    }

    /// To the last page.
    func skipTips() {
        practice = nil
        go(to: .ready)
    }

    /// The tutorial is done, and won't start by itself again.
    func complete() {
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        practice = nil
        go(to: .inactive)
    }

    private func show(_ tip: Tip) {
        withAnimation(.easeInOut(duration: 0.3)) {
            practice = nil
            cardTop = nil
            self.tip = tip
        }
    }

    private func go(to phase: Phase) {
        withAnimation(.easeInOut(duration: 0.35)) { self.phase = phase }
    }

    // MARK: - The practice circle

    var needsPractice: Bool { phase == .tips && tip == .mark }

    func offer(_ practice: Practice) {
        guard needsPractice, self.practice == nil else { return }
        self.practice = practice
    }

    func tapPractice() {
        practice?.isMarked.toggle()
    }
}
