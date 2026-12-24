//
//  AppLogo.swift
//  salattracker
//
//  The app's real logo, from the same full-size artwork as the App Store icon
//  (LogoCard is a copy of it: iOS doesn't let an app show its own icon file).
//

import SwiftUI

struct AppLogo: View {
    let size: CGFloat
    /// The soft orange light around it on the login screens.
    var glows = false

    var body: some View {
        Image("LogoCard")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            // The corner of an app icon, in proportion to its size.
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            .background {
                if glows {
                    Circle()
                        .fill(RadialGradient(colors: [Color(hex: 0xF7711B).opacity(0.42),
                                                      Color(hex: 0xF7711B).opacity(0.12),
                                                      Color(hex: 0xF7711B).opacity(0)],
                                             center: .center, startRadius: size * 0.3, endRadius: size))
                        .frame(width: size * 2, height: size * 2)
                }
            }
            .accessibilityHidden(true)
    }
}
