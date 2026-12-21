//
//  DeepLinkRouter.swift
//  salattracker
//
//  Routes widget deep links into the app. Currently just the SalatStreaks
//  widget's "Add a friend" link (smartsalat://addfriend), which opens the
//  Streaks tab and the add-friend sheet.
//

import SwiftUI
import Combine

@MainActor
final class DeepLinkRouter: ObservableObject {
    /// Set when a widget asks to open the add-friend screen; ContentView switches
    /// to the Streaks tab and SalatStreaksView presents the sheet, then resets it.
    @Published var openAddFriend = false

    func handle(_ url: URL) {
        guard url.scheme == AppGroup.urlScheme else { return }
        if url.host == "addfriend" {
            openAddFriend = true
        }
    }
}
