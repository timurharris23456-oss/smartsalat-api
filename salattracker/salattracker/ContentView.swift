//
//  ContentView.swift
//  salattracker
//
//  Created by Timur Harris on 7/3/26.
//

import SwiftUI
import Combine
import UIKit

/// The three primary tabs. Top-level so the onboarding tour can drive them.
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
    @State private var appeared = false
    @State private var showCelebration = false
    @State private var selectedTab: AppTab = .tracker
    @State private var shareItem: ShareableImage?
    @State private var milestonePrompt: Int?
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .dynamic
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
                if open { withAnimation(Theme.motion) { selectedTab = .streaks } }
            }
    }

    private var rootStack: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .tracker: trackerScreen
                case .qibla: QiblaView(store: store, locationManager: locationManager)
                case .streaks: SalatStreaksView(store: store)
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
            bottomBar.disabled(onboarding.isActive)   // tabs are driven by the tour
        }
        .task {
            store.start()
            if OnboardingCoordinator.hasCompleted {
                locationManager.requestLocation()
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
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showSettings = false }
                        }
                    }
            }
            .environmentObject(auth)
            .environmentObject(onboarding)
            .environmentObject(store)
            .preferredColorScheme(resolvedColorScheme)
        }
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                HistoryView(store: store)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showHistory = false }
                        }
                    }
            }
            .preferredColorScheme(resolvedColorScheme)
        }
        .onChange(of: showSettings) { _, isShowing in
            if !isShowing {
                store.reloadPreferences()
                if store.selectedCity == nil {
                    locationManager.requestLocation()
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if store.selectedCity == nil { locationManager.requestLocation() }
                Task { await announcements.refresh() }
            }
        }
        .onChange(of: store.record(for: now).countsForStreak) { wasCounting, isCounting in
            if isCounting && !wasCounting {
                withAnimation(.easeOut(duration: 0.3)) { showCelebration = true }
            }
        }
        .sensoryFeedback(.success, trigger: store.record(for: now).isComplete) { _, isComplete in
            isComplete
        }
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 1), trigger: showCelebration) { _, shown in
            shown
        }
        .overlay {
            if showCelebration {
                StreakCelebrationView(streak: store.streak)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissCelebration() }
                    .task {
                        try? await Task.sleep(for: .seconds(3))
                        dismissCelebration()
                    }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .preferredColorScheme(resolvedColorScheme)
        // Close any open sheet when onboarding takes over the screen.
        .onChange(of: onboarding.phase) { _, phase in
            if phase != .inactive {
                showSettings = false
                showHistory = false
            }
        }
        // Transparent guided tour: spotlights live elements on the real tabs.
        .overlayPreferenceValue(TourAnchorKey.self) { anchors in
            GeometryReader { geo in
                if onboarding.phase == .tour {
                    TourOverlay(onboarding: onboarding, anchors: anchors,
                                proxy: geo, selectedTab: $selectedTab)
                }
            }
        }
        // Full-screen onboarding pages (welcome / profile / permissions / finish).
        .overlay {
            if onboarding.isActive && onboarding.phase != .tour {
                OnboardingPages(onboarding: onboarding, auth: auth,
                                locationManager: locationManager, store: store,
                                selectedTab: $selectedTab)
            }
        }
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
                DisplayNameSetupView(auth: auth)
            }
        }
        // One-time email + display-name setup for older (username-only) accounts.
        // Shown on top so it's resolved first.
        .overlay {
            if auth.needsEmailSetup {
                EmailSetupView(auth: auth)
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
                .preferredColorScheme(resolvedColorScheme)
        }
        .onChange(of: store.streak) { _, newStreak in
            checkMilestone(newStreak)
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
                    .foregroundStyle(.white)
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

    /// Start first-run onboarding, but only once the user is signed in with any
    /// required account setup (email / display name) completed.
    private func maybeStartOnboarding() {
        guard !OnboardingCoordinator.hasCompleted, !onboarding.isActive,
              auth.isSignedIn, !auth.needsEmailSetup, !auth.needsDisplayName
        else { return }
        onboarding.start()
    }

    /// Light/dark resolved from the appearance setting; Dynamic follows the sun.
    private var resolvedColorScheme: ColorScheme {
        switch appearanceMode {
        case .light: .light
        case .dark: .dark
        case .dynamic: store.isDaytime(at: now) ? .light : .dark
        }
    }

    private func dismissCelebration() {
        guard showCelebration else { return }
        withAnimation(.easeInOut(duration: 0.35)) { showCelebration = false }
    }

    // MARK: - Tracker screen

    private var trackerScreen: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    skyHeaderBlock.id("top")
                    listSection.id("prayers")
                        .padding(.horizontal, 18)
                        .padding(.top, 22)
                    Spacer(minLength: 24)
                }
                .onAppear { appeared = true }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(SkyTone.page.ignoresSafeArea())
            .onAppear { scrollForTourStep(proxy) }
            .onChange(of: onboarding.tourIndex) { _, _ in scrollForTourStep(proxy) }
            .onChange(of: onboarding.phase) { _, _ in scrollForTourStep(proxy) }
        }
    }

    /// The sky + hero + bubbles, with the time-of-day sky as a background that
    /// extends under the status bar and fades into the dark page below.
    private var skyHeaderBlock: some View {
        VStack(spacing: 0) {
            topRow
            locationDateLine
                .padding(.top, 8)
            SkyHeroView(state: sky, timeZone: store.displayTimeZone, isFriday: isFridayNow)
                .padding(.top, 20)
            bubbleRow
                .padding(.top, 22)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 30)
        .background(alignment: .top) {
            SkyBackground(phase: sky.phase, reduceMotion: reduceMotion)
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, SkyTone.page],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 120)
                }
                .ignoresSafeArea(edges: .top)
        }
    }

    private var isFridayNow: Bool {
        IslamicDay.isFriday(now, in: store.displayTimeZone)
    }

    /// During the tour, bring the current Salat Tracker spotlight into view.
    private func scrollForTourStep(_ proxy: ScrollViewProxy) {
        guard onboarding.phase == .tour,
              let step = onboarding.currentStep,
              step.tab == .tracker,
              let target = step.scrollTo else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeInOut) {
                switch target {
                case .top: proxy.scrollTo("top", anchor: .top)
                case .prayers: proxy.scrollTo("prayers", anchor: .center)
                }
            }
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 6) {
            tabButton(.tracker, label: "Salat Tracker") {
                Image("SujoodIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 24)
            }
            tabButton(.qibla, label: "Qibla") {
                Image("QiblaIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            }
            tabButton(.streaks, label: "SalatStreaks") {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 19))
                    .frame(width: 36, height: 24)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(.horizontal, 26)
        .padding(.bottom, 4)
    }

    private func tabButton<Icon: View>(_ tab: AppTab, label: String, @ViewBuilder icon: () -> Icon) -> some View {
        let active = selectedTab == tab
        return Button {
            withAnimation(Theme.motion) { selectedTab = tab }
        } label: {
            VStack(spacing: 3) {
                icon()
                Text(label)
                    .font(Theme.font(.caption2, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(active ? Theme.primary : Theme.subtle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? Theme.primary.opacity(0.16) : .clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
    }

    // MARK: - Sky header (top row, location/date, bubbles)

    private var topRow: some View {
        HStack(spacing: 10) {
            logoMark
            Text("SmartSalat")
                .font(Theme.font(.title3, .bold))
                .foregroundStyle(.white)
            Spacer()
            streakChip
                .tourAnchor(.streak)
            glassIconButton("gearshape.fill", label: "Settings") { showSettings = true }
                .tourAnchor(.settings)
        }
        .padding(.top, 6)
    }

    private var logoMark: some View {
        Image("SujoodIcon")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 16)
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(
                LinearGradient(colors: [Color(hex: 0xF7A21B), Color(hex: 0xE8740F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var streakChip: some View {
        HStack(spacing: 5) {
            Text("🔥").font(.system(size: 15))
            Text("\(store.streak)")
                .font(Theme.monoNumber(.subheadline, .bold))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(SkyTone.glass, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Streak \(store.streak) days")
    }

    private func glassIconButton(_ systemName: String, label: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(SkyTone.glass, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private var locationDateLine: some View {
        HStack(spacing: 5) {
            Image(systemName: "location.fill").font(.system(size: 10))
            Text("\(locationName) · \(dateString)")
        }
        .font(Theme.font(.footnote, .medium))
        .foregroundStyle(SkyTone.text.opacity(0.9))
    }

    private var locationName: String {
        if let city = store.selectedCity { return city.name }
        if locationManager.isDenied { return "Location off" }
        if !store.hasPreciseLocation { return "Locating…" }
        return "Your location"
    }

    private var dateString: String {
        let style = Date.FormatStyle(timeZone: store.displayTimeZone)
            .weekday(.wide).month(.abbreviated).day()
        return now.formatted(style)
    }

    private var bubbleRow: some View {
        let record = store.record(for: now)
        let featured = sky.mode == .allDone ? nil : sky.prayer
        return HStack(spacing: 6) {
            ForEach(Prayer.allCases) { prayer in
                let done = record.fard.contains(prayer)
                let hasArrived = store.todayTimes[prayer].map { $0 <= now } ?? false
                PrayerBubble(
                    prayer: prayer,
                    state: done ? .prayed : (featured == prayer ? .featured : .upcoming),
                    time: store.todayTimes[prayer],
                    timeZone: store.displayTimeZone,
                    canMark: hasArrived,
                    isFriday: isFridayNow,
                    onTap: { store.toggleFard(prayer) }
                )
            }
        }
    }

    // MARK: - List section (Today + prayer rows)

    private var listSection: some View {
        let record = store.record(for: now)
        let done = record.fard.count
        let total = Prayer.allCases.count
        return VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text("Today")
                    .font(Theme.font(.title3, .bold))
                    .foregroundStyle(SkyTone.text)
                progressDots(done: done, total: total)
                Text("\(done) of \(total)")
                    .font(Theme.monoNumber(.subheadline, .semibold))
                    .foregroundStyle(SkyTone.subtle)
                Spacer()
                historyButton
            }

            VStack(spacing: 10) {
                ForEach(Array(Prayer.allCases.enumerated()), id: \.element.id) { index, prayer in
                    let featured = sky.mode != .allDone && sky.prayer == prayer
                    TrackerPrayerRow(
                        prayer: prayer,
                        time: store.todayTimes[prayer],
                        timeZone: store.displayTimeZone,
                        highlighted: featured,
                        highlightLabel: sky.mode == .current ? "NOW" : "NEXT",
                        countdownTo: featured ? sky.countdownTo : nil,
                        hasArrived: store.todayTimes[prayer].map { $0 <= now } ?? false,
                        done: record.fard.contains(prayer),
                        isFriday: isFridayNow,
                        onToggle: { store.toggleFard(prayer) }
                    )
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 14)
                    .animation(reduceMotion ? nil :
                        .spring(response: 0.5, dampingFraction: 0.85).delay(Double(index) * 0.06),
                        value: appeared)
                    .tourAnchor(.prayer, active: index == 0)
                }
            }
        }
    }

    private func progressDots(done: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < done ? SkyTone.green : Color.white.opacity(0.18))
                    .frame(width: 7, height: 7)
            }
        }
    }

    private var historyButton: some View {
        Button { showHistory = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 12, weight: .semibold))
                Text("History").font(Theme.font(.subheadline, .semibold))
            }
            .foregroundStyle(SkyTone.orange)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(SkyTone.orange.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Prayer history")
    }
}

#Preview {
    ContentView()
}
