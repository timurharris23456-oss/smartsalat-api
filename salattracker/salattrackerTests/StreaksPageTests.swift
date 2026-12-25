//
//  StreaksPageTests.swift
//  salattrackerTests
//
//  The SalatStreaks page laid out in a window: it can be scrolled exactly as far as the
//  ring needs to become the small card, with a short list and with a long one.
//

import SwiftUI
import XCTest
@testable import salattracker

@MainActor
final class StreaksPageTests: XCTestCase {
    private var window: UIWindow!

    override func tearDown() {
        window?.isHidden = true
        window = nil
    }

    private var size = CGSize(width: 393, height: 852)

    private func scrollView(friends count: Int) async throws -> UIScrollView {
        let server = FakeFriends()
        server.list = (0..<count).map {
            StreakEntry(id: "f\($0)", name: "friend \($0)", streak: count - $0, completedToday: [.fajr])
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("StreaksPageTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = StreaksModel(service: server, account: "page", folder: folder, now: StreakTest.day(24, 17))
        await model.load(now: StreakTest.day(24, 17))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "StreaksPageTests"))
        defaults.removePersistentDomain(forName: "StreaksPageTests")
        let page = StreaksPage(records: StreakTest.run(43, endingOn: StreakTest.day(24)), now: StreakTest.day(24, 17),
                               moment: .current(.maghrib, ends: StreakTest.day(24, 18, 25)), model: model,
                               myName: "Me", myPhoto: nil, myCode: "583267",
                               memory: StreakMemory(account: "page", defaults: defaults),
                               isUncovered: false, opensFriends: .constant(false), onMark: { _ in })
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 77) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: page)
        window.isHidden = false
        window.layoutIfNeeded()
        try await Task.sleep(for: .seconds(0.4))
        window.layoutIfNeeded()
        func find(_ view: UIView) -> UIScrollView? {
            (view as? UIScrollView) ?? view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(window))
    }

    /// The layout the page works out for itself in this window.
    private func layout(_ scroll: UIScrollView) -> StreaksLayout {
        StreaksLayout(size: size, top: scroll.adjustedContentInset.top,
                      bottom: scroll.adjustedContentInset.bottom)
    }

    private func reach(_ scroll: UIScrollView) -> CGFloat {
        scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom - scroll.bounds.height
    }

    func testTheRingCanAlwaysBecomeTheCard() async throws {
        for count in [5, 8, 50] {
            let scroll = try await scrollView(friends: count)
            let layout = layout(scroll)
            XCTAssertGreaterThanOrEqual(reach(scroll), layout.travel - 1, "\(count) friends")
        }
    }

    func testTheListFillsExactlyTheScreen() async throws {
        let scroll = try await scrollView(friends: 5)
        XCTAssertEqual(scroll.convert(scroll.bounds, to: nil), CGRect(origin: .zero, size: size))
        XCTAssertGreaterThanOrEqual(scroll.adjustedContentInset.bottom, 77, "the last row can be scrolled above the tab bar")
    }

    func testOnSmallAndLargePhones() async throws {
        for size in [CGSize(width: 375, height: 667), CGSize(width: 440, height: 956)] {
            self.size = size
            for count in [5, 50] {
                let scroll = try await scrollView(friends: count)
                XCTAssertGreaterThanOrEqual(reach(scroll), layout(scroll).travel - 1, "\(count) friends at \(size)")
                XCTAssertEqual(scroll.contentSize.width, size.width, accuracy: 0.5, "nothing sticks out to the side")
            }
        }
    }

    func testAShortListOnlyScrollsAsFarAsTheCard() async throws {
        let scroll = try await scrollView(friends: 5)
        XCTAssertEqual(reach(scroll), layout(scroll).travel, accuracy: 1)
    }
}
