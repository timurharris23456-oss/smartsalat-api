//
//  PadLayoutTests.swift
//  salattrackerTests
//
//  An iPad has larger rings and a gold border only around the globe. On every iPhone
//  everything keeps the size it had before the iPad got its own.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class PadLayoutTests: XCTestCase {
    private let phones = [
        CGSize(width: 320, height: 568), CGSize(width: 375, height: 667), CGSize(width: 375, height: 812),
        CGSize(width: 393, height: 852), CGSize(width: 402, height: 874), CGSize(width: 420, height: 912),
        CGSize(width: 440, height: 956),
    ]
    private let pads = [
        CGSize(width: 744, height: 1133), CGSize(width: 820, height: 1180), CGSize(width: 834, height: 1210),
        CGSize(width: 1024, height: 1366), CGSize(width: 1032, height: 1376),
    ]

    /// Upright, and on its side with two columns.
    func testCalendarsOnIPhonesAreAsLargeAsBefore() {
        let upright = phones.map { min($0.width - 37, 480) }
        let onItsSide = phones.map { (min($0.height - 37, 760) - 14) / 2 }
        for card in upright + onItsSide {
            let k = min(1.3, max(0.8, card / 356))
            for (size, ring, tile) in [(RingLayout.Size.large, 40.0, 48.0), (.small, 33, 44)] {
                let layout = RingLayout(size, card: card)
                XCTAssertEqual(layout.ring, ring * k, accuracy: 0.001, "card \(card)")
                XCTAssertEqual(layout.tile, tile * min(1.15, k), accuracy: 0.001, "card \(card)")
            }
        }
    }

    func testTheRingOnIPhonesIsWhereItWas() {
        for size in phones + phones.map({ CGSize(width: $0.height, height: $0.width) }) {
            for top in [CGFloat(0), 20, 62] {
                let layout = StreaksLayout(size: size, top: top, bottom: 34)
                XCTAssertEqual(layout.k, min(1.3, max(0.72, min(size.width / 393, (size.height - top) / 793))), accuracy: 0.001)
                XCTAssertEqual(layout.belowRing, layout.ring.y + 120.5 * layout.k, accuracy: 0.001, "\(size)")
            }
        }
    }

    func testTheLargeCalendarStaysInItsCard() {
        for card in stride(from: CGFloat(480), through: 640, by: 20) {
            for size in [RingLayout.Size.large, .small] {
                let layout = RingLayout(size, card: card)
                XCTAssertLessThan(layout.selected, layout.column + 1.5, "the white circle stays in its column at \(card)")
                XCTAssertLessThan(layout.tile * 5, card - 60, "five prayers next to each other at \(card)")
            }
        }
    }

    /// In the middle, around the whole globe, and not from edge to edge.
    func testTheGoldBorderIsAroundTheGlobe() {
        for size in pads {
            let words = CGRect(x: 0, y: 70, width: size.width, height: 79)
            let room = CGRect(x: 0, y: words.maxY, width: size.width, height: size.height * 0.6)
            let globe = GlobeSpot(in: room.size, hint: false)
            let spots = TipSpots(.qibla, screen: size, cardTop: room.maxY + GlobeSpot.border) {
                [.qiblaWords: words, .qiblaGlobe: room][$0]
            }
            let edge = spots.lit[0].rect
            XCTAssertEqual(edge.midX, size.width / 2, accuracy: 0.01)
            XCTAssertLessThanOrEqual(edge.width, TipSpots.widestGlobe)
            XCTAssertGreaterThan(edge.width, globe.radius * 2 + 20, "\(size)")
            XCTAssertLessThan(edge.minY, words.minY)
        }
        for size in phones {
            let words = CGRect(x: 0, y: 70, width: size.width, height: 79)
            let edge = TipSpots(.qibla, screen: size, cardTop: 400) { [.qiblaWords: words][$0] }.lit[0].rect
            XCTAssertEqual(edge.minX, 12, accuracy: 0.01)
            XCTAssertEqual(edge.width, size.width - 24, accuracy: 0.01)
        }
    }
}
