//
//  SkyPage.swift
//  salattracker
//
//  The pages with cards in front of the still dawn sky: the privacy policy, Settings and
//  the pages it opens. What's at the top stays there, and the cards scroll below it, so
//  nothing is ever behind a title or a star.
//

import SwiftUI

struct SkyScroll<Header: View, Content: View>: View {
    /// The cards fade out this far below the row at the top.
    var topFade: CGFloat = 11
    /// Room under the last card at the end of the page.
    var bottomRoom: CGFloat = 58
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    /// The bar at the bottom of an iPhone without a home button.
    @State private var homeBar: CGFloat = 0

    static var space: NamedCoordinateSpace { .named("sky.scroll") }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: 44)
            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, room)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(Self.space)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: topFade)
                    Color.black
                    // The cards sink into the dark at the bottom of the screen.
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(58, room + homeBar))
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .onGeometryChange(for: CGFloat.self) { min($0.safeAreaInsets.bottom, 34) } action: { homeBar = $0 }
        .background { AuthSky(dawn: PrivacyLook.dawn, isStill: true) }
    }

    private var room: CGFloat { max(bottomRoom, homeBar > 0 ? 0 : 16) }
}

/// A page with a round back button among a few stars, and a big title. When that has
/// scrolled away, a small one takes its place.
struct SkyPage<Detail: View, Content: View>: View {
    let title: String
    /// Between the title and the first card.
    var gap: CGFloat = 27
    let onBack: () -> Void
    /// A line right under the title.
    @ViewBuilder var detail: Detail
    @ViewBuilder var content: Content

    @State private var isScrolled = false

    var body: some View {
        SkyScroll {
            topBar
        } content: {
            VStack(spacing: gap) {
                bigTitle
                    .onGeometryChange(for: Bool.self) {
                        $0.frame(in: SkyScroll<EmptyView, EmptyView>.space).maxY < 26
                    } action: { isScrolled = $0 }
                    .padding(.horizontal, 8)
                content
            }
        }
        .accessibilityAction(.escape, onBack)
    }

    /// A little larger than on the login screens.
    private var bigTitle: some View {
        VStack(alignment: .leading, spacing: -5) {
            AuthHeading(text: title)
                .font(Theme.font(size: 38, .bold, relativeTo: .largeTitle))
                .foregroundStyle(AuthTone.text)
            detail
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var topBar: some View {
        ZStack {
            Text(title)
                .font(Theme.exactFont(size: 22, .semibold))
                .foregroundStyle(AuthTone.text)
                .capCentered(22)
                .opacity(isScrolled ? 1 : 0)
                .accessibilityHidden(true)   // the big one is still there for VoiceOver
            AuthBackButton(label: "Back", action: onBack)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 17)
        }
        .frame(height: 44)
        .padWindowButtons()
        .padColumn(640)   // above the cards
        .frame(maxWidth: .infinity)
        .background {
            // Only here, where the cards never are, and gone when the small title comes.
            StarField(count: 12, seed: 9, maxY: 1, opacity: 0.85,
                      textAreas: [CGRect(x: 0, y: 0, width: 0.2, height: 1)])
                .opacity(isScrolled ? 0 : 1)
                .accessibilityHidden(true)
        }
        .animation(.easeOut(duration: 0.2), value: isScrolled)
    }
}

extension SkyPage where Detail == EmptyView {
    init(title: String, gap: CGFloat = 27, onBack: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title: title, gap: gap, onBack: onBack, detail: { EmptyView() }, content: content)
    }
}
