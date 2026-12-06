//
//  AnnouncementView.swift
//  salattracker
//
//  A one-time, server-controlled announcement popup. The app fetches
//  /announcement on launch and when returning to the foreground; if there's an
//  announcement whose id this device hasn't seen yet, a centered card is shown
//  once (the id is persisted the moment it appears). The main button opens the
//  optional link, or just closes. If the request fails, nothing is shown.
//

import Combine
import SwiftUI

@MainActor
final class AnnouncementManager: ObservableObject {
    /// The announcement that should be shown right now (nil = nothing to show).
    @Published var pending: APIClient.Announcement?

    private let api = APIClient()
    private enum Keys { static let seen = "seenAnnouncementIDs" }

    /// IDs already shown on this device, so each announcement appears only once.
    private var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Keys.seen) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Keys.seen) }
    }

    /// Fetch the current announcement. On any failure, leave things as they are
    /// and show nothing new.
    func refresh() async {
        guard let ann = try? await api.announcement() else { return }
        guard let id = ann.id, !id.isEmpty else {
            pending = nil           // no announcement configured
            return
        }
        guard !seen.contains(id) else { return }   // already shown here
        pending = ann
    }

    /// Record that an announcement has been shown (called the moment the card
    /// appears, so it never shows again even if dismissed by force-quit).
    func markSeen(_ id: String) {
        var ids = seen
        ids.insert(id)
        seen = ids
    }

    func dismiss() {
        pending = nil
    }
}

/// The centered announcement card: logo, title, message, a main button, and an
/// X to close. Matches the app's look (El Messiri, light & dark).
struct AnnouncementPopup: View {
    @ObservedObject var manager: AnnouncementManager
    let announcement: APIClient.Announcement
    @Environment(\.openURL) private var openURL

    private var buttonTitle: String {
        if let t = announcement.buttonText, !t.trimmingCharacters(in: .whitespaces).isEmpty {
            return t
        }
        return hasLink ? "Learn More" : "Got it"
    }

    private var hasLink: Bool {
        guard let link = announcement.link else { return false }
        return !link.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        ZStack {
            // Dim scrim; absorbs taps so the app underneath isn't interactive.
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { }

            card
                .padding(.horizontal, 32)
        }
        .onAppear {
            if let id = announcement.id { manager.markSeen(id) }
        }
    }

    private var card: some View {
        VStack(spacing: 18) {
            Image("LogoCard")
                .resizable()
                .scaledToFill()
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Theme.shadow.opacity(0.25), radius: 10, y: 4)
                .padding(.top, 4)

            if let title = announcement.title, !title.isEmpty {
                Text(title)
                    .font(Theme.font(.title2, .bold))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
            }

            if let message = announcement.message, !message.isEmpty {
                Text(message)
                    .font(Theme.font(.body))
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: primaryAction) {
                Text(buttonTitle)
                    .font(Theme.font(.headline))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 2)
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.3), radius: 28, y: 10)
        )
        .overlay(alignment: .topTrailing) {
            Button { manager.dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.subtle)
                    .frame(width: 30, height: 30)
                    .background(Theme.subtle.opacity(0.14), in: Circle())
            }
            .buttonStyle(PressableStyle())
            .padding(12)
        }
    }

    private func primaryAction() {
        if hasLink, let link = announcement.link,
           let url = URL(string: link.trimmingCharacters(in: .whitespaces)) {
            openURL(url)
        }
        manager.dismiss()
    }
}
