//
//  FloatingTabBar.swift
//  salattracker
//
//  The floating glass tab bar used across the three main tabs, with the active
//  tab highlighted orange. Extracted so the DEBUG tracker preview can show the
//  same bar and the real "rows fit above the bar" spacing can be checked.
//

import SwiftUI

struct FloatingTabBar: View {
    @Binding var selectedTab: AppTab

    var body: some View {
        HStack(spacing: 6) {
            tabButton(.tracker, label: "Salat Tracker") {
                Image("SujoodIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 24)
            }
            tabButton(.qibla, label: "Qibla") {
                Image("QiblaIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            }
            tabButton(.streaks, label: "SalatStreaks") {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 19))
                    .frame(width: 36, height: 24)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(.horizontal, 26)
        .padColumn(Pad.page + 16)   // its edges are those of the cards above it
        .padding(.bottom, 4)
        .dynamicTypeSize(...SkyTone.largestType)
    }

    private func tabButton<Icon: View>(_ tab: AppTab, label: String,
                                       @ViewBuilder icon: () -> Icon) -> some View {
        let active = selectedTab == tab
        return Button {
            withAnimation(Theme.motion) { selectedTab = tab }
        } label: {
            VStack(spacing: 3) {
                icon()
                Text(label)
                    .font(Theme.font(.caption2, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(active ? Theme.primary : Theme.subtle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? Theme.primary.opacity(0.16) : .clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
    }
}
