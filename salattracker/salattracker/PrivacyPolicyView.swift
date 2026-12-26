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
                    AuthTitle("Privacy Policy", "Effective \(PrivacyPolicy.effectiveDate)")
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .onGeometryChange(for: Bool.self) {
                            $0.frame(in: .named(Self.scroll)).maxY < 26
                        } action: { isScrolled = $0 }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 10)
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

    private var topBar: some View {
        ZStack {
            Text("Privacy Policy")
                .font(Theme.exactFont(size: 20, .semibold))
                .foregroundStyle(AuthTone.text)
                .capCentered(20)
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
        case system(String)
        /// A map pin. iOS has none in this shape.
        case place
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
        "Information You Give Us": .init(symbol: .system("person"), colors: blue),
        "Information Collected Automatically": .init(symbol: .system("iphone"), colors: purple),
        "How We Use Your Information": .init(symbol: .system("gearshape"), colors: green),
        "Who Can See It": .init(symbol: .system("person.2"), colors: purple),
        "Storage & Security": .init(symbol: .system("lock"), colors: blue),
        "Your Choices & Data Deletion": .init(symbol: .system("trash"), colors: orange),
        "Children's Privacy": .init(symbol: .system("figure.and.child.holdinghands"), colors: green),
        "Changes to This Policy": .init(symbol: .system("arrow.triangle.2.circlepath"), colors: blue),
        "Contact": .init(symbol: .system("envelope"), colors: orange),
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
            case .system(let name):
                Image(systemName: name).font(.system(size: size * 0.45, weight: .medium))
            case .place:
                MapPin()
                    .stroke(style: StrokeStyle(lineWidth: size * 0.043, lineCap: .round, lineJoin: .round))
                    .frame(width: size * 0.37, height: size * 0.46)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(LinearGradient(colors: look.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A round head with a hole, coming to a point at the bottom.
private struct MapPin: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let head = CGPoint(x: rect.midX, y: rect.minY + r)
        var path = Path()
        path.addArc(center: head, radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: head.y + r * 0.72),
                      control2: CGPoint(x: rect.midX + r * 0.42, y: rect.maxY - r * 0.34))
        path.addCurve(to: CGPoint(x: rect.minX, y: head.y),
                      control1: CGPoint(x: rect.midX - r * 0.42, y: rect.maxY - r * 0.34),
                      control2: CGPoint(x: rect.minX, y: head.y + r * 0.72))
        path.closeSubpath()
        let hole = r * 0.38
        path.addEllipse(in: CGRect(x: head.x - hole, y: head.y - hole, width: hole * 2, height: hole * 2))
        return path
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
