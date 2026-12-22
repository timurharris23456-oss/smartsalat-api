//
//  Theme.swift
//  salattracker
//
//  Central color + surface styling. Warm, calm palette tuned for a
//  spiritual habit app: amber for streaks, green for completion.
//

import SwiftUI
import UIKit

private extension UIColor {
    convenience init(hex: UInt) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt) { self.init(UIColor(hex: hex)) }

    /// A color that resolves differently in light and dark appearance.
    static func adaptive(light: UInt, dark: UInt) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

enum Theme {
    /// Amber — streaks, highlights, primary accent.
    static let primary = Color.adaptive(light: 0xD97706, dark: 0xF59E0B)
    /// Habit green — completion.
    static let accent = Color.adaptive(light: 0x059669, dark: 0x34D399)
    /// Card / raised surface.
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x241D17)
    /// Primary text.
    static let text = Color.adaptive(light: 0x1C1917, dark: 0xF6EFE6)
    /// Secondary text.
    static let subtle = Color.adaptive(light: 0x8A7E72, dark: 0xADA294)
    /// Warm shadow used under raised surfaces.
    static let shadow = Color.adaptive(light: 0xC98A3A, dark: 0x000000)

    /// The screen's warm background wash.
    static var background: LinearGradient {
        LinearGradient(
            colors: [
                Color.adaptive(light: 0xFFFBF3, dark: 0x1A1510),
                Color.adaptive(light: 0xFBEED9, dark: 0x0F0C08),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Soft glow tint behind the streak flame.
    static let glow = Color.adaptive(light: 0xFDBA74, dark: 0xB45309)

    /// The app's shared motion — one gentle spring used everywhere so
    /// transitions feel consistent and calm.
    static let motion = Animation.spring(response: 0.42, dampingFraction: 0.86)
    /// A slightly quicker spring for taps and toggles.
    static let quickMotion = Animation.spring(response: 0.32, dampingFraction: 0.72)

    /// How far El Messiri's capitals sit above the middle of its line, as a share
    /// of the font size (measured from the font). See `capCentered`.
    static let capLift: CGFloat = 0.0925

    // MARK: - El Messiri font system
    //
    // The whole app's text uses El Messiri, mapped from the standard text styles
    // and weights so sizes and Dynamic Type scaling match the system. Numbers
    // that tick or need column alignment (countdowns, timers, bearings, times,
    // ranks, streaks) use `monoNumber` instead — El Messiri has no tabular
    // figures, so those stay in the system font with monospaced digits.

    private static func elMessiriName(_ weight: Font.Weight) -> String {
        switch weight {
        case .medium:               "ElMessiri-Medium"
        case .semibold:             "ElMessiri-SemiBold"
        case .bold, .heavy, .black: "ElMessiri-Bold"
        default:                    "ElMessiri-Regular"
        }
    }

    /// The point size of a text style at the default (Large) content size.
    private static func pointSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle:  34
        case .title:       28
        case .title2:      22
        case .title3:      20
        case .headline:    17
        case .body:        17
        case .callout:     16
        case .subheadline: 15
        case .footnote:    13
        case .caption:     12
        case .caption2:    11
        @unknown default:  17
        }
    }

    /// El Messiri for a text style + weight, scaling with Dynamic Type like the
    /// system style. Headline defaults to semibold, as the system renders it.
    /// Falls back to the system font if the custom font isn't loaded.
    static func font(_ style: Font.TextStyle = .body, _ weight: Font.Weight? = nil) -> Font {
        let w = weight ?? (style == .headline ? .semibold : .regular)
        let name = elMessiriName(w)
        if UIFont(name: name, size: pointSize(style)) != nil {
            return .custom(name, size: pointSize(style), relativeTo: style)
        }
        return .system(style, weight: w)
    }

    /// Fixed-size El Messiri, for the few places that use an explicit point size.
    static func font(size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name = elMessiriName(weight)
        if UIFont(name: name, size: size) != nil { return .custom(name, size: size) }
        return .system(size: size, weight: weight)
    }

    /// El Messiri at exactly this size, for layouts that already work out their own
    /// size from the user's text size (`font(size:)` would scale it a second time).
    static func exactFont(size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name = elMessiriName(weight)
        if UIFont(name: name, size: size) != nil { return .custom(name, fixedSize: size) }
        return .system(size: size, weight: weight)
    }

    /// Shared screen-title font — El Messiri Bold at large-title size.
    static var titleFont: Font { font(.largeTitle, .bold) }

    /// System font with monospaced digits, for numbers that tick or must stay
    /// column-aligned (El Messiri has no tabular figures).
    static func monoNumber(_ style: Font.TextStyle = .body, _ weight: Font.Weight = .regular) -> Font {
        .system(style, weight: weight).monospacedDigit()
    }

    static func monoNumber(size: CGFloat, _ weight: Font.Weight = .regular, rounded: Bool = false) -> Font {
        .system(size: size, weight: weight, design: rounded ? .rounded : .default).monospacedDigit()
    }

    /// Apply El Messiri to UIKit-drawn navigation-bar titles (sheet titles),
    /// keeping the default bar background. No-op if the font isn't loaded.
    @MainActor static func configureNavigationBarFonts() {
        guard let inline = UIFont(name: "ElMessiri-SemiBold", size: 17),
              let large = UIFont(name: "ElMessiri-Bold", size: 34) else { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.titleTextAttributes[.font] = inline
        appearance.largeTitleTextAttributes[.font] = large
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }
}

/// A rounded, softly shadowed raised surface — the app's card look.
struct SoftCard: ViewModifier {
    var cornerRadius: CGFloat = 24
    var elevated: Bool = false

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surface)
                // Softer, more diffuse shadow — lighter and calmer to look at.
                .shadow(
                    color: Theme.shadow.opacity(elevated ? 0.18 : 0.10),
                    radius: elevated ? 24 : 18,
                    x: 0,
                    y: elevated ? 12 : 8
                )
        )
    }
}

extension View {
    func softCard(cornerRadius: CGFloat = 24, elevated: Bool = false) -> some View {
        modifier(SoftCard(cornerRadius: cornerRadius, elevated: elevated))
    }
}

/// Press feedback: a gentle spring scale-down on tap.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(Theme.quickMotion, value: configuration.isPressed)
    }
}
