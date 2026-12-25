//
//  AppLogo.swift
//  salattracker
//
//  The app's logo by itself, for the sky behind it (LogoMark). Where the app icon is
//  shown, as on a card or in a shared picture, that is LogoIcon, a copy of the App Store
//  icon: iOS doesn't let an app show its own icon file.
//

import SwiftUI

struct AppLogo: View {
    let size: CGFloat
    /// The soft orange light around it on the login screens.
    var glows = false

    var body: some View {
        Image("LogoMark")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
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
