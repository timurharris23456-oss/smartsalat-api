//
//  StreakRows.swift
//  salattracker
//
//  The pieces of the friends list: photos, buttons, a row for everyone, and the cards
//  for a request and for my friend code. The sheets use them too.
//

import ImageIO
import SwiftUI
import UIKit

// MARK: - Photo

/// A profile photo, or the first letter of the name on a colour of its own.
struct StreakAvatar: View {
    let id: String
    let name: String
    let photo: Data?
    let size: CGFloat
    var edge = Color.white.opacity(0.22)
    var line: CGFloat = 1.5

    var body: some View {
        Group {
            if let photo, let image = AvatarThumbnails.image(photo, size: size) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: AvatarColors.of(id), startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(edge, lineWidth: line))
        .accessibilityHidden(true)
    }
}

/// Photos at the size they are shown, so that a long list scrolls smoothly.
private enum AvatarThumbnails {
    private static let cache: NSCache<NSData, NSDictionary> = {
        let cache = NSCache<NSData, NSDictionary>()
        cache.countLimit = 160
        return cache
    }()

    static func image(_ data: Data, size: CGFloat) -> UIImage? {
        let pixels = Int(size * 3)
        let key = data as NSData
        let made = cache.object(forKey: key) as? [Int: UIImage] ?? [:]
        if let image = made[pixels] { return image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let source = CGImageSourceCreateWithData(key, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: picture)
        cache.setObject(made.merging([pixels: image]) { $1 } as NSDictionary, forKey: key)
        return image
    }
}

// MARK: - Buttons

/// Gold for the one thing to do, grey for the rest.
struct StreakButtonStyle: ButtonStyle {
    var isGold = true
    /// Nil lets it be as wide as its words need.
    var width: CGFloat? = nil
    var height: CGFloat = 34
    var side: CGFloat = 13
    var size: CGFloat = 13.7
    var corner: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner ?? height / 2, style: corner == nil ? .circular : .continuous)
        configuration.label
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(isGold ? StreakTone.onGold : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, width == nil ? side : 6)
            .frame(maxWidth: width)
            .frame(height: height)
            .background {
                if isGold {
                    shape.fill(StreakTone.gold)
                        .shadow(color: Color(hex: 0xF2A02E).opacity(0.30), radius: 8, y: 3)
                } else {
                    shape.fill(StreakTone.button)
                        .overlay(shape.strokeBorder(.white.opacity(0.10), lineWidth: 1))
                }
            }
            // Room for a finger, without taking any room on the page.
            .padding(.vertical, max(0, (44 - height) / 2))
            .contentShape(Rectangle())
            .padding(.vertical, -max(0, (44 - height) / 2))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.quickMotion, value: configuration.isPressed)
    }
}

/// A round button with a symbol: close, more, decline.
struct RoundSymbol: View {
    let name: String
    var size: CGFloat = 38
    var symbol: CGFloat = 14
    var weight: Font.Weight = .bold

    var body: some View {
        Image(systemName: name)
            .font(.system(size: symbol, weight: weight))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(StreakTone.button, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1))
            .padding(max(0, (44 - size) / 2))
            .contentShape(Circle())
            .padding(-max(0, (44 - size) / 2))
    }
}

struct StreakCardBackground: View {
    var isMine = false
    var hasGoldEdge = false
    var corner: CGFloat = 20
    /// Fainter, for a sheet full of cards.
    var isQuiet = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if isMine {
                shape.fill(Color(hex: 0x221705).opacity(0.55))
                shape.fill(LinearGradient(colors: [Color(hex: 0xC98518).opacity(0.38), Color(hex: 0xB47614).opacity(0.13)],
                                          startPoint: .leading, endPoint: .trailing))
            } else {
                shape.fill(StreakTone.card).opacity(isQuiet ? 0.58 : 1)
            }
            if isMine || hasGoldEdge {
                shape.strokeBorder(StreakTone.goldEdge.opacity(isMine ? 0.95 : 0.75), lineWidth: 1.25)
            } else {
                shape.strokeBorder(StreakTone.edge, lineWidth: 1)
            }
        }
    }
}

// MARK: - A row

struct StreakListRow: View {
    let placed: PlacedEntry
    let moment: PrayerMoment
    var isFriday = false
    /// Mine while the page still shows the one before (`StreakMoment`).
    var shownRank: StreakRank?
    /// The server hasn't said yet who prayed today (`StreaksModel.knowsToday`).
    var isWaiting = false
    let onOpen: () -> Void
    let onMark: (Prayer) -> Void
    let onNudge: (Prayer) -> Void

    /// How large the text is, and with it the row.
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 1

    private var entry: StreakEntry { placed.entry }
    private var rank: StreakRank { shownRank ?? entry.rank }
    private var action: RowAction { RowAction(for: entry, at: moment) }
    /// Five empty circles would say that they haven't prayed.
    var isTodayUnknown: Bool { isWaiting && !entry.isYou && entry.completedToday.isEmpty }

    var body: some View {
        // "Nudge" loses its bell on a small phone, and beside a very high streak or
        // large text only the bell is left. If that is still too wide, the text gets
        // smaller, and the row keeps its height.
        ViewThatFits(in: .horizontal) {
            row(.bellAndWord, textSize)
            row(.word, textSize)
            row(.bell, textSize)
            if textSize > 1.25 { row(.bell, 1.25) }
            if textSize > 1 { row(.bell, 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityActions {
            switch action {
            case .mark(let prayer): Button("Mark \(name(of: prayer))") { onMark(prayer) }
            case .nudge(let prayer): Button("Nudge for \(name(of: prayer))") { onNudge(prayer) }
            case .prayed, .nudged, .none: EmptyView()
            }
        }
    }

    /// What there is room for in the button.
    private enum ButtonRoom { case bellAndWord, word, bell }

    /// All of the row opens the person; the button sits on top of it.
    private func row(_ room: ButtonRoom, _ type: CGFloat) -> some View {
        Button(action: onOpen) {
            content(room, type).contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .overlay(alignment: .trailing) {
            trailing(room, type, isReal: true).padding(.trailing, 11)
        }
    }

    private let nameGap: CGFloat = 10

    /// What the name and its badge ask for, so a short name leaves room for "Nudge".
    private func nameWidth(_ type: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 16.5 * type, weight: .bold)
        let name = (entry.name as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        let badge = rank.badge == nil ? 0 : 7 + 23 * min(type, 1.3)
        return min(96 * max(1, type), max(88, nameGap + name + badge))
    }

    private func content(_ room: ButtonRoom, _ type: CGFloat) -> some View {
        let nameWidth = nameWidth(type)
        return HStack(spacing: 0) {
            Text("\(placed.place).")
                .font(.system(size: 15 * min(type, 1.25), weight: .bold).monospacedDigit())
                .foregroundStyle(entry.isYou ? StreakTone.goldText : .white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 28, alignment: .leading)
                .padding(.trailing, 2.5)
            StreakAvatar(id: entry.id, name: entry.name, photo: entry.avatar, size: 44)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(entry.name)
                        .font(.system(size: 16.5 * type, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let badge = RankPicture(badge: rank, size: 23 * min(type, 1.3)) { badge }
                }
                .frame(height: 20 * type)
                if entry.isStreakOnly {
                    Label("Streak only", systemImage: "lock.fill")
                        .labelStyle(TightLabel())
                        .font(.system(size: 11 * type, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(height: 4.5)
                } else if isTodayUnknown {
                    WaitingBars()
                } else {
                    // Higher than its line, so that the name stays where it is.
                    TodayChecks(prayed: entry.completedToday, size: 14)
                        .frame(height: 4.5)
                }
            }
            .padding(.leading, nameGap)
            .frame(minWidth: nameWidth, idealWidth: nameWidth, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)
            HStack(spacing: 1.5) {
                flame(type)
                Text(StreakWords.number(entry.streak))
                    .font(.system(size: 18 * min(type, 1.4), weight: .heavy))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .contentTransition(.numericText(value: Double(entry.streak)))
            }
            .padding(.leading, 6)
            trailing(room, type, isReal: false).padding(.leading, 11)
        }
        .padding(.leading, 12)
        .padding(.trailing, 11)
        .frame(minHeight: 62 * max(1, 0.35 + 0.65 * textSize))
        .background(StreakCardBackground(isMine: entry.isYou))
    }

    /// Out, like the big one, when there is no streak.
    func flame(_ type: CGFloat = 1) -> RankPicture {
        let size = 25 * min(type, 1.3)
        return entry.streak == 0 ? RankPicture(smoke: size, lift: 0.085) : RankPicture(flame: rank, size: size)
    }

    /// `isReal` false only keeps the place free, below the one that can be tapped.
    @ViewBuilder
    private func trailing(_ room: ButtonRoom, _ type: CGFloat, isReal: Bool) -> some View {
        Group {
            switch action {
            case .prayed:
                PrayedCheck()
            case .mark(let prayer):
                Button("Mark") { onMark(prayer) }
                    .buttonStyle(StreakButtonStyle(side: 12, size: 13.7 * min(type, 1.3)))
            case .nudge(let prayer):
                Button { onNudge(prayer) } label: {
                    HStack(spacing: 6) {
                        if room != .word { Image(systemName: "bell").font(.system(size: 13 * min(type, 1.3), weight: .bold)) }
                        if room != .bell { Text("Nudge") }
                    }
                }
                .buttonStyle(StreakButtonStyle(side: 12, size: 13.7 * min(type, 1.3)))
            case .nudged:
                Group {
                    if room == .bell { Image(systemName: "bell.fill") } else { Text("Nudged") }
                }
                .font(.system(size: 13.5 * min(type, 1.3), weight: .bold))
                .foregroundStyle(.white.opacity(0.68))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(.white.opacity(0.13), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.09), lineWidth: 1))
            case .none:
                EmptyView()
            }
        }
        .fixedSize()
        .opacity(isReal ? 1 : 0)
        .allowsHitTesting(isReal && action.isButton)
        .transition(.opacity)
    }

    private func name(of prayer: Prayer) -> String { prayer.shortDisplayName(friday: isFriday) }

    var spoken: String {
        var parts = ["\(StreakWords.place(placed.place)) place", entry.name]
        if rank != .starter { parts.append("\(rank.name) rank") }
        parts.append("\(StreakWords.number(entry.streak)) day streak")
        if entry.isStreakOnly {
            parts.append("shares only the streak")
        } else if !isTodayUnknown {
            parts.append(StreakWords.prayed(entry.completedToday, isFriday: isFriday))
            if let subject = moment.subject, !entry.completedToday.isEmpty, !entry.completedToday.contains(subject) {
                parts.append("\(name(of: subject)) not yet")
            }
        }
        if action == .nudged { parts.append("nudged") }
        return parts.joined(separator: ", ")
    }
}

private extension RowAction {
    var isButton: Bool {
        switch self {
        case .mark, .nudge: true
        case .prayed, .nudged, .none: false
        }
    }
}

/// Answers a tap without moving.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.white.opacity(configuration.isPressed ? 0.06 : 0)))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
        .fixedSize()
    }
}

struct PrayedCheck: View {
    var body: some View {
        Tick(size: 13.5, line: 2.5)
            .foregroundStyle(StreakTone.good)
            .frame(width: 33.5, height: 33.5)
            .background(StreakTone.good.opacity(0.17), in: Circle())
    }
}

/// A wide, calm check mark in the current colour.
struct Tick: View {
    let size: CGFloat
    let line: CGFloat

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: line / 2, y: size * 0.36))
            path.addLine(to: CGPoint(x: size * 0.38, y: size * 0.66 - line / 4))
            path.addLine(to: CGPoint(x: size - line / 2, y: line / 2))
        }
        .stroke(style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size * 0.68)
    }
}

/// In the place of the five checks until the server has answered.
struct WaitingBars: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Prayer.allCases) { _ in
                Capsule().fill(.white.opacity(0.17)).frame(width: 14, height: 4.5)
            }
        }
    }
}

// MARK: - Cards

struct RequestCard: View {
    let request: FriendRequest
    /// More people waiting, shown on this one card with a way to see them all.
    var others = 0
    var hasGoldEdge = true
    let onAccept: () -> Void
    let onDecline: () -> Void
    var onSeeAll: () -> Void = {}

    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        HStack(spacing: 10) {
            StreakAvatar(id: request.id, name: request.name, photo: nil, size: 44)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 16.5 * type, weight: .bold))
                    .foregroundStyle(.white)
                Text(others == 0 ? "wants to be friends" : "want to be friends")
                    .font(.system(size: 13.5 * type, weight: .medium))
                    .foregroundStyle(StreakTone.subtle)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if others == 0 {
                Button("Accept", action: onAccept)
                    .buttonStyle(StreakButtonStyle())
                    .fixedSize()
                    .accessibilityLabel("Accept \(request.name)")
                Button(action: onDecline) { RoundSymbol(name: "xmark", size: 34, symbol: 13) }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Decline \(request.name)")
            } else {
                Button("See all \(others + 1)", action: onSeeAll)
                    .buttonStyle(StreakButtonStyle())
                    .fixedSize()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 13)
        .frame(minHeight: 66 * max(1, 0.4 + 0.6 * type))
        .background(StreakCardBackground(hasGoldEdge: hasGoldEdge, corner: 21))
    }

    private var title: String {
        switch others {
        case 0: request.name
        case 1: "\(request.name) and 1 other"
        default: "\(request.name) and \(others) others"
        }
    }
}

/// My friend code below a short list.
struct FriendCodeCard: View {
    let code: String?

    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Your friend code")
                    .font(.system(size: 13 * type, weight: .medium))
                    .foregroundStyle(StreakTone.subtle)
                FriendCodeText(code: code, size: 25 * min(type, 1.3))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FriendCodeButtons(code: code)
        }
        .padding(.leading, 14)
        .padding(.trailing, 13)
        .frame(minHeight: 70 * max(1, 0.4 + 0.6 * type))
        .background(StreakCardBackground())
    }
}

struct FriendCodeText: View {
    let code: String?
    let size: CGFloat

    var body: some View {
        Text(code.map { StreakWords.code($0) } ?? "––– –––")
            .font(.system(size: size, weight: .heavy).monospacedDigit())
            .tracking(size * 0.07)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // Digit by digit, not "five hundred eighty-three thousand".
            .accessibilityLabel(code.map { "Your friend code: " + $0.map(String.init).joined(separator: " ") }
                                ?? "Your friend code is loading")
    }
}

struct FriendCodeButtons: View {
    let code: String?
    /// Nil for small ones, otherwise two wide ones of this height.
    var wideHeight: CGFloat? = nil

    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        HStack(spacing: wideHeight == nil ? 8 : 10) {
            Button(copied ? "Copied" : "Copy", action: copy)
                .buttonStyle(style(isGold: false))
                .sensoryFeedback(.impact(weight: .light), trigger: copies)
            ShareLink(item: shareText) { Text("Share").frame(maxWidth: wideHeight == nil ? nil : .infinity) }
                .buttonStyle(style(isGold: true))
        }
        .fixedSize(horizontal: wideHeight == nil, vertical: false)
        .disabled(code == nil)
        .task(id: copies) {
            guard copies > 0 else { return }
            copied = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copied = false }
        }
    }

    private func style(isGold: Bool) -> StreakButtonStyle {
        guard let wideHeight else { return StreakButtonStyle(isGold: isGold) }
        return StreakButtonStyle(isGold: isGold, width: .infinity, height: wideHeight, size: 15.5)
    }

    private var shareText: String {
        "Add me on SmartSalat so we can keep our prayer streaks going 🔥 My friend code: \(code ?? "") \(AppInfo.appStoreURL)"
    }

    private func copy() {
        guard let code else { return }
        UIPasteboard.general.string = code
        copies += 1
        AccessibilityNotification.Announcement("Copied").post()
    }
}
