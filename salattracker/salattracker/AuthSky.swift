//
//  AuthSky.swift
//  salattracker
//
//  The prayer page's dawn, filling the screen behind the login and account
//  screens. One sky stays in place while the screens change in front of it: with
//  each step the light on the horizon comes up a little. The clouds and three of
//  the stars drift and twinkle very slowly (see LivingSky), and rest when the app
//  isn't active, with Low Power Mode or with Reduce Motion.
//

import Combine
import SwiftUI

struct AuthSky: View {
    /// How far the dawn has come, from 0 to 1.
    var dawn: CGFloat = 0.78
    /// The first screen's open sky has more stars, further down.
    var isOpen = false
    /// A sheet has no clock at the top, so its title and its stars sit higher.
    var isSheet = false
    /// For a long text that scrolls in front of it: nothing moves, and there are no
    /// stars, which would end up behind the words.
    var isStill = false

    /// The three steps of a sign-up, each a little lighter than the one before.
    static func dawn(step: Int) -> CGFloat { 0.70 + CGFloat(step - 1) * 0.10 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            /// How far the horizon rises from the first light to the last.
            let rise = height * 0.083
            ZStack(alignment: .top) {
                SkyTone.page
                horizon
                    .frame(height: height + rise)
                    .offset(y: -rise * (reduceMotion ? 0.78 : dawn))
                if !isStill {
                    StarField(count: isSheet ? 11 : 14, seed: 5, maxY: isSheet ? 0.08 : 0.108, opacity: 0.85,
                              textAreas: isSheet ? [Self.backButton] : [Self.statusBar, Self.backButton])
                    StarField(count: 26, seed: 23, maxY: 0.245, opacity: 0.80,
                              textAreas: [Self.statusBar, Self.backButton, Self.logo])
                        .opacity(isOpen ? 1 : 0)
                }
            }
            .frame(width: geo.size.width, height: height, alignment: .top)
            .clipped()
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? .easeInOut(duration: 0.3) : .easeInOut(duration: 1.1), value: dawn)
        .animation(.easeInOut(duration: 0.8), value: isOpen)
        .onReceive(NotificationCenter.default
            .publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        .accessibilityHidden(true)
    }

    private static let statusBar = CGRect(x: 0, y: 0, width: 1, height: 0.062)
    private static let backButton = CGRect(x: 0, y: 0, width: 0.18, height: 0.12)
    /// Where the first screen's logo is, so no star touches it.
    private static let logo = CGRect(x: 0.32, y: 0.19, width: 0.36, height: 0.2)

    /// The dawn's own colours, sinking into the page's dark brown at the bottom.
    private var horizon: some View {
        ZStack {
            LinearGradient(stops: SkyColors.stops(for: .fajr), startPoint: .top, endPoint: .bottom)
            LivingSkyView(scene: isStill ? .loginClouds : .login, moves: !reduceMotion && !isStill,
                          isRunning: scenePhase == .active && !isLowPower)
            LinearGradient(stops: [
                .init(color: Self.dusk.opacity(0), location: 0.52),
                .init(color: Self.dusk.opacity(0.42), location: 0.68),
                .init(color: Self.earth.opacity(0.80), location: 0.80),
                .init(color: SkyTone.page, location: 0.93),
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    private static let dusk = Color(hex: 0x5A2348)
    private static let earth = Color(hex: 0x3A1F12)
}
