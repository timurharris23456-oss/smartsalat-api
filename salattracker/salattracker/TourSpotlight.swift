//
//  TourSpotlight.swift
//  salattracker
//
//  Lets the onboarding tour spotlight a real on-screen element. A view tags
//  itself with `.tourAnchor(.someID)`; an ancestor reads the collected frames
//  via `TourAnchorKey` and draws a dimmed scrim with a cut-out over the tagged
//  element. Using anchor preferences keeps the spotlight glued to the live view
//  wherever it ends up on screen.
//

import SwiftUI

/// The elements the guided tour can point at.
enum SpotlightID: Hashable {
    case ayah          // Personal Ayah card
    case streak        // Streak flame hero
    case prayer        // A prayer card (marking, Fard vs Sunnah)
    case qibla         // Qibla compass
    case addFriend     // SalatStreaks add-friend button
    case settings      // Settings gear button
}

/// Collects the frame of every tagged element, keyed by its SpotlightID.
struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [SpotlightID: Anchor<CGRect>] = [:]
    static func reduce(value: inout [SpotlightID: Anchor<CGRect>],
                       nextValue: () -> [SpotlightID: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Mark this view as a tour spotlight target.
    func tourAnchor(_ id: SpotlightID) -> some View {
        anchorPreference(key: TourAnchorKey.self, value: .bounds) { [id: $0] }
    }

    /// Mark this view as a tour spotlight target only when `active` (handy
    /// inside a ForEach, e.g. tag just the first item).
    @ViewBuilder
    func tourAnchor(_ id: SpotlightID, active: Bool) -> some View {
        if active { tourAnchor(id) } else { self }
    }
}
