//
//  PrivacyAcceptView.swift
//  salattracker
//
//  What someone who is logged in sees when the privacy policy has a newer version than
//  the one they accepted: the four things that matter most, the whole policy one tap
//  away, and the button to agree. The app goes on when they do.
//

import SwiftUI

struct PrivacyAcceptView: View {
    let onAccept: () -> Void

    @State private var showsPolicy = false
    /// The room above the link and the button.
    @State private var height: CGFloat = 0
    /// Down to here there are stars, and no words.
    @State private var logoBottom: CGFloat = 0

    private static let page = "page"

    /// An iPhone SE. With a smaller logo all four cards fit there too.
    private var isShort: Bool { height > 0 && height < 570 }

    /// Short, but never more than the policy says, and all of it is what the app does.
    static let points: [(look: PrivacyLook, title: String, detail: String)] = [
        (.init(symbol: .drawn(.place), colors: PrivacyLook.blue),
         "We never get your location", "Your \(Pad.device) calculates prayer times."),
        (.init(symbol: .drawn(.friends), colors: PrivacyLook.purple),
         "Friends see what you share", "Your name, photo, streak and marked prayers. You can choose Streak only."),
        (.init(symbol: .system("checkmark.shield", size: 18), colors: PrivacyLook.green),
         "Your email stays private", "Your friends never see it."),
        (.init(symbol: .system("trash", size: 14.5), colors: PrivacyLook.orange),
         "Delete it any time", "Settings, then Delete Account."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 14)
                    AppLogo(size: isShort ? 62 : 87)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.frame(in: .named(Self.page)).maxY
                        } action: { logoBottom = $0 }
                    heading
                    VStack(spacing: 11) {
                        ForEach(Self.points, id: \.title) {
                            PointCard(look: $0.look, title: $0.title, detail: $0.detail)
                        }
                    }
                    .padding(.top, isShort ? 17 : 26)
                    // Four parts of the free room below, for one above the logo.
                    ForEach(0..<4, id: \.self) { _ in Spacer(minLength: 0) }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(alignment: .top) { stars }
                .coordinateSpace(.named(Self.page))
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .mask {
                // On a small phone or with large text it scrolls: away below the clock,
                // and away above the link.
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 5)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
            }
            footer
        }
        .background { AuthSky(dawn: PrivacyLook.dawn, isStill: true) }
        .privacyPolicy(isPresented: $showsPolicy)
    }

    /// Around the logo, never on it. They scroll away together with it.
    private var stars: some View {
        StarField(count: 30, seed: 3, maxY: 0.97, opacity: 0.85,
                  textAreas: [CGRect(x: 0.36, y: 0.12, width: 0.28, height: 0.88)])
            .frame(height: logoBottom)
            .accessibilityHidden(true)
    }

    private var heading: some View {
        VStack(spacing: 0) {
            Text("Your privacy")
                .font(Theme.font(size: 37, .bold, relativeTo: .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(AuthTone.text)
                .accessibilityAddTraits(.isHeader)
            Text("Please read and accept our Privacy Policy.")
                .font(.callout)
                .foregroundStyle(AuthTone.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
    }

    /// Always on the screen, whatever the size of the phone and the text.
    private var footer: some View {
        VStack(spacing: 6) {
            AuthLink("Read the full Privacy Policy", font: .callout, hasArrow: true) { showsPolicy = true }
            AuthButton(title: "I agree", action: onAccept)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
        .frame(maxWidth: 480)
        .dynamicTypeSize(...SkyTone.largestType)
    }
}

/// An icon with a title and what there is to say about it.
struct PointCard: View {
    let look: PrivacyLook
    let title: String
    let detail: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // Very large text gets the whole width, below the icon.
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 13))
        layout {
            PrivacyTile(look: look, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.callout.weight(.bold))
                    .foregroundStyle(AuthTone.text)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(PrivacyLook.text)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacyCard(corner: AuthTone.corner)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    PrivacyAcceptView {}
}
