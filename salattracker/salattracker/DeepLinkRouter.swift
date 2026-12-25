//
//  DeepLinkRouter.swift
//  salattracker
//
//  Routes widget deep links and tapped notifications into the app: the
//  SalatStreaks widget's "Add a friend" link (smartsalat://addfriend) opens the
//  Streaks tab and the add-friend sheet, the streak reminder the prayer page.
//

import SwiftUI
import Combine

@MainActor
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()

    /// Set when a widget asks to open the add-friend screen; ContentView switches
    /// to the Streaks tab and SalatStreaksView presents the sheet, then resets it.
    @Published var openAddFriend = false
    /// Set when the streak reminder is tapped; ContentView resets it.
    @Published var openPrayers = false

    func handle(_ url: URL) {
        guard url.scheme == AppGroup.urlScheme else { return }
        if url.host == "addfriend" {
            openAddFriend = true
        }
    }
}
