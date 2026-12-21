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
    @Environment(\.openURL) private var openURL
    @State private var now = Date()
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var appeared = false
    @State private var showCelebration = false
    @State private var selectedTab: AppTab = .tracker
    @State private var shareItem: ShareableImage?
    @State private var milestonePrompt: Int?
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .dynamic

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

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
                VStack(spacing: 24) {
                    header.id("top")
                    AyahOfTheDayView(
                        ayah: AyahLibrary.ayah(on: now),
                        userName: auth.displayName,
                        now: now
                    )
                    .tourAnchor(.ayah)
                    streakHero
                    prayerList.id("prayers")
                    locationFootnote
                        .padding(.top, 4)
                }
                .animation(.easeInOut(duration: 0.4), value: AyahLibrary.ayah(on: now))
                .padding(.horizontal)
                .padding(.bottom, 16)
                .onAppear { appeared = true }
            }
            .onAppear { scrollForTourStep(proxy) }
            .onChange(of: onboarding.tourIndex) { _, _ in scrollForTourStep(proxy) }
            .onChange(of: onboarding.phase) { _, _ in scrollForTourStep(proxy) }
        }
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
        HStack(spacing: 0) {
            tabButton(.tracker, label: "Salat Tracker") {
                Image("SujoodIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 26)
            }
            tabButton(.qibla, label: "Qibla Finder") {
                Image("QiblaIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
            }
            tabButton(.streaks, label: "SalatStreaks") {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 20))
                    .frame(width: 40, height: 26)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 4)
        .background {
            Rectangle()
                .fill(.regularMaterial)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.subtle.opacity(0.2))
                        .frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func tabButton<Icon: View>(_ tab: AppTab, label: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button {
            withAnimation(Theme.motion) { selectedTab = tab }
        } label: {
            VStack(spacing: 3) {
                icon()
                Text(label)
                    .font(Theme.font(.caption2, .semibold))
            }
            .foregroundStyle(selectedTab == tab ? Theme.primary : Theme.subtle)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("SmartSalat")
                .font(Theme.titleFont)
                .foregroundStyle(Theme.text)
            Spacer()
            HStack(spacing: 10) {
                circleButton("calendar") { showHistory = true }
                circleButton("gearshape.fill") { showSettings = true }
                    .tourAnchor(.settings)
            }
        }
        .padding(.top, 8)
    }

    private func circleButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.title3)
                .foregroundStyle(Theme.subtle)
                .frame(width: 46, height: 46)
                .background(Theme.surface, in: Circle())
                .shadow(color: Theme.shadow.opacity(0.16), radius: 8, y: 4)
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: - Streak hero

    private var streakHero: some View {
        let done = store.record(for: now).fard.count
        let total = Prayer.allCases.count
        let progress = Double(done) / Double(total)
        let complete = done == total
        let ringColor = complete ? Theme.accent : Theme.primary
        let message: String = done == 0
            ? "Pray one salah to keep your streak going"
            : complete
                ? "Mashallah — all prayers complete today"
                : "Streak secured · \(done) of \(total) today"

        return VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Theme.glow.opacity(0.4))
                    .frame(width: 150, height: 150)
                    .blur(radius: 46)

                Circle()
                    .stroke(Theme.primary.opacity(0.14), lineWidth: 12)
                    .frame(width: 150, height: 150)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 150, height: 150)
                    .shadow(color: ringColor.opacity(0.4), radius: 6)

                Text("🔥")
                    .font(.system(size: 72))
                Text("\(store.streak)")
                    .font(Theme.monoNumber(size: 27, .heavy, rounded: true))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .contentTransition(.numericText())
                    .offset(y: 18)
            }
            .animation(.spring(response: 0.55, dampingFraction: 0.7), value: progress)
            .animation(.spring(response: 0.55, dampingFraction: 0.7), value: store.streak)
            .tourAnchor(.streak)

            VStack(spacing: 4) {
                Text("\(store.streak) day streak")
                    .font(Theme.font(.title3, .bold))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                Text(message)
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.subtle)
                    .contentTransition(.numericText())
            }

            shareButton
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var shareButton: some View {
        Button(action: shareStreak) {
            Label("Share", systemImage: "square.and.arrow.up")
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 18)
                .frame(height: 38)
                .background(Theme.primary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: - Prayer list

    private var prayerList: some View {
        let record = store.record(for: now)
        let next = nextPrayer
        let friday = IslamicDay.isFriday(now, in: store.displayTimeZone)
        return VStack(spacing: 16) {
            ForEach(Array(Prayer.allCases.enumerated()), id: \.element.id) { index, prayer in
                PrayerCard(
                    prayer: prayer,
                    time: store.todayTimes[prayer],
                    isNext: next?.prayer == prayer,
                    countdown: next.flatMap { $0.prayer == prayer ? countdownText(to: $0.time) : nil },
                    hasArrived: store.todayTimes[prayer].map { $0 <= now } ?? true,
                    fardDone: record.fard.contains(prayer),
                    sunnahDone: record.sunnah.contains(prayer),
                    onToggleFard: { store.toggleFard(prayer) },
                    onToggleSunnah: { store.toggleSunnah(prayer) },
                    timeZone: store.displayTimeZone,
                    isFriday: friday,
                    witrDone: prayer == .isha ? record.witr : nil,
                    onToggleWitr: prayer == .isha ? { store.toggleWitr() } : nil
                )
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 18)
                .animation(.spring(response: 0.5, dampingFraction: 0.82).delay(Double(index) * 0.07), value: appeared)
                .tourAnchor(.prayer, active: index == 0)
            }
        }
    }

    @ViewBuilder
    private var locationFootnote: some View {
        Group {
            if let city = store.selectedCity {
                Label("Times for \(city.id) · local time", systemImage: "building.2")
            } else if locationManager.isDenied {
                VStack(spacing: 6) {
                    Text("Location access is off — times shown are approximate.")
                    Button("Open Settings") {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    }
                    .font(Theme.font(.footnote, .semibold))
                    .foregroundStyle(Theme.primary)
                }
            } else if !store.hasPreciseLocation {
                Label("Finding your location…", systemImage: "location")
            } else {
                Label("Times for your location", systemImage: "location.fill")
            }
        }
        .font(Theme.font(.caption))
        .foregroundStyle(Theme.subtle)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Derived values

    private var hijriDate: String {
        var calendar = Calendar(identifier: .islamicUmmAlQura)
        calendar.locale = Locale(identifier: "en_US")
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: now) + " AH"
    }

    private var nextPrayer: (prayer: Prayer, time: Date)? {
        for prayer in Prayer.allCases {
            if let time = store.todayTimes[prayer], time > now {
                return (prayer, time)
            }
        }
        if let fajr = store.tomorrowFajr {
            return (.fajr, fajr)
        }
        return nil
    }

    private func countdownText(to date: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "in \(h)h \(m)m" : "in \(m)m"
    }
}

#Preview {
    ContentView()
}
