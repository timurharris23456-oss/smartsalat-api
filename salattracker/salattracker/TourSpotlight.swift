//
//  TourSpotlight.swift
//  salattracker
//
//  Lets the tutorial light up something on the real pages. A view says what it is with
//  `.tourAnchor(.history)`; ContentView hands the places of all of them to TipOverlay.
//  They follow the view, wherever it is on this phone and at this text size.
//

import SwiftUI

/// What the tips can point at.
enum SpotlightID: Hashable {
    case row, circle        // the prayer to try out, and the circle on its right
    case history            // the History button
    case qiblaWords         // which way to turn, above the globe
    case qiblaGlobe         // the room for the globe, below or beside the words
    case qiblaExample       // there when the globe only shows how it works
    case flame              // the ring with my streak
    case invitation         // "Pray today to make it 6", close below the ring
    case addFriend          // the button at the top of SalatStreaks
}

/// Where each of them is.
struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [SpotlightID: Anchor<CGRect>] = [:]
    static func reduce(value: inout [SpotlightID: Anchor<CGRect>],
                       nextValue: () -> [SpotlightID: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// The tips can point at this view, or only while `active`, for example one row of
    /// a list. The view itself stays the same one when that changes.
    func tourAnchor(_ id: SpotlightID, active: Bool = true) -> some View {
        // Added to those of the views inside this one, not instead of them.
        transformAnchorPreference(key: TourAnchorKey.self, value: .bounds) { places, place in
            if active { places[id] = place }
        }
    }
}
