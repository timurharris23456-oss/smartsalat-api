//
//  FriendPrivacy.swift
//  salattracker
//
//  The friend-privacy setting and its shared chooser UI. "Full" lets friends
//  see today's prayers, the profile calendar, and nudge you; "Streak only"
//  shows friends nothing but your name, photo and streak. Enforced on the backend —
//  this is just how the user picks it and how the app explains it.
//

import SwiftUI

enum FriendPrivacy: String, CaseIterable, Identifiable, Codable {
    case full
    case streakOnly = "streak_only"

    var id: String { rawValue }

    /// What the setting is called, in Settings and in the tutorial.
    static let title = "What friends see"

    var label: String {
        switch self {
        case .full: "Full"
        case .streakOnly: "Streak only"
        }
    }

    /// For the prompt. Like `detail`, it has to match what the server
    /// gives friends.
    var caption: String {
        switch self {
        case .full: "Friends see your daily prayers, streak and profile calendar, and can nudge you."
        case .streakOnly: "Friends see only your name, photo and streak. No prayers, calendar or nudges."
        }
    }

    /// In Settings and in the tutorial, above a picture of my row. It has to match what the server gives
    /// friends (`/friends`, `/friends/calendar` and `/nudge`), which always includes my
    /// name and photo.
    var detail: String {
        switch self {
        case .full: "Your streak, prayers and calendar. They can also nudge you."
        case .streakOnly: "Only your name, photo and streak. No prayers, calendar or nudges."
        }
    }

    /// Map a backend string to a mode. Nil, from a server that says nothing, is Full.
    static func from(_ raw: String?) -> FriendPrivacy {
        FriendPrivacy(rawValue: raw ?? "full") ?? .full
    }
}

/// A two-option chooser with no default pre-selected, for the prompt below. Calls `onContinue` with the picked mode once the user confirms.
struct FriendPrivacyChoiceView: View {
    var showsHeader: Bool = true
    let onContinue: (FriendPrivacy) -> Void

    @State private var selection: FriendPrivacy?

    var body: some View {
        VStack(spacing: 22) {
            if showsHeader {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Theme.primary.opacity(0.15)).frame(width: 100, height: 100)
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(Theme.primary)
                    }
                    Text(FriendPrivacy.title)
                        .multilineTextAlignment(.center)
                        .font(Theme.font(.largeTitle, .bold))
                        .foregroundStyle(Theme.text)
                    Text("Choose what your friends can see on SalatStreaks.")
                        .font(Theme.font(.body))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.subtle)
                        .padding(.horizontal, 12)
                }
            }

            VStack(spacing: 12) {
                card(.full)
                card(.streakOnly)
            }

            Button {
                if let selection { onContinue(selection) }
            } label: {
                Text("Continue")
                    .font(Theme.font(.headline))
                    .foregroundStyle(Theme.onFill)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(selection != nil ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.subtle),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .disabled(selection == nil)
        }
    }

    private func card(_ option: FriendPrivacy) -> some View {
        let isSelected = selection == option
        return Button {
            withAnimation(Theme.quickMotion) { selection = option }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.primary : Theme.subtle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(option.label)
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.text)
                    Text(option.caption)
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isSelected ? Theme.primary : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

/// The blocking choice for a new account on a phone that has seen the tutorial, and once
/// for an older account that never chose. It stays until they pick. Until then friends of
/// the new one see only the streak; an older one counts as Full, as it always did.
struct FriendPrivacyPrompt: View {
    @ObservedObject var auth: AuthManager

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 40)
                    FriendPrivacyChoiceView { choice in
                        Task { await auth.setFriendPrivacy(choice) }
                    }
                    Spacer(minLength: 24)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
                .padColumn()
            }
            .defaultScrollAnchor(Pad.isPad ? .center : nil)
        }
        .transition(.opacity)
    }
}
