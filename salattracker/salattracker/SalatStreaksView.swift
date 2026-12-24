//
//  SalatStreaksView.swift
//  salattracker
//

import Combine
import SwiftUI
import UIKit

struct SalatStreaksView: View {
    @ObservedObject var store: PrayerStore
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var deepLink: DeepLinkRouter

    @State private var friends: [StreakEntry] = []
    @State private var requests: [FriendRequest] = []
    @State private var showAddFriend = false
    @State private var loadState: LoadState = .loading
    @State private var reportTarget: StreakEntry?
    @State private var removeTarget: StreakEntry?
    @State private var profileEntry: StreakEntry?
    @State private var now = Date()

    /// Keeps the current-prayer gate for the Nudge button fresh as windows change.
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private enum LoadState { case loading, loaded, failed }

    /// The prayer friends can be nudged for right now (nil outside any window).
    private var currentPrayer: Prayer? { store.currentPrayer(at: now) }

    private var youEntry: StreakEntry {
        let today = store.record(for: Date())
        return StreakEntry(id: "you", name: "You", streak: store.streak,
                           completedToday: today.fard, isYou: true,
                           avatar: auth.avatarData)
    }

    /// You + friends, ordered as a leaderboard (streak desc, tie-breaks, then
    /// hidden-streak friends last). Recomputes whenever streaks or friends change.
    private var leaderboard: [RankedEntry] {
        Leaderboard.ranked([youEntry] + friends)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                if friends.isEmpty {
                    switch loadState {
                    case .loading: loadingView
                    case .failed:  failedView
                    case .loaded:  emptyState
                    }
                }

                ForEach(leaderboard) { row in
                    let entry = row.entry
                    if entry.isYou {
                        StreakRow(rank: row.rank, entry: entry,
                                  onOpen: { profileEntry = entry })
                    } else {
                        StreakRow(rank: row.rank, entry: entry,
                                  currentPrayer: currentPrayer,
                                  onReport: { reportTarget = entry },
                                  onRemove: { removeTarget = entry },
                                  onNudge: { prayer in nudge(entry, prayer) },
                                  // Streak-only friends can't be opened (no calendar).
                                  onOpen: entry.isStreakOnly ? nil : { profileEntry = entry })
                    }
                }
            }
            .padding()
            .padding(.bottom, 12)
        }
        .task { await load() }
        .refreshable { await load() }
        .onReceive(clock) { now = $0 }
        // Open the add-friend sheet when a widget's deep link asks for it.
        .onAppear { if deepLink.openAddFriend { showAddFriend = true; deepLink.openAddFriend = false } }
        .onChange(of: deepLink.openAddFriend) { _, open in
            if open { showAddFriend = true; deepLink.openAddFriend = false }
        }
        .sheet(isPresented: $showAddFriend) {
            AddFriendSheet(onChanged: { Task { await load() } })
        }
        .sheet(item: $profileEntry) { entry in
            ProfileCalendarView(entry: entry)
        }
        .confirmationDialog(
            "Report this profile photo?",
            isPresented: Binding(get: { reportTarget != nil },
                                 set: { if !$0 { reportTarget = nil } }),
            titleVisibility: .visible, presenting: reportTarget
        ) { entry in
            Button("Report & Remove", role: .destructive) { report(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("We'll review this photo and remove this person from your friends. You can add them again later.")
        }
        .confirmationDialog(
            "Remove this friend?",
            isPresented: Binding(get: { removeTarget != nil },
                                 set: { if !$0 { removeTarget = nil } }),
            titleVisibility: .visible, presenting: removeTarget
        ) { entry in
            Button("Remove \(entry.name)", role: .destructive) { remove(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You'll both be removed from each other's friends list.")
        }
    }

    private func report(_ entry: StreakEntry) {
        Task {
            try? await auth.reportFriend(entry.id, reason: "Reported from leaderboard")
            try? await auth.removeFriend(entry.id)
            await load()
        }
    }

    private func remove(_ entry: StreakEntry) {
        Task {
            try? await auth.removeFriend(entry.id)
            await load()
        }
    }

    private func nudge(_ entry: StreakEntry, _ prayer: Prayer) {
        // Optimistically mark it nudged so the button updates right away.
        if let i = friends.firstIndex(where: { $0.id == entry.id }) {
            friends[i].nudgedToday.insert(prayer)
        }
        Task {
            try? await auth.nudge(username: entry.id, prayer: prayer.rawValue)
            await load()
        }
    }

    /// Load friends (and requests), retrying a few times so a cold server start
    /// doesn't leave the list looking empty. The spinner only shows when there's
    /// nothing on screen yet, so pull-to-refresh stays quiet.
    private func load() async {
        if friends.isEmpty { loadState = .loading }
        for attempt in 0..<4 {
            if Task.isCancelled { return }
            do {
                let loaded = try await auth.friends()
                friends = loaded
                requests = (try? await auth.friendRequests()) ?? []
                loadState = .loaded
                publishLeaderboardSnapshot()
                return
            } catch {
                if attempt == 3 {
                    // Only surface an error when there's nothing already on screen.
                    if friends.isEmpty { loadState = .failed }
                    return
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    /// Write a snapshot of you + friends (with small cached photos) to the
    /// shared store so the SalatStreaks widget can render the leaderboard, then
    /// refresh the widget timelines.
    private func publishLeaderboardSnapshot() {
        let me = youEntry
        var entries: [LeaderEntry] = [
            LeaderEntry(id: me.id, name: me.name, streak: me.streak,
                        completedCount: me.completedToday.count, isYou: true,
                        avatarFile: SharedStore.cacheAvatar(Self.thumbnailJPEG(auth.avatarData), for: me.id))
        ]
        for friend in friends {
            entries.append(LeaderEntry(
                id: friend.id, name: friend.name, streak: friend.streak,
                completedCount: friend.completedToday.count, isYou: false,
                avatarFile: SharedStore.cacheAvatar(Self.thumbnailJPEG(friend.avatar), for: friend.id)))
        }
        SharedStore.saveLeaderboard(entries)
        WidgetReloader.reload()
    }

    /// Downscale a profile photo to a small thumbnail so the widget stays well
    /// under its memory limit. Returns nil for a missing photo (widget falls
    /// back to initials).
    private static func thumbnailJPEG(_ data: Data?, maxPixel: CGFloat = 180) -> Data? {
        guard let data, let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxPixel ? maxPixel / longest : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("Loading your friends…")
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.subtle)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var failedView: some View {
        VStack(spacing: 10) {
            Text("Couldn't load your friends.")
                .font(Theme.font(.subheadline, .medium))
                .foregroundStyle(Theme.subtle)
            Button {
                Task { await load() }
            } label: {
                Text("Try Again")
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(Theme.primary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    // MARK: - Pieces

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Streak with your friends")
                    .font(Theme.font(.caption, .semibold))
                    .foregroundStyle(Theme.primary)
                Text("SalatStreaks")
                    .font(Theme.titleFont)
                    .foregroundStyle(Theme.text)
            }
            Spacer()
            addFriendButton
                .tourAnchor(.addFriend)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var addFriendButton: some View {
        Button {
            showAddFriend = true
        } label: {
            Image(systemName: "person.badge.plus.fill")
                .font(.title3)
                .foregroundStyle(Theme.primary)
                .frame(width: 42, height: 42)
                .background(Theme.surface, in: Circle())
                .shadow(color: Theme.shadow.opacity(0.15), radius: 6, y: 3)
                .overlay(alignment: .bottomLeading) {
                    if !requests.isEmpty {
                        Text("\(requests.count)")
                            .font(Theme.font(.caption2, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(Capsule().fill(.red))
                            .offset(x: -4, y: 4)
                    }
                }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer()
                Image(systemName: "arrow.up")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.primary)
                    .padding(.trailing, 22)
            }
            Text("No friends are currently added, add friends here")
                .font(Theme.font(.subheadline, .medium))
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .padding(.top, 2)
        .padding(.bottom, 8)
    }
}

private struct StreakRow: View {
    let rank: Int
    let entry: StreakEntry
    var currentPrayer: Prayer? = nil
    var onReport: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var onNudge: ((Prayer) -> Void)? = nil
    var onOpen: (() -> Void)? = nil

    var body: some View {
        Group {
            if onReport != nil || onRemove != nil {
                rowContent.contextMenu { menu }
            } else {
                rowContent
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpen?() }
    }

    @ViewBuilder private var menu: some View {
        if let onReport {
            Button(role: .destructive, action: onReport) {
                Label("Report Photo", systemImage: "flag")
            }
        }
        if let onRemove {
            Button(role: .destructive, action: onRemove) {
                Label("Remove Friend", systemImage: "person.badge.minus")
            }
        }
    }

    // A friend can be nudged once per prayer, only during that prayer's current
    // time window, and only while they haven't marked it. The state rule lives in
    // StreakEntry.nudgeState (unit-tested); this just renders it.
    @ViewBuilder private var nudgeControl: some View {
        switch entry.nudgeState(current: currentPrayer) {
        case .hidden:
            EmptyView()
        case .nudged:
            Text("Nudged")
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.subtle)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Theme.subtle.opacity(0.12), in: Capsule())
        case .nudge(let prayer):
            Button {
                onNudge?(prayer)
            } label: {
                Text("Nudge")
                    .font(Theme.font(.caption, .bold))
                    .foregroundStyle(Theme.onFill)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            // Leaderboard rank ("1.", "2.", …).
            Text("\(rank).")
                .font(Theme.monoNumber(.subheadline, .bold))
                .foregroundStyle(Theme.subtle)
                .frame(minWidth: 18)

            AvatarView(initials: entry.initials, imageData: entry.avatar, filled: entry.isYou)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(entry.name)
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if entry.isComplete {
                        Image("all5_badge")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 19, height: 19)
                            .clipShape(Circle())
                            .accessibilityLabel("Completed all 5 prayers today")
                    }
                }
                if entry.isStreakOnly {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                        Text("Streak only")
                            .font(Theme.font(.caption2))
                    }
                    .foregroundStyle(Theme.subtle)
                } else {
                    HStack(spacing: 6) {
                        ForEach(Prayer.allCases) { prayer in
                            Circle()
                                .fill(entry.completedToday.contains(prayer) ? Theme.accent : Theme.subtle.opacity(0.25))
                                .frame(width: 8, height: 8)
                        }
                    }
                }
            }

            Spacer()

            nudgeControl

            HStack(spacing: 3) {
                Text("🔥")
                Text("\(entry.streak)")
                    .font(Theme.monoNumber(.title3, .heavy))
                    .foregroundStyle(Theme.text)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(entry.isYou ? Theme.primary.opacity(0.10) : Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.12), radius: 10, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(entry.isYou ? Theme.primary.opacity(0.55) : .clear, lineWidth: 1.5)
        )
    }
}

private struct AddFriendSheet: View {
    @EnvironmentObject private var auth: AuthManager
    @Environment(\.dismiss) private var dismiss
    let onChanged: () -> Void

    @State private var requests: [FriendRequest] = []
    @State private var friends: [StreakEntry] = []
    @State private var friendToRemove: StreakEntry?
    @State private var code = ""
    @State private var infoMessage: String?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if !requests.isEmpty {
                        requestsSection
                    }
                    yourCodeSection
                    addByCodeSection
                    if !friends.isEmpty {
                        yourFriendsSection
                    }
                    Spacer()
                }
                .padding()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
            .confirmationDialog(
                "Remove this friend?",
                isPresented: Binding(get: { friendToRemove != nil },
                                     set: { if !$0 { friendToRemove = nil } }),
                titleVisibility: .visible,
                presenting: friendToRemove
            ) { friend in
                Button("Remove \(friend.name)", role: .destructive) { removeFriend(friend.id) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("You'll both be removed from each other's friends list. You can add them again later with their code.")
            }
        }
    }

    // MARK: - Requests

    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FRIEND REQUESTS")
                .font(Theme.font(.caption, .bold))
                .tracking(1)
                .foregroundStyle(Theme.subtle)

            ForEach(requests) { requester in
                HStack(spacing: 12) {
                    AvatarView(initials: requester.initials)
                    Text(requester.name)
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button {
                        respond(requester.id, accept: false)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.subtle)
                            .frame(width: 36, height: 36)
                            .background(Theme.subtle.opacity(0.12), in: Circle())
                    }
                    Button {
                        respond(requester.id, accept: true)
                    } label: {
                        Text("Accept")
                            .font(Theme.font(.subheadline, .bold))
                            .foregroundStyle(Theme.onFill)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(Theme.accent, in: Capsule())
                    }
                }
                .padding(12)
                .softCard(cornerRadius: 18)
            }
        }
    }

    // MARK: - Your code

    private var yourCodeSection: some View {
        VStack(spacing: 10) {
            Text("YOUR FRIEND CODE")
                .font(Theme.font(.caption, .bold))
                .tracking(1)
                .foregroundStyle(Theme.subtle)
            Text(auth.friendCode ?? "––––––")
                .font(Theme.monoNumber(size: 44, .heavy, rounded: true))
                .monospacedDigit()
                .foregroundStyle(Theme.primary)

            HStack(spacing: 10) {
                copyButton
                shareButton
            }
            .padding(.top, 2)

            Text("Share this code so friends can add you")
                .font(Theme.font(.footnote))
                .foregroundStyle(Theme.subtle)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .softCard()
    }

    private var copyButton: some View {
        Button(action: copyCode) {
            Label(copied ? "Copied" : "Copy",
                  systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(copied ? Theme.accent : Theme.primary)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background((copied ? Theme.accent : Theme.primary).opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(auth.friendCode == nil)
        .animation(Theme.quickMotion, value: copied)
    }

    private var shareButton: some View {
        ShareLink(item: shareText) {
            Label("Share", systemImage: "square.and.arrow.up")
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(Theme.primary.opacity(0.12), in: Capsule())
        }
        .disabled(auth.friendCode == nil)
    }

    private var shareText: String {
        "Add me on SmartSalat so we can keep our prayer streaks going 🔥 My friend code: \(auth.friendCode ?? "") \(AppInfo.appStoreURL)"
    }

    private func copyCode() {
        guard let code = auth.friendCode else { return }
        UIPasteboard.general.string = code
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(Theme.quickMotion) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(Theme.quickMotion) { copied = false }
        }
    }

    private func pasteCode() {
        errorMessage = nil
        infoMessage = nil
        let digits = (UIPasteboard.general.string ?? "").filter(\.isNumber)
        if digits.count >= 6 {
            code = String(digits.prefix(6))
        } else {
            errorMessage = "No code copied"
        }
    }

    // MARK: - Add by code

    private var addByCodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a friend by their code")
                .font(Theme.font(.subheadline, .semibold))
                .foregroundStyle(Theme.text)

            HStack(spacing: 10) {
                Image(systemName: "number")
                    .foregroundStyle(Theme.subtle)
                TextField("6-digit code", text: $code, prompt: .fieldHint("6-digit code"))
                    .keyboardType(.numberPad)
                    .onChange(of: code) { _, new in
                        code = String(new.filter(\.isNumber).prefix(6))
                    }
                Button(action: pasteCode) {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .font(Theme.font(.subheadline, .semibold))
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(PressableStyle())
            }
            .padding()
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if let errorMessage {
                Text(errorMessage).font(Theme.font(.footnote)).foregroundStyle(.red)
            }
            if let infoMessage {
                Text(infoMessage).font(Theme.font(.footnote)).foregroundStyle(Theme.accent)
            }

            Button(action: sendRequest) {
                HStack(spacing: 8) {
                    if isWorking { ProgressView().tint(Theme.onFill) }
                    Text("Send Request").font(Theme.font(.headline))
                }
                .foregroundStyle(Theme.onFill)
                .frame(maxWidth: .infinity)
                .padding()
                .background(code.count == 6 ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.subtle),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(code.count != 6 || isWorking)
        }
    }

    // MARK: - Your friends

    private var yourFriendsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("YOUR FRIENDS")
                .font(Theme.font(.caption, .bold))
                .tracking(1)
                .foregroundStyle(Theme.subtle)

            ForEach(friends) { friend in
                HStack(spacing: 12) {
                    AvatarView(initials: initials(friend.name), imageData: friend.avatar)
                    Text(friend.name)
                        .font(Theme.font(.headline))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button(role: .destructive) {
                        friendToRemove = friend
                    } label: {
                        Image(systemName: "person.badge.minus")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.red)
                            .frame(width: 36, height: 36)
                            .background(Color.red.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel("Remove \(friend.name)")
                }
                .padding(12)
                .softCard(cornerRadius: 18)
            }
        }
    }

    // MARK: - Actions

    private func load() async {
        requests = (try? await auth.friendRequests()) ?? []
        friends = (try? await auth.friends()) ?? []
    }

    private func removeFriend(_ username: String) {
        Task {
            do {
                try await auth.removeFriend(username)
                friends.removeAll { $0.id == username }
                onChanged()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func sendRequest() {
        Task {
            isWorking = true
            errorMessage = nil
            infoMessage = nil
            do {
                try await auth.addFriend(code: code)
                infoMessage = "Request sent — they'll need to accept it."
                code = ""
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func respond(_ username: String, accept: Bool) {
        Task {
            do {
                if accept {
                    try await auth.acceptFriend(username)
                } else {
                    try await auth.declineFriend(username)
                }
                requests.removeAll { $0.id == username }
                onChanged()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}
