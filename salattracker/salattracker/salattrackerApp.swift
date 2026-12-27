//
//  salattrackerApp.swift
//  salattracker
//
//  Created by Timur Harris on 7/3/26.
//

import AuthenticationServices
import Combine
import SwiftUI
import UIKit
import UserNotifications

/// Holds the latest APNs device token and hands it to whoever is listening
/// (AuthManager), bridging the UIKit app-delegate callback into the app.
@MainActor
final class PushRegistrar {
    static let shared = PushRegistrar()
    private(set) var token: String?
    var onToken: ((String) -> Void)?

    func deliver(_ token: String) {
        self.token = token
        onToken?(token)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in PushRegistrar.shared.deliver(hex) }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Push isn't available yet (e.g. the capability isn't enabled) — ignore.
    }
}

/// iOS wants its answers on the main thread, or it stops an app that a tapped
/// notification has just started. The async forms of these two answer from another one.
extension AppDelegate: UNUserNotificationCenterDelegate {
    /// With the app open only the streak reminder is shown; iOS keeps the others
    /// quiet, as it always did.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler answer: @escaping (UNNotificationPresentationOptions) -> Void) {
            let isReminder = notification.request.identifier == StreakReminder.id
            DispatchQueue.main.async { answer(isReminder ? [.banner, .list, .sound] : []) }
        }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler done: @escaping () -> Void) {
            let isReminder = response.notification.request.identifier == StreakReminder.id
            DispatchQueue.main.async {
                if isReminder { DeepLinkRouter.shared.openPrayers = true }
                done()
            }
        }
}

@main
struct salattrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store: PrayerStore
    @StateObject private var auth: AuthManager
    @StateObject private var onboarding = OnboardingCoordinator()
    @StateObject private var updateManager = AppUpdateManager()
    @StateObject private var announcements = AnnouncementManager()
    @StateObject private var deepLink = DeepLinkRouter.shared

    init() {
        // Move existing settings/token into the shared App Group + Keychain
        // before anything reads them.
        SharedMigration.runIfNeeded()
        SharedMigration.forgetAppearanceSetting()
        #if DEBUG
        // `-ASK_PRIVACY 1` forgets that the policy was accepted, to see that page again.
        if UserDefaults.standard.bool(forKey: "ASK_PRIVACY") {
            UserDefaults.standard.removeObject(forKey: PrivacyPolicy.acceptedKey)
        }
        #endif
        let store = PrayerStore()
        _store = StateObject(wrappedValue: store)
        _auth = StateObject(wrappedValue: AuthManager(store: store))
        // El Messiri for UIKit-drawn navigation-bar titles (sheet titles).
        MainActor.assumeIsolated { Theme.configureNavigationBarFonts() }
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                .environmentObject(store)
                .environmentObject(auth)
                .environmentObject(onboarding)
                .environmentObject(updateManager)
                .environmentObject(announcements)
                .environmentObject(deepLink)
                // App-wide default: any text without an explicit font uses El Messiri.
                .font(Theme.font(.body))
                .onOpenURL { deepLink.handle($0) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // Pick up any prayers marked from the widget while away.
                        store.adoptSharedRecords()
                        WidgetReloader.reload()
                        Task {
                            await auth.checkAppleID()
                            await auth.sendAcceptedPolicy()
                            await auth.sendTimeZone()
                        }
                    }
                }
                // iOS may say so only after the app is in front again.
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
                    .receive(on: RunLoop.main)) { _ in
                        Task { await auth.sendTimeZone() }
                    }
                .onReceive(NotificationCenter.default.publisher(
                    for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)
                    .receive(on: RunLoop.main)) { _ in
                        Task { await auth.checkAppleID(wasTold: true) }
                    }
        }
    }

    /// The real app root, or — in DEBUG only, when launched with `-SKY_PREVIEW 1`,
    /// `-QIBLA_PREVIEW 1`, `-STREAKS_PREVIEW A` or `-HISTORY_PREVIEW design` — a preview harness that needs no sign-in.
    @ViewBuilder
    private var rootContent: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SKY_PREVIEW") {
            SkyPreviewHarness()
        } else if UserDefaults.standard.bool(forKey: "QIBLA_PREVIEW") {
            QiblaPreviewHarness()
        } else if let screen = UserDefaults.standard.string(forKey: "STREAKS_PREVIEW") {
            StreaksPreviewHarness(screen: screen)
        } else if let screen = UserDefaults.standard.string(forKey: "HISTORY_PREVIEW") {
            HistoryPreviewHarness(screen: screen)
        } else {
            AppRootView()
        }
        #else
        AppRootView()
        #endif
    }
}

/// The welcome and login screens until there is an account, then the app. The first
/// screen links the privacy policy, and continuing from it agrees to it; someone
/// already logged in is shown a newer policy before going on.
struct RootView: View {
    @EnvironmentObject private var auth: AuthManager
    @AppStorage(PrivacyPolicy.acceptedKey) private var acceptedPrivacyVersion = 0

    var body: some View {
        ZStack {
            if !auth.isSignedIn {
                LoginView().transition(.opacity)
            } else if acceptedPrivacyVersion < PrivacyPolicy.currentVersion {
                PrivacyAcceptView {
                    withAnimation { acceptedPrivacyVersion = PrivacyPolicy.currentVersion }
                    Task { await auth.sendAcceptedPolicy() }
                }
                .transition(.opacity)
            } else {
                ContentView().transition(.opacity)
            }
        }
        // One sky fades into the other on logging in and out.
        .animation(.easeInOut(duration: 0.6), value: auth.isSignedIn)
    }
}
