//
//  SettingsParts.swift
//  salattracker
//
//  What the Settings pages are made of: the gold labels, dark cards with rows, and the
//  cards to choose from, where the one in use is gold with a check.
//

import SwiftUI

// MARK: - Look

extension PrivacyLook {
    static let location = PrivacyLook(symbol: .drawn(.place), colors: blue)
    static let method = PrivacyLook(symbol: .drawn(.calculator), colors: purple)
    static let asr = PrivacyLook(symbol: .system("sun.max", size: 17), colors: amber)
    static let reminder = PrivacyLook(symbol: .system("bell"), colors: gold)
    static let sound = PrivacyLook(symbol: .system("speaker.wave.2", size: 14), colors: green)
    static let friends = PrivacyLook(symbol: .drawn(.friends), colors: purple)
    static let tutorial = PrivacyLook(symbol: .system("sparkles"), colors: gold)
    static let contact = PrivacyLook(symbol: .drawn(.envelope), colors: orange)
    static let policy = PrivacyLook(symbol: .system("checkmark.shield"), colors: green)
    static let name = PrivacyLook(symbol: .drawn(.person), colors: blue)
    static let password = PrivacyLook(symbol: .system("lock"), colors: purple)
    static let apple = PrivacyLook(symbol: .system("apple.logo"), colors: [Color(hex: 0x4A4A55), Color(hex: 0x1D1D24)])
    static let gps = PrivacyLook(symbol: .system("location", size: 18), colors: blue)
}

enum SettingTone {
    static let label = Color(hex: 0xFFDDA8)
    static let value = Color.white.opacity(0.68)
    static let gold = Color(hex: 0xF2BE7C)
    static let delete = Color(hex: 0xF5958A)
    static let line = Color.white.opacity(0.09)
    static let corner: CGFloat = 20
}

/// A small gold heading above a card.
struct SettingLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.font(size: 18, .semibold, relativeTo: .headline))
            .foregroundStyle(SettingTone.label)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Rows

/// Rows under each other on dark glass.
struct SettingCard<Rows: View>: View {
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(spacing: 0) { rows }
            .clipShape(RoundedRectangle(cornerRadius: SettingTone.corner, style: .continuous))
            .privacyCard(corner: SettingTone.corner)
    }
}

/// The thin line between two rows. It starts where the text does.
struct SettingLine: View {
    var start: CGFloat = SettingRow<EmptyView>.textStart

    var body: some View {
        SettingTone.line.frame(height: 1).padding(.leading, start).padding(.vertical, -0.5)
    }
}

/// An icon, a name and what is set now. What there's no room for beside the name goes
/// under it.
struct SettingRow<End: View>: View {
    let look: PrivacyLook
    let title: String
    var value: String? = nil
    /// A small line under the name.
    var note: Text? = nil
    var minHeight: CGFloat = 46
    var trailing: CGFloat = 14
    @ViewBuilder var end: End

    static var textStart: CGFloat { side + tile + gap }
    private static var side: CGFloat { 11 }
    private static var tile: CGFloat { 30 }
    private static var gap: CGFloat { 12 }

    var body: some View {
        HStack(spacing: Self.gap) {
            PrivacyTile(look: look, size: Self.tile)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    name
                    Spacer(minLength: 0)
                    valueText.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 1) {
                    name
                    valueText.lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            end
        }
        .padding(.leading, Self.side)
        .padding(.trailing, trailing)
        .padding(.vertical, 7)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(AuthTone.text)
            note?
                .font(.subheadline)
                .foregroundStyle(SettingTone.value)
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var valueText: some View {
        if let value {
            Text(value).font(.callout).foregroundStyle(SettingTone.value)
        }
    }
}

extension SettingRow where End == SettingArrow {
    /// A row that opens a page or a menu.
    init(_ look: PrivacyLook, _ title: String, value: String? = nil, minHeight: CGFloat = 46,
         symbol: String = "chevron.right") {
        self.init(look: look, title: title, value: value, minHeight: minHeight) { SettingArrow(symbol: symbol) }
    }
}

/// The small arrow at the end of a row.
struct SettingArrow: View {
    var symbol = "chevron.right"

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white.opacity(0.62))
            .frame(width: 11)
            .accessibilityHidden(true)
    }
}

/// The whole row lights up a little under a finger.
struct SettingPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed ? 0.07 : 0))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// Opens a menu, wherever it is tapped. The menu lies on top of it: iOS makes a menu
    /// grow out of its own label, and the row or photo would be gone in the meantime.
    func opensMenu(@ViewBuilder _ items: () -> some View) -> some View {
        overlay {
            Menu(content: items) { Color.clear.contentShape(Rectangle()) }
        }
    }
}

// MARK: - Something to choose

extension View {
    /// Dark glass like every card, or warm with a gold edge for the one in use.
    func choiceCard(isChosen: Bool, corner: CGFloat = 22) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return background {
            ZStack {
                shape.fill(SettingTone.warm).opacity(isChosen ? 1 : 0)
                shape.strokeBorder(SettingTone.gold, lineWidth: 1.5).opacity(isChosen ? 1 : 0)
            }
        }
        .privacyCard(corner: corner)
        .contentShape(shape)
    }
}

extension SettingTone {
    static let warm = LinearGradient(colors: [Color(hex: 0xFFB43C).opacity(0.305), Color(hex: 0x9650BE).opacity(0.25)],
                                     startPoint: .leading, endPoint: .trailing)
}

/// The gold check of the one in use, an empty circle for the others, or a spinner while
/// it is being saved.
struct ChoiceMark: View {
    let isChosen: Bool
    var isSaving = false
    var showsEmpty = true

    var body: some View {
        ZStack {
            if isSaving {
                ProgressView().tint(.white)
            } else if isChosen {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AuthTone.onButton)
                    .frame(width: 26, height: 26)
                    .background(AuthTone.button, in: Circle())
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if showsEmpty {
                Circle().strokeBorder(.white.opacity(0.32), lineWidth: 1.5)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

/// Something that didn't work, in the middle of the page.
struct SettingProblem: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(AuthTone.error)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
}
