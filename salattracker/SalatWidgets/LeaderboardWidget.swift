//
//  LeaderboardWidget.swift
//  SalatWidgets
//
//  Medium SalatStreaks leaderboard (#5): three rows chosen around your rank,
//  using the same ranking as the app. Your row is highlighted; empty slots deep
//  link to add a friend.
//

import WidgetKit
import SwiftUI

struct LeaderboardView: View {
    var entry: SalatEntry
    private var addFriendURL: URL { URL(string: "\(AppGroup.urlScheme)://addfriend")! }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label {
                    Text("SalatStreaks").font(W.title(.subheadline, .bold)).foregroundStyle(W.textPrimary)
                } icon: {
                    Image(systemName: "trophy.fill").foregroundStyle(W.orange)
                }
                Spacer()
                Text("Friends").font(Theme.font(.caption2)).foregroundStyle(W.textSubtle)
            }

            if WidgetLeaderboard.hasNoFriends(entry.data.leaderboard) {
                noFriends
            } else {
                let slots = WidgetLeaderboard.slots(entry.data.leaderboard,
                                                    meID: entry.data.meID ?? "you")
                VStack(spacing: 4) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                        slotRow(slot)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func slotRow(_ slot: LeaderSlot) -> some View {
        switch slot {
        case let .row(row):
            rowView(row)
        case .addFriend:
            Link(destination: addFriendURL) {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill").foregroundStyle(W.orange)
                    Text("Add a friend").font(Theme.font(.subheadline)).foregroundStyle(W.textSubtle)
                    Spacer()
                }
                .padding(.vertical, 5).padding(.horizontal, 8)
            }
        }
    }

    private func rowView(_ row: LeaderRow) -> some View {
        HStack(spacing: 8) {
            Text("\(row.rank).")
                .font(Theme.monoNumber(.subheadline, .bold))
                .foregroundStyle(row.entry.isYou ? W.orange : W.textSubtle)
                .frame(minWidth: 18, alignment: .leading)
            WidgetAvatar(entry: row.entry, size: 26)
            Text(row.entry.name)
                .font(Theme.font(.subheadline, row.entry.isYou ? .bold : .regular))
                .foregroundStyle(W.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                Image(systemName: "flame.fill").font(.system(size: 11)).foregroundStyle(W.orange)
                Text("\(row.entry.streak)").font(Theme.monoNumber(.subheadline, .bold)).foregroundStyle(W.textPrimary)
            }
        }
        .padding(.vertical, 5).padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(row.entry.isYou ? W.orange.opacity(0.16) : Color.clear))
    }

    private var noFriends: some View {
        VStack(spacing: 8) {
            let me = entry.data.leaderboard.first(where: { $0.isYou })
                ?? LeaderEntry(id: "you", name: entry.data.displayName, streak: entry.data.streak,
                               completedCount: entry.data.markedCount, isYou: true)
            rowView(LeaderRow(entry: me, rank: 1))
            Text("Add friends to compete 🔥")
                .font(Theme.font(.caption))
                .foregroundStyle(W.textSubtle)
            Link(destination: addFriendURL) {
                Text("Add")
                    .font(Theme.font(.caption, .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 6)
                    .background(Capsule().fill(W.orange))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct LeaderboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LeaderboardWidget", provider: SalatProvider()) { entry in
            LeaderboardView(entry: entry)
                .containerBackground(for: .widget) { W.background }
        }
        .configurationDisplayName("SalatStreaks")
        .description("Your friends leaderboard, ranked by streak.")
        .supportedFamilies([.systemMedium])
    }
}
