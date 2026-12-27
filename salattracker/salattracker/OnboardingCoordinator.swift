//
//  OnboardingCoordinator.swift
//  salattracker
//
//  Drives the first-run onboarding: a welcome screen, profile-photo prompt,
//  permission primers, a guided spotlight tour of the real screens, and a
//  finish screen. Completion is stored so it only shows once; Settings can
//  replay it on demand.
//

import SwiftUI
import Combine

/// Where to scroll the Salat Tracker screen for a given tour step.
enum TrackerScroll {
    case top
    case prayers
}

/// One stop on the guided spotlight tour.
struct TourStep: Identifiable {
    let id = UUID()
    let spotlight: SpotlightID
    let tab: AppTab
    let title: String
    let message: String
    var scrollTo: TrackerScroll? = nil
    /// Draw the spotlight as a circle (flames, compass, round buttons) vs a
    /// rounded rectangle (cards).
    var isCircle: Bool = false
}

@MainActor
final class OnboardingCoordinator: ObservableObject {
    enum Phase: Equatable {
        case inactive
        case welcome
        case profile
        case privacy
        case permissions
        case tour
        case finish
    }

    @Published var phase: Phase = .inactive
    /// 0 = location primer, 1 = notifications primer.
    @Published var permissionStep = 0
    @Published var tourIndex = 0

    nonisolated static let completedKey = "hasCompletedOnboarding"

    /// Whether onboarding has been finished on this device.
    nonisolated static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    var isActive: Bool { phase != .inactive }

    /// The guided tour, in order. Each step covers one of the app's screens.
    let steps: [TourStep] = [
        TourStep(spotlight: .streak, tab: .tracker,
                 title: "Your Streak Flame",
                 message: "Your flame grows for every day you pray. Complete at least one prayer a day to keep it burning.",
                 scrollTo: .top, isCircle: false),
        TourStep(spotlight: .prayer, tab: .tracker,
                 title: "Mark Your Prayers",
                 message: "Tap a prayer — in the list or the bubbles up top — to mark it done. The prayer that's now or coming up next glows orange, until you mark Isha.",
                 scrollTo: .prayers),
        TourStep(spotlight: .qibla, tab: .qibla,
                 title: "Find the Qibla",
                 message: "Hold your phone flat and turn until the gold line points straight up. Then you're facing the Kaaba in Makkah.",
                 isCircle: true),
        TourStep(spotlight: .addFriend, tab: .streaks,
                 title: "Streak With Friends",
                 message: "Add friends by their code for a shared leaderboard. Nudge them when they haven't prayed yet, and reach new ranks with your streak. Tap a friend to see their prayer calendar, if they share it.",
                 isCircle: true),
        TourStep(spotlight: .settings, tab: .tracker,
                 title: "Settings",
                 message: "Tap the gear any time to change your photo, prayer calculation method, and more.",
                 scrollTo: .top, isCircle: true),
    ]

    var currentStep: TourStep? {
        steps.indices.contains(tourIndex) ? steps[tourIndex] : nil
    }

    var isLastStep: Bool { tourIndex >= steps.count - 1 }

    // MARK: - Transitions

    /// Begin the full onboarding flow from the welcome screen.
    func start() {
        permissionStep = 0
        tourIndex = 0
        withAnimation(.easeInOut) { phase = .welcome }
    }

    func goToProfile() { withAnimation(.easeInOut) { phase = .profile } }
    func goToPrivacy() { withAnimation(.easeInOut) { phase = .privacy } }
    func goToPermissions() { withAnimation(.easeInOut) { phase = .permissions } }
    func goToNotifications() { withAnimation(.easeInOut) { permissionStep = 1 } }

    func beginTour() {
        tourIndex = 0
        withAnimation(.easeInOut) { phase = .tour }
    }

    func nextTour() {
        if isLastStep {
            withAnimation(.easeInOut) { phase = .finish }
        } else {
            tourIndex += 1
        }
    }

    func prevTour() {
        if tourIndex > 0 { tourIndex -= 1 }
    }

    func skipTour() {
        withAnimation(.easeInOut) { phase = .finish }
    }

    /// Mark onboarding done and dismiss it.
    func complete() {
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        withAnimation(.easeInOut) { phase = .inactive }
    }
}
