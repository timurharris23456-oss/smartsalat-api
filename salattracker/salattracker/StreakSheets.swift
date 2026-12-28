//
//  StreakSheets.swift
//  salattracker
//
//  The sheets over the SalatStreaks page: my friends and requests (with my code and a
//  field for someone else's), and all eight ranks. A person's own sheet is in
//  FriendSheet.swift.
//

import SwiftUI
import UIKit

// MARK: - The sheet itself

/// High, with the page's title still in sight above it. (iOS 26 lets such a sheet float
/// a little inside the edges of the screen, and measures it without that room.)
private struct TallSheet: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        let below: CGFloat = if #available(iOS 26, *) { 21 } else { 34 }
        return max(320, context.maxDetentValue - below)
    }
}

private struct StreakSheet: ViewModifier {
    let look: StreakLook
    let padHeight: CGFloat

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(...SkyTone.largestType)
            .presentationDetents([.custom(TallSheet.self)])
            .padSheet(height: padHeight)
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(corner)
            .presentationBackground {
                look.sheet.overlay(alignment: .top) {
                    Capsule().fill(.white.opacity(0.32)).frame(width: 40, height: 5).padding(.top, 10.5)
                }
                .ignoresSafeArea()
            }
    }

    /// iOS 26 follows the corners of the screen.
    private var corner: CGFloat? { if #available(iOS 26, *) { nil } else { 34 } }
}

extension View {
    /// A sheet in the page's colours. `padHeight` is how high it is on an iPad.
    func streakSheet(_ look: StreakLook, padHeight: CGFloat) -> some View {
        modifier(StreakSheet(look: look, padHeight: padHeight))
    }
}

private extension View {
    /// What scrolls up under a sheet's title fades away instead of being cut off.
    func fadesUnderTitle() -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                Color.black
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

struct SheetTitle: View {
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Text(title)
                .font(Theme.exactFont(size: 30, .semibold))
                .foregroundStyle(.white)
                .capCentered(30)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            CloseButton { dismiss() }
        }
        .padding(.horizontal, 22.5)
        .padding(.top, 31)
        .padding(.bottom, 3)
    }
}

struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { RoundSymbol(name: "xmark") }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Close")
    }
}

// MARK: - Leaving a friend

/// What is about to be done with whom, waiting for a yes.
struct Parting: Identifiable, Equatable {
    let friend: StreakEntry
    let farewell: StreaksModel.Farewell
    var id: String { "\(friend.id) \(farewell)" }
}

/// Remove, report and block, for the menus of a friend.
struct PartingButtons: View {
    let friend: StreakEntry
    let onChoose: (Parting) -> Void

    var body: some View {
        Button(role: .destructive) { onChoose(Parting(friend: friend, farewell: .remove)) } label: {
            Label("Remove Friend", systemImage: "person.badge.minus")
        }
        Button(role: .destructive) { onChoose(Parting(friend: friend, farewell: .report)) } label: {
            Label("Report Photo", systemImage: "flag")
        }
        Button(role: .destructive) { onChoose(Parting(friend: friend, farewell: .block)) } label: {
            Label("Block", systemImage: "hand.raised")
        }
    }
}

extension View {
    /// Asks before anything is done.
    func confirms(_ parting: Binding<Parting?>, _ model: StreaksModel, then: @escaping () -> Void = {}) -> some View {
        alert(
            parting.wrappedValue?.title ?? "",
            isPresented: Binding(get: { parting.wrappedValue != nil }, set: { if !$0 { parting.wrappedValue = nil } }),
            presenting: parting.wrappedValue
        ) { chosen in
            Button(chosen.button, role: .destructive) {
                Task { await model.part(from: chosen.friend.id, chosen.farewell) }
                then()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.message) }
    }
}

private extension Parting {
    var title: String {
        switch farewell {
        case .remove: "Remove this friend?"
        case .report: "Report this profile photo?"
        case .block: "Block \(friend.name)?"
        }
    }

    var button: String {
        switch farewell {
        case .remove: "Remove \(friend.name)"
        case .report: "Report & Remove"
        case .block: "Block"
        }
    }

    var message: String {
        switch farewell {
        case .remove: "You'll both be removed from each other's friends list. You can add them again later with their code."
        case .report: "We'll review this photo and remove this person from your friends. You can add them again later."
        case .block: "They'll be removed from your friends, and you won't see new requests from them on this \(Pad.device). Adding them by their code unblocks them."
        }
    }
}

/// Something that didn't work, for a few seconds.
struct ProblemNote: View {
    @ObservedObject var model: StreaksModel

    var body: some View {
        ZStack {
            if let problem = model.problem {
                Text(problem)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(Color(hex: 0x3A2A26), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.14)))
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .transition(.opacity)
                    .onTapGesture { model.problem = nil }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.problem)
        .task(id: model.problem) {
            guard let problem = model.problem else { return }
            AccessibilityNotification.Announcement(problem).post()
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { model.problem = nil }
        }
    }
}

// MARK: - Friends

struct FriendsSheet: View {
    @ObservedObject var model: StreaksModel
    let code: String?
    let look: StreakLook

    @State private var parting: Parting?
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Friends")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.requests.isEmpty {
                        heading(model.requests.count == 1 ? "New request" : "New requests")
                        VStack(spacing: 8) {
                            ForEach(model.requests) { request in
                                RequestCard(request: request, hasGoldEdge: false,
                                            onAccept: { Task { await model.answer(request, accept: true) } },
                                            onDecline: { Task { await model.answer(request, accept: false) } })
                                    .transition(.opacity)
                            }
                        }
                    }
                    heading("Your friend code")
                    codeCard
                    heading("Have a friend’s code?")
                    AddByCode(model: model)
                    if !model.friends.isEmpty {
                        heading("Your friends")
                        friends
                    }
                }
                .animation(Theme.motion, value: model.requests)
                .animation(Theme.motion, value: model.friends.map(\.id))
                .padding(.horizontal, 18.5)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .fadesUnderTitle()
        }
        .overlay(alignment: .bottom) { ProblemNote(model: model) }
        .confirms($parting, model)
        .streakSheet(look, padHeight: 720)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5 * type, weight: .semibold))
            .foregroundStyle(StreakTone.subtle)
            .padding(.leading, 5)
            .padding(.top, 18)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private var codeCard: some View {
        VStack(spacing: 11) {
            FriendCodeText(code: code, size: 39)
            FriendCodeButtons(code: code, wideHeight: 45)
        }
        .padding(.horizontal, 13)
        .padding(.top, 17)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(StreakCardBackground())
    }

    private var friends: some View {
        LazyVStack(spacing: 0) {
            ForEach(model.friends) { friend in
                HStack(spacing: 11) {
                    StreakAvatar(id: friend.id, name: friend.name, photo: friend.avatar, size: 40)
                    Text(friend.name)
                        .font(.system(size: 16.5 * type, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        PartingButtons(friend: friend) { parting = $0 }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(StreakTone.subtle)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("More for \(friend.name)")
                }
                .padding(.leading, 12)
                .padding(.trailing, 3)
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    if friend.id != model.friends.last?.id {
                        Rectangle().fill(.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 12)
                    }
                }
                .transition(.opacity)
            }
        }
        .background(StreakCardBackground())
    }
}

/// The field for a friend's code.
private struct AddByCode: View {
    @ObservedObject var model: StreaksModel

    private enum Answer: Equatable { case sent, problem(String) }

    @State private var code = ""
    @State private var answer: Answer?
    @State private var isWorking = false
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                field
                Button(action: send) {
                    ZStack {
                        Text("Add").opacity(isWorking ? 0 : 1)
                        if isWorking { ProgressView().tint(StreakTone.onGold) }
                    }
                }
                .buttonStyle(StreakButtonStyle(width: 79, height: 50, size: 16, corner: 20))
                .disabled(isWorking)
            }
            if let answer {
                Text(words(answer))
                    .font(.system(size: 13.5 * type, weight: .semibold))
                    .foregroundStyle(answer == .sent ? StreakTone.good : AuthTone.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 5)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: answer)
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("Friend's 6-digit code", text: $code,
                      prompt: Text("6-digit code").foregroundStyle(.white.opacity(0.48)))
                .font(.system(size: 16 * type, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .keyboardType(.numberPad)
                .tint(StreakTone.goldText)
                .focused($isFocused)
                .onChange(of: code) { _, new in
                    let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(6))
                    if digits != new { code = digits }
                    if !digits.isEmpty { answer = nil }
                }
            if code.isEmpty {
                Button("Paste", action: paste)
                    .font(.system(size: 14 * type, weight: .bold))
                    .foregroundStyle(StreakTone.goldText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 50)
        .background(StreakCardBackground())
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }

    private func words(_ answer: Answer) -> String {
        switch answer {
        case .sent: "Request sent. They'll need to accept it."
        case .problem(let text): text
        }
    }

    private func paste() {
        let digits = (UIPasteboard.general.string ?? "").filter { ("0"..."9").contains($0) }
        if digits.count >= 6 {
            code = String(digits.prefix(6))
        } else {
            answer = .problem("No code copied")
        }
    }

    private func send() {
        guard code.count == 6 else {
            answer = .problem("Type all 6 digits of your friend's code.")
            isFocused = true
            return
        }
        isWorking = true
        answer = nil
        Task {
            let problem = await model.add(code: code)
            isWorking = false
            if let problem {
                answer = .problem(problem)
                AccessibilityNotification.Announcement(problem).post()
            } else {
                code = ""
                isFocused = false
                answer = .sent
                AccessibilityNotification.Announcement(words(.sent)).post()
            }
        }
    }
}

// MARK: - Ranks

struct RanksSheet: View {
    let mine: MyStreak
    let look: StreakLook

    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Ranks")
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(StreakRank.allCases) { row($0) }
                    Text("Your rank goes with your streak.\nMiss a full day and you start over.")
                        .font(.system(size: 13 * type, weight: .medium))
                        .foregroundStyle(StreakTone.subtle)
                        .multilineTextAlignment(.center)
                        .padding(.top, 7)
                }
                .padding(.horizontal, 18.5)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .fadesUnderTitle()
        }
        .streakSheet(look, padHeight: 740)
    }

    private func row(_ rank: StreakRank) -> some View {
        let isMine = rank == mine.rank
        return HStack(spacing: 0) {
            Group {
                if let badge = RankPicture(badge: rank, size: 52) { badge } else { RankPicture(flame: rank, size: 50) }
            }
            .frame(width: 68)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(rank.name)
                    .font(.system(size: 16.5 * type, weight: .bold))
                    .foregroundStyle(.white)
                Text(rank == .starter ? "Where everyone starts" : StreakWords.days(rank.days))
                    .font(.system(size: 13.5 * type, weight: .medium))
                    .foregroundStyle(StreakTone.subtle)
                    .lineLimit(type > 1.3 ? 2 : 1)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.leading, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            if rank != .starter { RankPicture(flame: rank, size: 39) }
            state(rank)
                .font(.system(size: 14 * type, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 71 * min(type, 1.2), alignment: .trailing)
                .padding(.trailing, 14.5)
        }
        .frame(minHeight: 66 * max(1, 0.4 + 0.6 * type))
        .background(StreakCardBackground(isMine: isMine, isQuiet: true))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(rank))
    }

    @ViewBuilder
    private func state(_ rank: StreakRank) -> some View {
        if rank == mine.rank {
            Text("You").foregroundStyle(Color(hex: 0xF4D28C))
        } else if rank < mine.rank {
            Tick(size: 14, line: 2.4).foregroundStyle(StreakTone.good)
        } else {
            Text("\(StreakWords.number(mine.daysLeft(to: rank))) left").foregroundStyle(StreakTone.subtle)
        }
    }

    private func spoken(_ rank: StreakRank) -> String {
        let name = rank == .starter ? "Starter" : "\(rank.name), \(StreakWords.days(rank.days))"
        if rank == mine.rank { return "\(name), your rank" }
        return rank < mine.rank ? "\(name), reached" : "\(name), \(StreakWords.days(mine.daysLeft(to: rank))) left"
    }
}
