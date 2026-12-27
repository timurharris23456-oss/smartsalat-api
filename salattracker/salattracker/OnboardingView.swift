//
//  OnboardingView.swift
//  salattracker
//
//  The first-run onboarding UI: full-screen welcome / profile / permission /
//  finish pages, plus a transparent guided tour that spotlights real elements
//  on the live app screens. Styled to match the app's warm amber/dark theme.
//

import SwiftUI
import PhotosUI
import CoreLocation

// MARK: - Full-screen pages (welcome, profile, permissions, finish)

struct OnboardingPages: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @ObservedObject var auth: AuthManager
    @ObservedObject var locationManager: LocationManager
    let store: PrayerStore
    @Binding var selectedTab: AppTab

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            Group {
                switch onboarding.phase {
                case .welcome:
                    WelcomePage(onboarding: onboarding)
                case .profile:
                    ProfilePage(onboarding: onboarding, auth: auth)
                case .privacy:
                    PrivacyPage(onboarding: onboarding, auth: auth)
                case .permissions:
                    PermissionsPage(onboarding: onboarding, auth: auth,
                                    locationManager: locationManager, store: store)
                case .finish:
                    FinishPage(onboarding: onboarding, selectedTab: $selectedTab)
                default:
                    EmptyView()
                }
            }
            .padding(28)
        }
        .transition(.opacity)
    }
}

// MARK: Welcome

private struct WelcomePage: View {
    @ObservedObject var onboarding: OnboardingCoordinator

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Text("🕌").font(.system(size: 96))
            VStack(spacing: 12) {
                Text("Welcome to SmartSalat")
                    .font(Theme.font(.largeTitle, .bold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.text)
                Text("Build a daily prayer habit, find the Qibla, and keep a streak going with your friends.")
                    .font(Theme.font(.body))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.subtle)
                    .padding(.horizontal, 12)
            }
            Spacer()
            OnboardingButton(title: "Get Started") { onboarding.goToProfile() }
        }
    }
}

// MARK: Profile photo

private struct ProfilePage: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @ObservedObject var auth: AuthManager
    @State private var item: PhotosPickerItem?

    private var initials: String {
        let letters = (auth.username ?? "").split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
    private var hasPhoto: Bool { auth.avatarData != nil }

    var body: some View {
        // Read main-actor state here, not inside the nonisolated PhotosPicker
        // label closure below, to avoid an actor-isolation warning.
        let avatarData = auth.avatarData
        let avatarInitials = initials
        return VStack(spacing: 20) {
            Spacer()
            VStack(spacing: 10) {
                Text("Add a Profile Photo")
                    .font(Theme.font(.largeTitle, .bold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.text)
                Text("Your friends will see it next to your name on the SalatStreaks leaderboard.")
                    .font(Theme.font(.body))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.subtle)
                    .padding(.horizontal, 12)
            }

            PhotosPicker(selection: $item, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    AvatarView(initials: avatarInitials, imageData: avatarData, size: 132)
                        .overlay(Circle().strokeBorder(Theme.primary.opacity(0.25), lineWidth: 1))
                    Image(systemName: "camera.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onFill)
                        .padding(11)
                        .background(Theme.primary, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
                }
            }
            .padding(.vertical, 6)

            if auth.isWorking { ProgressView() }

            Spacer()

            OnboardingButton(title: hasPhoto ? "Continue" : "Skip for now") {
                onboarding.goToPrivacy()
            }
            if hasPhoto {
                Button("Skip for now") { onboarding.goToPrivacy() }
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(Theme.subtle)
            }
        }
        .onChange(of: item) { _, newItem in
            Task {
                if let newItem,
                   let raw = try? await newItem.loadTransferable(type: Data.self),
                   let jpeg = ProfileImage.jpeg(from: raw) {
                    await auth.setAvatar(jpeg)
                }
            }
        }
    }
}

// MARK: Friend privacy

private struct PrivacyPage: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @ObservedObject var auth: AuthManager

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 16)
                FriendPrivacyChoiceView { choice in
                    Task { await auth.setFriendPrivacy(choice) }
                    onboarding.goToPermissions()
                }
                Spacer(minLength: 16)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: Permissions primer

private struct PermissionsPage: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @ObservedObject var auth: AuthManager
    @ObservedObject var locationManager: LocationManager
    let store: PrayerStore

    @State private var awaitingLocation = false
    @State private var working = false

    var body: some View {
        GeometryReader { page in
            // In the middle of the screen, or scrolling when large text needs more room.
            ScrollView {
                VStack {
                    Spacer()
                    Group {
                        if onboarding.permissionStep == 0 {
                            locationPrimer
                        } else {
                            notificationPrimer
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            // The second page starts at its top, wherever the first one was left.
            .id(onboarding.permissionStep)
        }
        .onChange(of: locationManager.authorizationStatus) { _, status in
            if awaitingLocation && status != .notDetermined {
                awaitingLocation = false
                onboarding.goToNotifications()
            }
        }
    }

    private var locationPrimer: some View {
        PermissionPrimer(
            icon: "location.fill",
            title: "Location",
            message: "SmartSalat uses your location to calculate accurate prayer times and point you toward the Qibla. We never get your location. Apple's map service uses it to find your city's name.",
            primaryTitle: "Allow Location",
            onPrimary: {
                if locationManager.authorizationStatus == .notDetermined {
                    awaitingLocation = true
                    locationManager.requestLocation()   // triggers the system prompt
                } else {
                    onboarding.goToNotifications()
                }
            },
            onSkip: { onboarding.goToNotifications() }
        )
    }

    private var notificationPrimer: some View {
        PermissionPrimer(
            icon: "bell.badge.fill",
            title: "Notifications",
            message: "Get a gentle reminder at each prayer time, and a nudge when a friend wants to encourage you. You can change this later in iPhone Settings.",
            primaryTitle: "Allow Notifications",
            working: working,
            onPrimary: {
                Task {
                    working = true
                    let granted = await auth.enableNotifications()
                    if granted { store.scheduleNotifications() }
                    working = false
                    onboarding.beginTour()
                }
            },
            onSkip: { onboarding.beginTour() }
        )
    }
}

private struct PermissionPrimer: View {
    let icon: String
    let title: String
    let message: String
    let primaryTitle: String
    var working: Bool = false
    let onPrimary: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().fill(Theme.primary.opacity(0.15)).frame(width: 118, height: 118)
                Image(systemName: icon)
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.primary)
            }
            Text(title)
                .font(Theme.font(.largeTitle, .bold))
                .foregroundStyle(Theme.text)
                // One long word: rather a little smaller than broken in two.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(message)
                .font(Theme.font(.body))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.subtle)
                .padding(.horizontal, 8)

            Spacer().frame(height: 6)

            OnboardingButton(title: primaryTitle, working: working, action: onPrimary)
                .multilineTextAlignment(.center)
            Button("Not now", action: onSkip)
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.subtle)
                .disabled(working)
        }
    }
}

// MARK: Finish

private struct FinishPage: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @Binding var selectedTab: AppTab

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().fill(Theme.accent.opacity(0.18)).frame(width: 130, height: 130)
                Image(systemName: "checkmark")
                    .font(.system(size: 60, weight: .bold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(spacing: 12) {
                Text("You're all set")
                    .font(Theme.font(.largeTitle, .bold))
                    .foregroundStyle(Theme.text)
                Text("Mark your prayers each day to grow your streak. May Allah accept your worship.")
                    .font(Theme.font(.body))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.subtle)
                    .padding(.horizontal, 12)
            }
            Spacer()
            OnboardingButton(title: "Mark My First Prayer") {
                selectedTab = .tracker
                onboarding.complete()
            }
        }
    }
}

// MARK: - Shared primary button

private struct OnboardingButton: View {
    let title: String
    var working: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if working { ProgressView().tint(Theme.onFill) }
                Text(title).font(Theme.font(.headline))
            }
            .foregroundStyle(Theme.onFill)
            .frame(maxWidth: .infinity)
            .padding()
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(working)
    }
}

// MARK: - Guided spotlight tour (transparent, over the live app)

struct TourOverlay: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    let anchors: [SpotlightID: Anchor<CGRect>]
    let proxy: GeometryProxy
    @Binding var selectedTab: AppTab

    private var spotlightRect: CGRect? {
        guard let step = onboarding.currentStep, let anchor = anchors[step.spotlight] else { return nil }
        return proxy[anchor]
    }

    var body: some View {
        let step = onboarding.currentStep
        ZStack(alignment: .topLeading) {
            SpotlightScrim(rect: spotlightRect, isCircle: step?.isCircle ?? false)

            if let rect = spotlightRect {
                SpotlightRing(rect: rect, isCircle: step?.isCircle ?? false)
            }

            if let step {
                TourTipCard(
                    step: step,
                    index: onboarding.tourIndex,
                    total: onboarding.steps.count,
                    isLast: onboarding.isLastStep,
                    onBack: onboarding.tourIndex > 0 ? { onboarding.prevTour() } : nil,
                    onSkip: { onboarding.skipTour() },
                    onNext: { onboarding.nextTour() }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: spotlightRect)
        .onAppear { selectedTab = step?.tab ?? .tracker }
        .onChange(of: onboarding.tourIndex) { _, _ in
            if let tab = onboarding.currentStep?.tab {
                withAnimation(Theme.motion) { selectedTab = tab }
            }
        }
    }
}

/// A dark wash over the whole screen with a transparent hole over the target.
private struct SpotlightScrim: View {
    let rect: CGRect?
    let isCircle: Bool

    var body: some View {
        Canvas { context, size in
            var path = Path(CGRect(origin: .zero, size: size))
            if let rect {
                let padded = rect.insetBy(dx: -10, dy: -10)
                let hole: Path = isCircle
                    ? Path(ellipseIn: squared(padded))
                    : Path(roundedRect: padded, cornerRadius: 18, style: .continuous)
                path.addPath(hole)
            }
            context.fill(path, with: .color(.black.opacity(0.74)), style: FillStyle(eoFill: true))
        }
        .contentShape(Rectangle())   // absorb taps so the app underneath isn't touched
    }

    private func squared(_ r: CGRect) -> CGRect {
        let side = max(r.width, r.height)
        return CGRect(x: r.midX - side / 2, y: r.midY - side / 2, width: side, height: side)
    }
}

/// A glowing amber outline around the spotlit element.
private struct SpotlightRing: View {
    let rect: CGRect
    let isCircle: Bool

    var body: some View {
        let padded = rect.insetBy(dx: -10, dy: -10)
        Group {
            if isCircle {
                let side = max(padded.width, padded.height)
                Circle()
                    .strokeBorder(Theme.primary, lineWidth: 2.5)
                    .frame(width: side, height: side)
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.primary, lineWidth: 2.5)
                    .frame(width: padded.width, height: padded.height)
            }
        }
        .position(x: padded.midX, y: padded.midY)
        .shadow(color: Theme.primary.opacity(0.6), radius: 8)
        .allowsHitTesting(false)
    }
}

private struct TourTipCard: View {
    let step: TourStep
    let index: Int
    let total: Int
    let isLast: Bool
    var onBack: (() -> Void)?
    let onSkip: () -> Void
    let onNext: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Step \(index + 1) of \(total)")
                .font(Theme.font(.caption, .bold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.primary)
            // Very large text scrolls, so that the buttons stay on the screen.
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(onAppear: true)
                    .id(step.id)
            }

            HStack(spacing: 16) {
                if let onBack {
                    Button("Back", action: onBack)
                        .foregroundStyle(Theme.subtle)
                }
                Button("Skip", action: onSkip)
                    .foregroundStyle(Theme.subtle)
                Spacer()
                Button(action: onNext) {
                    Text(isLast ? "Finish" : "Next")
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.onFill)
                        .padding(.horizontal, 24)
                        .frame(height: 44)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(PressableStyle())
            }
            .font(Theme.font(.subheadline, .semibold))
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.25), radius: 20, y: 8)
        )
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(step.title)
                .font(Theme.font(.title3, .bold))
                .foregroundStyle(Theme.text)
            Text(step.message)
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.subtle)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
