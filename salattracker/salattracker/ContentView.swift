//
//  ContentView.swift
//  salattracker
//
//  Created by Timur Harris on 7/3/26.
//

import SwiftUI
import Combine
import CoreLocation
import UIKit

/// The three primary tabs. Top-level so the tutorial can drive them.
enum AppTab { case tracker, qibla, streaks }

struct ContentView: View {
    @EnvironmentObject private var store: PrayerStore
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var onboarding: OnboardingCoordinator
    @EnvironmentObject private var updateManager: AppUpdateManager
    @EnvironmentObject private var announcements: AnnouncementManager
    @EnvironmentObject private var deepLink: DeepLinkRouter
    @StateObject private var locationManager = LocationManager()
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var showSettings = false
    @State private var showHistory = false
    /// From opening History until it has fully closed.
    @State private var historyCovers = false
    @State private var selectedTab: AppTab = .tracker
    @State private var shareItem: ShareableImage?
    @State private var milestonePrompt: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    /// The sky + hero to show at the top of the tracker, derived purely from the
    /// clock, today's times and which fard prayers are marked.
    private var sky: SkyState {
        SkyModel.state(now: now,
                       times: store.todayTimes,
                       sunrise: store.sunrise,
                       tomorrowFajr: store.tomorrowFajr,
                       marked: store.record(for: now).fard)
    }

    var body: some View {
        rootStack
            // A widget's "Add a friend" deep link switches to the Streaks tab
            // (SalatStreaksView then opens the add-friend sheet).
            .onChange(of: deepLink.openAddFriend) { _, open in
                guard open else { return }
                // Not in the middle of the tutorial, which goes from page to page itself.
                if onboarding.isActive { deepLink.openAddFriend = false; return }
                withAnimation(Theme.motion) { selectedTab = .streaks }
            }
            // The streak reminder was tapped: the prayers, whatever was open before.
            .onChange(of: deepLink.openPrayers, initial: true) { _, open in
                guard open else { return }
                deepLink.openPrayers = false
                guard !onboarding.isActive else { return }
                showSettings = false
                showHistory = false
                shareItem = nil
                withAnimation(Theme.motion) { selectedTab = .tracker }
            }
            // Coming back: be right before the page is seen, without playing the
            // hours in between as an animation.
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.willEnterForegroundNotification)) { _ in
                    var instantly = Transaction()
                    instantly.disablesAnimations = true
                    withTransaction(instantly) { refreshNow() }
                }
    }

    private var rootStack: some View {
        ZStack {
            // The tracker brings its own page colour.
            if selectedTab == .tracker {
                SkyTone.page.ignoresSafeArea()
            } else {
                Theme.background.ignoresSafeArea()
            }

            Group {
                switch selectedTab {
                case .tracker: trackerScreen
                case .qibla: QiblaView(store: store, locationManager: locationManager,
                                        placeName: locationName, isOnTour: onboarding.isOnTips,
                                        coveredFrom: onboarding.isOnTips ? onboarding.cardTop : nil)
                case .streaks: SalatStreaksView(store: store, auth: auth,
                                                isUncovered: !hasPrompt && (!onboarding.isActive || onboarding.isOnTips),
                                                isBusy: onboarding.isActive)
                }
            }
            .transition(.opacity)
        }
        .overlay(alignment: .bottom) {
            if milestonePrompt != nil, selectedTab == .tracker, !onboarding.isActive {
                milestoneBanner
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(selectedTab: $selectedTab)
                .disabled(onboarding.isActive)   // the tutorial changes the tabs
        }
        // VoiceOver reads only the tutorial while it is there.
        .accessibilityHidden(onboarding.isActive)
        .task {
            store.start()
            if OnboardingCoordinator.hasCompleted {
                // Whoever picked a city instead isn't asked for the location again.
                if store.selectedCity == nil || locationManager.authorizationStatus != .notDetermined {
                    locationManager.requestLocation()
                }
                if await NotificationScheduler.shared.requestPermission() {
                    store.scheduleNotifications()
                }
            } else {
                // First run: start onboarding once any required account setup
                // (email / display name) is out of the way.
                maybeStartOnboarding()
            }
            checkMilestone(store.streak)
            await announcements.refresh()
        }
        // Account-setup gates clear asynchronously after /me loads; start
        // onboarding reactively once they're resolved.
        .onChange(of: auth.needsEmailSetup) { _, _ in maybeStartOnboarding() }
        .onChange(of: auth.needsDisplayName) { _, _ in maybeStartOnboarding() }
        .onChange(of: auth.profileLoaded) { _, _ in maybeStartOnboarding() }
        .onReceive(locationManager.$coordinate) { coordinate in
            if let coordinate {
                store.updateLocation(coordinate)
            }
        }
        .onReceive(clock) { date in
            now = date
            store.tick(now: date)
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView(locationManager: locationManager, placeName: locationName) { showSettings = false }
                .environmentObject(auth)
                .environmentObject(onboarding)
                .environmentObject(store)
        }
        .onChange(of: showHistory) { _, isShowing in if isShowing { historyCovers = true } }
        .fullScreenCover(isPresented: $showHistory, onDismiss: { historyCovers = false }) {
            HistoryView(store: store)
        }
        .onChange(of: showSettings) { _, isShowing in
            if !isShowing {
                store.reloadPreferences()
                followLocation()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Don't show the time (or day) from when the app was last open.
                refreshNow()
                followLocation()
                Task { await announcements.refresh() }
            }
        }
        .sensoryFeedback(.success, trigger: store.record(for: now).isComplete) { _, isComplete in
            isComplete
        }
        // Close any open sheet when the tutorial takes over the screen.
        .onChange(of: onboarding.isActive) { _, isActive in
            if isActive {
                showSettings = false
                showHistory = false
            }
        }
        .onChange(of: onboarding.tab) { _, tab in
            if let tab { withAnimation(Theme.motion) { selectedTab = tab } }
        }
        // The first tip gets a circle that isn't a prayer of the store.
        .onChange(of: onboarding.needsPractice) { _, needed in
            if needed {
                onboarding.offer(.now(now, times: store.todayTimes, marked: store.record(for: now).fard))
            }
        }
        .modifier(TutorialLayers(onboarding: onboarding, auth: auth, locationManager: locationManager, store: store))
        // One-time friend-privacy choice for existing users (who onboarded
        // before this setting existed). Shows until they pick; default is Full.
        .overlay {
            if needsPrivacyChoice {
                FriendPrivacyPrompt(auth: auth)
            }
        }
        // One-time display-name step for a verified account that has no name yet
        // (e.g. sign-up interrupted before the name step).
        .overlay {
            if auth.needsDisplayName && !auth.needsEmailSetup {
                DisplayNameSetupView(auth: auth, streak: store.streak)
            }
        }
        // One-time email + display-name setup for older (username-only) accounts.
        // Shown on top so it's resolved first.
        .overlay {
            if auth.needsEmailSetup {
                EmailSetupView(auth: auth, streak: store.streak)
            }
        }
        // One-time, server-controlled announcement — only once the user is in
        // the main app (never over onboarding, account setup, or the update gate).
        .overlay {
            if canShowAnnouncement, let announcement = announcements.pending {
                AnnouncementPopup(manager: announcements, announcement: announcement)
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .animation(Theme.motion, value: canShowAnnouncement)
        // Shareable streak card preview → iOS share sheet.
        .sheet(item: $shareItem) { item in
            StreakSharePreview(image: item.image)
        }
        // On the tracker the streak chip says when it is time (onStreakSettled).
        .onChange(of: selectedTab) { _, tab in
            if tab == .tracker { checkMilestone(store.streak) }
        }
    }

    // MARK: - Streak sharing

    /// Render my streak card and open the preview → share flow.
    private func shareStreak() {
        if let image = StreakShare.render(streak: store.streak) {
            shareItem = ShareableImage(image: image)
        }
    }

    /// Offer a one-time "share it?" prompt the first time a milestone is reached.
    private func checkMilestone(_ streak: Int) {
        guard milestonePrompt == nil, let milestone = StreakMilestone.unseen(for: streak) else { return }
        withAnimation(Theme.motion) { milestonePrompt = milestone }
    }

    private func dismissMilestone(share: Bool) {
        if let milestone = milestonePrompt { StreakMilestone.markSeen(milestone) }
        withAnimation(Theme.motion) { milestonePrompt = nil }
        if share { shareStreak() }
    }

    private var milestoneBanner: some View {
        HStack(spacing: 12) {
            Text("🎉").font(.system(size: 26))
            VStack(alignment: .leading, spacing: 1) {
                Text("\(milestonePrompt ?? 0)-day streak!")
                    .font(Theme.font(.subheadline, .bold))
                    .foregroundStyle(Theme.text)
                Text("Share it?")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Button("Later") { dismissMilestone(share: false) }
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.subtle)
            Button { dismissMilestone(share: true) } label: {
                Text("Share")
                    .font(Theme.font(.subheadline, .bold))
                    .foregroundStyle(Theme.onFill)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Theme.primary, in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.2), radius: 16, y: 6)
        )
        .padding(.horizontal, 16)
        .padColumn()
    }

    /// Existing users who've finished onboarding but never chose a friend-privacy
    /// mode are prompted once (new users pick it during onboarding instead).
    /// Deferred until any required account setup is resolved.
    private var needsPrivacyChoice: Bool {
        auth.profileLoaded && auth.friendPrivacy == nil
            && OnboardingCoordinator.hasCompleted && !onboarding.isActive
            && !auth.needsEmailSetup && !auth.needsDisplayName
    }

    /// Whether the announcement popup may appear: only when the user is in the
    /// main app — not during onboarding, the email/display-name setup, the
    /// friend-privacy choice, or the Update Required gate.
    private var canShowAnnouncement: Bool {
        announcements.pending != nil
            && !updateManager.mustUpdate
            && !onboarding.isActive
            && !auth.needsEmailSetup
            && !auth.needsDisplayName
            && !needsPrivacyChoice
    }

    /// One of the full-screen prompts above is up.
    private var hasPrompt: Bool {
        needsPrivacyChoice || canShowAnnouncement || auth.needsDisplayName || auth.needsEmailSetup
    }

    /// Start first-run onboarding, but only once the user is signed in with any
    /// required account setup (email / display name) completed.
    private func maybeStartOnboarding() {
        onboarding.startIfNew(isSignedIn: auth.isSignedIn,
                              needsAccountSetup: auth.needsEmailSetup || auth.needsDisplayName)
    }

    /// Where I am now. The first time iOS asks for it, that is on the tutorial's own page
    /// and never before it.
    private func followLocation() {
        guard store.selectedCity == nil else { return }
        let mayAsk = OnboardingCoordinator.hasCompleted && !onboarding.isActive
        if mayAsk || locationManager.authorizationStatus != .notDetermined { locationManager.requestLocation() }
    }

    // MARK: - Tracker screen

    private var trackerScreen: some View {
        SkyTrackerBody(
            data: trackerData,
            reduceMotion: reduceMotion,
            isUncovered: !showSettings && !showHistory
                && (!onboarding.isActive || onboarding.isOnTips),
            holdsStreak: historyCovers,
            practice: onboarding.practice,
            scrollTarget: tourScrollTarget,
            // Mark the day on screen, even if midnight passed a moment ago.
            onToggleFard: { store.toggleFard($0, on: now) },
            onSettings: { showSettings = true },
            onHistory: { showHistory = true },
            onStreak: { withAnimation(Theme.motion) { selectedTab = .streaks } },
            onStreakSettled: checkMilestone
        )
        // Move on the moment the countdown runs out, not at the next clock tick.
        .task(id: sky.countdownTo) {
            guard let wait = sky.countdownTo?.timeIntervalSinceNow, wait > 0 else { return }
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { now = Date() }
        }
    }

    private func refreshNow() {
        now = Date()
        store.tick(now: now)
    }

    private var trackerData: TrackerData {
        TrackerData(
            sky: sky,
            times: store.todayTimes,
            marked: store.record(for: now).fard,
            streak: store.streak,
            locationName: locationName,
            dateString: dateString,
            isFriday: IslamicDay.isFriday(now, in: store.displayTimeZone),
            now: now,
            timeZone: store.displayTimeZone
        )
    }

    /// What the tutorial needs on the screen of a small phone. Afterwards the page starts
    /// at its top.
    private var tourScrollTarget: TrackerScroll? {
        switch onboarding.phase {
        case .tips where onboarding.tip == .mark: onboarding.practice.map { .row($0.prayer) }
        case .tips where onboarding.tip == .history: .history
        case .ready: .top
        default: nil
        }
    }

    private var locationName: String {
        if let city = store.selectedCity { return city.name }
        if let locality = locationManager.localityName { return locality }
        if locationManager.isDenied { return "Location off" }
        if !store.hasPreciseLocation { return "Locating…" }
        return "Your location"
    }

    private var dateString: String {
        let style = Date.FormatStyle(timeZone: store.displayTimeZone)
            .weekday(.wide).month(.abbreviated).day()
        return now.formatted(style)
    }
}

#Preview {
    ContentView()
}
