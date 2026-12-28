//
//  AppUpdateGate.swift
//  salattracker
//
//  A server-driven update gate. On launch and when returning to the foreground
//  the app fetches /app-config. If this build is older than `minVersion`, a
//  full-screen blocking "Update required" screen is shown; if it's older than
//  `latestVersion` (but still allowed), a dismissible "Update available" banner
//  is shown once per version. If the request fails, the user is never blocked.
//

import Combine
import SwiftUI
import UIKit

/// Dotted-numeric version comparison (e.g. "1.3" vs "1.10").
enum AppVersion {
    /// This build's marketing version (CFBundleShortVersionString), e.g. "1.3".
    static var current: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    /// True if `a` is strictly older than `b`.
    static func isOlder(_ a: String, than b: String) -> Bool { compare(a, b) < 0 }

    /// -1 if a < b, 0 if equal, 1 if a > b. Missing components count as 0.
    static func compare(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }
}

@MainActor
final class AppUpdateManager: ObservableObject {
    /// This build is below the server's minimum — block the whole app.
    @Published private(set) var mustUpdate = false
    /// A newer version exists (but this build is still allowed) and the banner
    /// for that version hasn't been dismissed yet.
    @Published var showBanner = false

    private(set) var updateURL = URL(string: "https://apps.apple.com/app/id6792150403")!
    /// The latest version advertised by the server (used to key banner dismissal).
    private var latestVersion = ""

    private let api = APIClient()
    private enum Keys { static let dismissedBanner = "dismissedUpdateBannerVersion" }

    /// Fetch the gate config and update state. On any failure, leave the user
    /// unblocked (fail open).
    func refresh() async {
        guard let config = try? await api.appConfig() else { return }
        if let url = URL(string: config.updateUrl) { updateURL = url }

        let current = AppVersion.current
        if AppVersion.isOlder(current, than: config.minVersion) {
            mustUpdate = true
            showBanner = false
            return
        }
        mustUpdate = false
        latestVersion = config.latestVersion

        if AppVersion.isOlder(current, than: config.latestVersion) {
            let dismissed = UserDefaults.standard.string(forKey: Keys.dismissedBanner)
            showBanner = (dismissed != config.latestVersion)
        } else {
            showBanner = false
        }
    }

    /// Dismiss the banner and remember it for this advertised version, so it
    /// only shows once per version.
    func dismissBanner() {
        showBanner = false
        if !latestVersion.isEmpty {
            UserDefaults.standard.set(latestVersion, forKey: Keys.dismissedBanner)
        }
    }

    func openAppStore() {
        UIApplication.shared.open(updateURL)
    }
}

// MARK: - Root wrapper

/// Wraps the app behind the update gate: the blocking screen sits above
/// everything (even login); the banner floats at the top otherwise.
struct AppRootView: View {
    @EnvironmentObject private var updateManager: AppUpdateManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            RootView()

            if updateManager.mustUpdate {
                UpdateRequiredView(manager: updateManager)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .overlay(alignment: .top) {
            if updateManager.showBanner && !updateManager.mustUpdate {
                UpdateBanner(manager: updateManager)
                    .padding(.horizontal, 12)
                    .padColumn()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: updateManager.mustUpdate)
        .animation(Theme.motion, value: updateManager.showBanner)
        .task { await updateManager.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await updateManager.refresh() } }
        }
    }
}

// MARK: - Blocking "Update required" screen

private struct UpdateRequiredView: View {
    @ObservedObject var manager: AppUpdateManager

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                ZStack {
                    Circle().fill(Theme.primary.opacity(0.15)).frame(width: 118, height: 118)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(Theme.primary)
                }
                VStack(spacing: 12) {
                    Text("Update Required")
                        .font(Theme.font(.largeTitle, .bold))
                        .foregroundStyle(Theme.text)
                    Text("A new version of SmartSalat is available. Please update to keep using the app.")
                        .font(Theme.font(.body))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.subtle)
                        .padding(.horizontal, 12)
                }
                Spacer()
                Button { manager.openAppStore() } label: {
                    Text("Update")
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.onFill)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressableStyle())
            }
            .padding(28)
            .padColumn()
        }
        // Absorb all touches so nothing underneath is interactive.
        .contentShape(Rectangle())
    }
}

// MARK: - Dismissible "Update available" banner

private struct UpdateBanner: View {
    @ObservedObject var manager: AppUpdateManager

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.primary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available")
                    .font(Theme.font(.subheadline, .bold))
                    .foregroundStyle(Theme.text)
                Text("A new version of SmartSalat is available.")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            Button { manager.openAppStore() } label: {
                Text("Update")
                    .font(Theme.font(.subheadline, .bold))
                    .foregroundStyle(Theme.onFill)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Theme.primary, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            Button { manager.dismissBanner() } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.subtle)
                    .frame(width: 30, height: 30)
                    .background(Theme.subtle.opacity(0.12), in: Circle())
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.2), radius: 14, y: 5)
        )
    }
}
