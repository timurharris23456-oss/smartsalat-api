//
//  PrivacyPolicyView.swift
//  salattracker
//
//  The whole privacy policy, in the style of the login screens: one card for each
//  section, scrolling in front of a sky that stays where it is. Nothing scrolls behind
//  the title at the top, because the text ends below it.
//

import SwiftUI

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss
    /// The big title has scrolled away, so the small one takes its place.
    @State private var isScrolled = false

    private static let scroll = "policy"

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(spacing: 14) {
                    title
                        .onGeometryChange(for: Bool.self) {
                            $0.frame(in: .named(Self.scroll)).maxY < 26
                        } action: { isScrolled = $0 }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 13)
                    ForEach(PrivacyPolicy.sections, id: \.title) { PolicyCard(title: $0.title, text: $0.body) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, Self.fade)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(.named(Self.scroll))
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 11)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .background { AuthSky(dawn: PrivacyLook.dawn, isStill: true) }
        .accessibilityAction(.escape) { dismiss() }
    }

    /// The text sinks into the dark at the bottom of the screen. At the end of the page
    /// there is this much room below it.
    private static let fade: CGFloat = 58

    /// A little larger than on the login screens, and closer to its date.
    private var title: some View {
        VStack(alignment: .leading, spacing: -5) {
            AuthHeading(text: "Privacy Policy")
                .font(Theme.font(size: 38, .bold, relativeTo: .largeTitle))
                .foregroundStyle(AuthTone.text)
            Text("Effective \(PrivacyPolicy.effectiveDate)")
                .font(.callout)
                .foregroundStyle(AuthTone.subtle)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var topBar: some View {
        ZStack {
            Text("Privacy Policy")
                .font(Theme.exactFont(size: 22, .semibold))
                .foregroundStyle(AuthTone.text)
                .capCentered(22)
                .opacity(isScrolled ? 1 : 0)
                .accessibilityHidden(true)   // the big one is still there for VoiceOver
            AuthBackButton(label: "Back") { dismiss() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 17)
        }
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .background {
            // Only here, where the policy never is, and gone when the small title comes.
            StarField(count: 12, seed: 9, maxY: 1, opacity: 0.85,
                      textAreas: [CGRect(x: 0, y: 0, width: 0.2, height: 1)])
                .opacity(isScrolled ? 0 : 1)
                .accessibilityHidden(true)
        }
        .animation(.easeOut(duration: 0.2), value: isScrolled)
    }
}

extension View {
    /// The privacy policy over the whole screen, from wherever it is opened.
    func privacyPolicy(isPresented: Binding<Bool>) -> some View {
        fullScreenCover(isPresented: isPresented) { PrivacyPolicyView() }
    }
}

// MARK: - A section

private struct PolicyCard: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                PrivacyTile(look: PrivacyLook.of(section: title), size: 32)
                AuthHeading(text: title)
                    .font(Theme.font(.title3, .semibold))
                    .foregroundStyle(AuthTone.text)
                    .capCentered(20, relativeTo: .title3)
            }
            // The longest word still has to fit on a line.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            ForEach(Array(PrivacyPolicy.paragraphs(of: text).enumerated()), id: \.offset) { _, paragraph in
                PolicyParagraph(paragraph: paragraph)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacyCard(corner: 22)
    }
}

private struct PolicyParagraph: View {
    let paragraph: PrivacyPolicy.Paragraph
    /// Half the height of a small letter, where the dot belongs.
    @ScaledMetric(relativeTo: .callout) private var middle: CGFloat = 5

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if paragraph.isBullet {
                Circle()
                    .fill(AuthTone.link)
                    .frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + middle }
                    .accessibilityHidden(true)
            }
            Text(words)
                .font(.callout)
                .lineSpacing(3)
                .foregroundStyle(PrivacyLook.text)
                .tint(AuthTone.link)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var words: AttributedString {
        var lead = AttributedString(paragraph.lead)
        lead.font = .callout.weight(.semibold)
        lead.foregroundColor = AuthTone.text
        var rest = AttributedString(paragraph.rest)
        if let email = rest.range(of: PrivacyPolicy.email) {
            rest[email].link = URL(string: "mailto:\(PrivacyPolicy.email)")
            rest[email].font = .callout.weight(.semibold)
        }
        return lead + rest
    }
}

// MARK: - Look

/// The icons and colours of the two privacy pages.
struct PrivacyLook {
    enum Symbol: Equatable {
        case system(String, size: CGFloat = 16)
        /// Drawn here, because iOS has none in this shape.
        case drawn(LineIcon)
    }

    let symbol: Symbol
    let colors: [Color]

    /// The dawn is as far as on the picture: rose behind the lower third.
    static let dawn: CGFloat = 0.55
    static let text = Color.white.opacity(0.86)

    static let blue = [Color(hex: 0x7DADF8), Color(hex: 0x4F63D6)]
    static let purple = [Color(hex: 0xC18DF3), Color(hex: 0x7B4BCB)]
    static let green = [Color(hex: 0x58D5AD), Color(hex: 0x2B9775)]
    static let orange = [Color(hex: 0xF99E79), Color(hex: 0xDB553C)]

    static let sections: [String: PrivacyLook] = [
        "Overview": .init(symbol: .system("doc.text"), colors: green),
        "Information You Give Us": .init(symbol: .drawn(.person), colors: blue),
        "Information Collected Automatically": .init(symbol: .system("iphone"), colors: purple),
        "How We Use Your Information": .init(symbol: .system("gearshape"), colors: green),
        "Who Can See It": .init(symbol: .drawn(.friends), colors: purple),
        "Storage & Security": .init(symbol: .system("lock"), colors: blue),
        "Your Choices & Data Deletion": .init(symbol: .system("trash", size: 14.5), colors: orange),
        "Children's Privacy": .init(symbol: .system("figure.and.child.holdinghands"), colors: green),
        "Changes to This Policy": .init(symbol: .system("arrow.triangle.2.circlepath"), colors: blue),
        "Contact": .init(symbol: .drawn(.envelope), colors: orange),
    ]

    static func of(section title: String) -> PrivacyLook {
        sections[title] ?? .init(symbol: .system("doc.text"), colors: blue)
    }
}

/// A white icon on a small coloured square.
struct PrivacyTile: View {
    let look: PrivacyLook
    let size: CGFloat

    var body: some View {
        Group {
            switch look.symbol {
            case .system(let name, let points):
                Image(systemName: name).font(.system(size: points, weight: .medium))
            case .drawn(let icon):
                icon.stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                    .frame(width: 21, height: 21)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(LinearGradient(colors: look.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Icons drawn with one thin line, on a square of 24 by 24.
enum LineIcon: Shape {
    case place, person, friends, envelope

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch self {
        case .place:
            // A round head with a hole, coming to a point at the bottom.
            path.move(to: CGPoint(x: 4, y: 10))
            path.addArc(center: CGPoint(x: 12, y: 10), radius: 8, startAngle: .degrees(180), endAngle: .zero, clockwise: false)
            path.addCurve(to: CGPoint(x: 12, y: 22), control1: CGPoint(x: 20, y: 15.4), control2: CGPoint(x: 15.4, y: 19.4))
            path.addCurve(to: CGPoint(x: 4, y: 10), control1: CGPoint(x: 8.6, y: 19.4), control2: CGPoint(x: 4, y: 15.4))
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 9, y: 7, width: 6, height: 6))
        case .person:
            path.addEllipse(in: CGRect(x: 7.5, y: 3.5, width: 9, height: 9))
            path.move(to: CGPoint(x: 4, y: 20.5))
            path.addArc(center: CGPoint(x: 12, y: 20.5), radius: 8, startAngle: .degrees(180), endAngle: .zero, clockwise: false)
        case .friends:
            // One in front, and behind them the edge of another.
            path.addEllipse(in: CGRect(x: 5, y: 4, width: 8, height: 8))
            path.move(to: CGPoint(x: 2, y: 20))
            path.addArc(center: CGPoint(x: 9, y: 20), radius: 7, startAngle: .degrees(180), endAngle: .zero, clockwise: false)
            path.move(to: CGPoint(x: 16, y: 4.2))
            path.addArc(center: CGPoint(x: 15, y: 8), radius: 3.93, startAngle: .degrees(-75), endAngle: .degrees(75), clockwise: false)
            path.move(to: CGPoint(x: 18.4, y: 14.2))
            path.addQuadCurve(to: CGPoint(x: 22, y: 19.4), control: CGPoint(x: 21.5, y: 15.8))
        case .envelope:
            path.addRoundedRect(in: CGRect(x: 2, y: 4, width: 20, height: 16), cornerSize: CGSize(width: 2.6, height: 2.6))
            path.move(to: CGPoint(x: 2.8, y: 7))
            path.addLine(to: CGPoint(x: 10.9, y: 13.2))
            path.addQuadCurve(to: CGPoint(x: 13.1, y: 13.2), control: CGPoint(x: 12, y: 14))
            path.addLine(to: CGPoint(x: 21.2, y: 7))
        }
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 24, y: rect.height / 24))
    }
}

extension View {
    /// Dark glass: the sky shows through, and the text on it stays easy to read.
    func privacyCard(corner: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return background(Color(hex: 0x0C1129).opacity(0.64), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.09), lineWidth: 1))
    }
}

#Preview {
    PrivacyPolicyView()
}
