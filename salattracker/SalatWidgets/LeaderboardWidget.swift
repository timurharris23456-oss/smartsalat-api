//
//  LeaderboardWidget.swift
//  SalatWidgets
//
//  Medium SalatStreaks widget (#5): the top 3, or the top 2 and me, in the order of the
//  app. My row is gold. Free places and the "Add friends" button deep link to adding a
//  friend.
//

import SwiftUI
import WidgetKit

struct LeaderboardView: View {
    let entry: SalatEntry
    private var addFriendURL: URL { URL(string: "\(AppGroup.urlScheme)://addfriend")! }

    var background: some View {
        WidgetRankSky(look: .of(entry.data.mine.rank), stars: WidgetLook.friendsStars,
                      light: .init(x: 0.84, y: 1.02), reach: 0.95, strength: 0.46)
    }

    var body: some View {
        WidgetCanvas(design: .mediumWidget) { unit in
            VStack(alignment: .leading, spacing: 0) {
                Text("SalatStreaks")
                    .font(Theme.exactFont(size: 18.5 * unit, .bold))
                    .foregroundStyle(W.name)
                    .offset(y: 1.6 * unit)
                    .frame(height: 20 * unit)
                    .widgetAccentable()
                    .padding(.leading, 4.5 * unit)
                    .padding(.top, 12 * unit)
                    .padding(.bottom, 5.5 * unit)
                if WidgetLeaderboard.hasNoFriends(entry.data.leaderboard) {
                    noFriends(unit)
                } else {
                    let slots = WidgetLeaderboard.slots(entry.data.leaderboard, meID: entry.data.meID ?? "you")
                    let widest = WidgetLeaderboard.widestStreak(slots)
                    VStack(spacing: 4.2 * unit) {
                        ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                            switch slot {
                            case let .row(row): FriendRow(row: row, widest: widest, date: entry.date, unit: unit)
                            case .addFriend: freePlace(unit)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 13 * unit)
            .padding(.bottom, 10 * unit)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func freePlace(_ unit: CGFloat) -> some View {
        Link(destination: addFriendURL) {
            HStack(spacing: 8 * unit) {
                Image(systemName: "plus.circle.fill").font(.system(size: 17 * unit))
                Text("Add a friend").font(.system(size: 14 * unit, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 10 * unit)
            .frame(maxHeight: .infinity)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11 * unit, style: .continuous))
        }
    }

    private func noFriends(_ unit: CGFloat) -> some View {
        let me = entry.data.leaderboard.first(where: \.isYou)
            ?? LeaderEntry(id: "you", name: "You", streak: entry.data.streak,
                           completedCount: entry.data.markedCount, isYou: true, prayed: entry.data.marked)
        return VStack(spacing: 0) {
            FriendRow(row: LeaderRow(entry: me, rank: 1), widest: me.streak, date: entry.date, unit: unit)
                .frame(height: 40 * unit)
            HStack(spacing: 8 * unit) {
                Text("Pray with your friends")
                    .font(.system(size: 14.5 * unit, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.leading, 4 * unit)
                Spacer(minLength: 0)
                Link(destination: addFriendURL) { AddFriendsButton(unit: unit) }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct AddFriendsButton: View {
    let unit: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Text("Add friends")
            .font(.system(size: 14 * unit, weight: .bold))
            .foregroundStyle(mode.isFlat ? .white : StreakTone.onGold)
            .padding(.horizontal, 15 * unit)
            .frame(height: 32 * unit)
            .background(mode.isFlat ? AnyShapeStyle(.white.opacity(0.24)) : AnyShapeStyle(StreakTone.gold), in: Capsule())
    }
}

/// Place, photo, name, rank badge, today's prayers and streak.
private struct FriendRow: View {
    let row: LeaderRow
    /// The streak that needs the most room, so that the checks and flames line up.
    let widest: Int
    let date: Date
    let unit: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    private var isWaiting: Bool { row.entry.isWaiting(on: DayKey.string(for: date)) }

    var body: some View {
        let entry = row.entry
        HStack(spacing: 0) {
            Text("\(row.rank)")
                .font(.system(size: 14 * unit, weight: .semibold).monospacedDigit())
                .foregroundStyle(entry.isYou ? StreakTone.goldText : .white.opacity(0.92))
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 5 * unit)
                .frame(width: 27 * unit)
            WidgetAvatar(entry: entry, size: 27.5 * unit)
                .padding(.trailing, 7.5 * unit)
            Text(entry.name)
                .font(.system(size: 14.5 * unit, weight: .bold))
                .foregroundStyle(.white)
                .truncationMode(.tail)
            RankBadge(rank: .earned(by: entry.streak), size: 18 * unit)
                .padding(.leading, 6 * unit)
            Spacer(minLength: 8 * unit)
            if let prayed = entry.prayed {
                if isWaiting {
                    WaitingBars(unit: unit)
                } else {
                    TodayChecks(prayed: prayed, size: 11.33 * unit, isFlat: mode.isFlat).widgetAccentable()
                }
            }
            SmallFlame(streak: entry.streak, height: 16 * unit)
                .padding(.leading, 12 * unit)
                .padding(.trailing, 4 * unit)
            Text(StreakWords.number(widest)).hidden()
                .overlay(alignment: .trailing) { Text(StreakWords.number(entry.streak)) }
                .font(.system(size: 14.5 * unit, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 19 * unit, alignment: .trailing)
                .layoutPriority(1)
        }
        .lineLimit(1)
        .padding(.trailing, 10 * unit)
        .frame(maxHeight: .infinity)
        .background { background }
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 11 * unit, style: .continuous)
        if row.entry.isYou {
            shape.fill(.black.opacity(mode.isFlat ? 0 : 0.12))
            shape.fill(LinearGradient(colors: [Color(hex: 0xFFC97A).opacity(0.24), Color(hex: 0xFFB04A).opacity(0.13)],
                                      startPoint: .leading, endPoint: .trailing))
            shape.strokeBorder(Color(hex: 0xF0B760), lineWidth: 1.2 * unit).widgetAccentable()
        } else {
            shape.fill(mode.isFlat ? .white.opacity(0.08) : .black.opacity(0.24))
        }
    }

    private var spoken: String {
        let entry = row.entry
        let rank = StreakRank.earned(by: entry.streak)
        let isFriday = IslamicDay.isFriday(date, in: .current)
        let prayers = isWaiting ? "" : entry.prayed.map { StreakWords.prayed($0, isFriday: isFriday) + ", " } ?? ""
        return "\(StreakWords.place(row.rank)) place, \(entry.name), \(rank.name) rank, "
            + prayers + "\(StreakWords.number(entry.streak)) day streak"
    }
}

/// In the place of a friend's checks on a new day, until the app has been open: five empty
/// circles would say that they haven't prayed.
private struct WaitingBars: View {
    let unit: CGFloat

    var body: some View {
        HStack(spacing: 3.4 * unit) {
            ForEach(Prayer.allCases) { _ in
                Capsule().fill(.white.opacity(0.22)).frame(width: 11.2 * unit, height: 4.6 * unit)
            }
        }
    }
}

struct LeaderboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LeaderboardWidget", provider: SalatProvider()) { entry in
            let view = LeaderboardView(entry: entry)
            view.containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName("SalatStreaks")
        .description("Your friends leaderboard, ranked by streak.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
