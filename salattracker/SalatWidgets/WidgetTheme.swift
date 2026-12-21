//
//  WidgetTheme.swift
//  SalatWidgets
//
//  Colours and small reusable pieces for the widgets, tuned to the design:
//  dark-brown background, orange accent, green checks, El Messiri titles.
//

import SwiftUI
import WidgetKit
import UIKit

enum W {
    static let orange = Color(red: 0xF7 / 255, green: 0xA2 / 255, blue: 0x1B / 255)
    static let green = Color(red: 0x34 / 255, green: 0xC7 / 255, blue: 0x59 / 255)
    static let textPrimary = Color(red: 0xF6 / 255, green: 0xEF / 255, blue: 0xE6 / 255)
    static let textSubtle = Color(red: 0xAD / 255, green: 0xA2 / 255, blue: 0x94 / 255)
    static let hairline = Color.white.opacity(0.08)

    /// The dark-brown wash behind the home-screen widgets.
    static var background: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0x2B / 255, green: 0x1D / 255, blue: 0x12 / 255),
                     Color(red: 0x16 / 255, green: 0x11 / 255, blue: 0x0D / 255)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Per-prayer icon tint, roughly matching the app's prayer colours.
    static func tint(_ prayer: Prayer) -> Color {
        switch prayer {
        case .fajr:    return Color(red: 0x8B / 255, green: 0x7C / 255, blue: 0xF6 / 255)
        case .dhuhr:   return Color(red: 0xF5 / 255, green: 0xB3 / 255, blue: 0x42 / 255)
        case .asr:     return Color(red: 0xF2 / 255, green: 0x8C / 255, blue: 0x3B / 255)
        case .maghrib: return Color(red: 0xA7 / 255, green: 0x6C / 255, blue: 0xE8 / 255)
        case .isha:    return Color(red: 0x5A / 255, green: 0x8B / 255, blue: 0xF2 / 255)
        }
    }

    /// El Messiri title font (falls back to the system font if not registered).
    static func title(_ style: Font.TextStyle = .headline, _ weight: Font.Weight = .bold) -> Font {
        Theme.font(style, weight)
    }
}

/// Rounded-square prayer icon tile used across the widgets.
struct PrayerIconTile: View {
    let prayer: Prayer
    var size: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(W.tint(prayer).opacity(0.22))
            .overlay(
                Image(systemName: prayer.symbolName)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(W.tint(prayer))
            )
            .frame(width: size, height: size)
    }
}

/// A friend/you avatar: the cached photo if present, else an initials circle.
struct WidgetAvatar: View {
    let entry: LeaderEntry
    var size: CGFloat = 26

    var body: some View {
        if let url = SharedStore.avatarURL(entry.avatarFile),
           let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(W.orange.opacity(0.22))
                .overlay(
                    Text(initials)
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(W.orange))
                .frame(width: size, height: size)
        }
    }

    private var initials: String {
        let parts = entry.name.split(separator: " ")
        let first = parts.first?.first.map(String.init) ?? ""
        let second = parts.dropFirst().first?.first.map(String.init) ?? ""
        let value = (first + second)
        return value.isEmpty ? "?" : value.uppercased()
    }
}

/// A flame glyph with a soft orange glow, used for streaks.
struct FlameGlyph: View {
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: "flame.fill")
            .font(.system(size: size))
            .foregroundStyle(W.orange)
            .shadow(color: W.orange.opacity(0.6), radius: size * 0.35)
    }
}
