//
//  Pad.swift
//  salattracker
//
//  An iPad's screen is much wider than a phone's. What is on a page stays in the middle
//  there, at a width that is easy to read, while the sky behind it fills the screen. None
//  of this touches an iPhone, upright or on its side.
//

import SwiftUI
import UIKit

enum Pad {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad

    /// As wide as the list on the SalatStreaks page, so nothing jumps between the tabs.
    static let page: CGFloat = 600

    /// What the words call this device.
    static let device = isPad ? "iPad" : "phone"
}

extension View {
    /// In the middle and not too wide on an iPad; as it is on an iPhone.
    func padColumn(_ width: CGFloat = Pad.page) -> some View {
        frame(maxWidth: Pad.isPad ? width : nil)
            .frame(maxWidth: Pad.isPad ? .infinity : nil)
    }

    /// A top bar beside the close and resize buttons that an iPad's app has in a small window.
    @ViewBuilder
    func padWindowButtons() -> some View {
        if #available(iOS 26, *), Pad.isPad {
            containerCornerOffset(.leading, sizeToFit: true)
        } else {
            self
        }
    }

    /// A sheet is a window in the middle of an iPad, and the usual one is too low for what
    /// has to be seen at once. It is never higher than the screen.
    @ViewBuilder
    func padSheet(height: CGFloat) -> some View {
        if #available(iOS 18, *), Pad.isPad {
            presentationSizing(PadSheetSize(height: height))
        } else {
            self
        }
    }
}

@available(iOS 18, *)
private struct PadSheetSize: PresentationSizing {
    let height: CGFloat

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 540, height: height)
    }
}
