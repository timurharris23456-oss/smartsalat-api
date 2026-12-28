//
//  StreaksLayout.swift
//  salattracker
//
//  Where everything at the top of the SalatStreaks page sits. The numbers are those of
//  the design on a 393 x 852 screen; `k` makes them fit other screens. Plain numbers,
//  so the way from the big ring to the small card can be tested (StreaksLogicTests).
//

import CoreGraphics
import Observation

struct StreaksLayout: Equatable {
    /// The whole screen, also behind the status bar and the tab bar.
    let size: CGSize
    /// What the status bar and the tab bar take of it.
    let top: CGFloat
    let bottom: CGFloat
    /// The user's text size (1 = default).
    let type: CGFloat
    /// Whether the ring shrinks into a card that stays. On its side a phone is too low
    /// for that, and everything scrolls away together.
    let pins: Bool

    let k: CGFloat

    init(size: CGSize, top: CGFloat, bottom: CGFloat, type: CGFloat = 1, pins: Bool = true) {
        self.size = size
        self.top = top
        self.bottom = bottom
        self.type = type
        self.pins = pins
        // Only an iPad gets near the largest.
        k = min(1.6, max(0.72, min(size.width / 393, (size.height - top) / 793)))
    }

    // MARK: Columns

    /// On an iPad the list doesn't run from edge to edge.
    var column: CGFloat { min(size.width, 600) }
    var margin: CGFloat { (size.width - column) / 2 + 18.5 }
    var cardWidth: CGFloat { size.width - 2 * margin }

    // MARK: The full page

    var titleY: CGFloat { top + 21 }
    var ring: CGPoint { CGPoint(x: size.width / 2, y: titleY + 166 * k) }
    var ringRadius: CGFloat { 112 * k }
    var ringLine: CGFloat { 11 * k }
    var goalY: CGFloat { ring.y - 113 * k }
    var flame: CGPoint { CGPoint(x: size.width / 2, y: ring.y - 22 * k) }
    var flameSize: CGFloat { 166 * k }
    var numberY: CGFloat { ring.y + 60 * k }

    /// Below the ring: my rank, the week, then the list.
    /// A ring larger than on any phone keeps its small marks off the words.
    var belowRing: CGFloat { ring.y + 120.5 * k + max(0, k - 1.15) * 22 }
    var lineHeight: CGFloat { 32 * type }
    let weekGap: CGFloat = 5
    var weekHeight: CGFloat { 52 + 14.5 * type }
    let listGap: CGFloat = 20
    var listTop: CGFloat { belowRing + lineHeight + weekGap + weekHeight + listGap }

    // MARK: The small card

    var cardTop: CGFloat { titleY + 31 }
    var cardHeight: CGFloat { 63 * max(1, 0.4 + 0.6 * type) }
    var cardBottom: CGFloat { cardTop + cardHeight }
    /// Where the list ends up below the card.
    var smallListTop: CGFloat { cardBottom + 15 }

    /// How far to scroll until the ring has become the card.
    var travel: CGFloat { listTop - smallListTop }

    /// 0 for the full page, 1 for the small card.
    func progress(_ scrolled: CGFloat) -> CGFloat {
        pins && travel > 0 ? min(1, max(0, scrolled / travel)) : 0
    }

    /// Empty space after a list of this height, so that a list that needs scrolling
    /// can always be scrolled until the ring is small.
    func filler(listHeight: CGFloat) -> CGFloat {
        let room = size.height - bottom - listTop
        guard pins, listHeight > room else { return 0 }
        return max(0, travel - (listHeight - room))
    }

    /// Where a scroll comes to rest: never half way between the ring and the card.
    func rest(_ target: CGFloat) -> CGFloat {
        guard pins, target > 0, target < travel else { return target }
        return target < travel * 0.42 ? 0 : travel
    }
}

/// How far the page is scrolled. Only the views that move with it read this, so the
/// list isn't laid out again for every step.
@Observable
final class StreaksScroll {
    var offset: CGFloat = 0
}

/// From `a` to `b`.
func blend(_ a: CGFloat, _ b: CGFloat, _ share: CGFloat) -> CGFloat { a + (b - a) * share }

func blend(_ a: CGPoint, _ b: CGPoint, _ share: CGFloat) -> CGPoint {
    CGPoint(x: blend(a.x, b.x, share), y: blend(a.y, b.y, share))
}

/// 0 before `from`, 1 after `to`, and even in between.
func ramp(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    min(1, max(0, (value - from) / (to - from)))
}
