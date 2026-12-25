//
//  RankUpView.swift
//  salattracker
//
//  The full screen for a new rank, shown once, and the picture of the badge to share.
//  Everything on it is still; it only fades in and out.
//

import LinkPresentation
import SwiftUI
import UIKit

struct RankUpView: View {
    let rank: StreakRank
    let onDone: () -> Void

    @State private var isVisible = false
    @State private var share: ShareableImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let k = min(1.35, max(0.6, min(proxy.size.width / 393, proxy.size.height / 759)))
            ZStack {
                if verticalSizeClass == .compact {
                    HStack(spacing: 30) {
                        RankBadge(rank: rank, size: min(proxy.size.height * 0.72, 260))
                        VStack(spacing: 14) {
                            words(k: 0.8)
                            buttons
                        }
                        .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 24)
                } else {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0).frame(maxHeight: 105 * k)
                        RankBadge(rank: rank, size: 268 * k)
                        Spacer(minLength: 12).frame(maxHeight: 28 * k)
                        words(k: k)
                        RankPicture(flame: rank, size: 60 * k).padding(.top, 9 * k)
                        Spacer(minLength: 12)
                        buttons.padding(.bottom, 60 * k)
                    }
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                }
            }
            .scaleEffect(isVisible || reduceMotion ? 1 : 0.985)
        }
        .background { RankLight(rank: rank).ignoresSafeArea() }
        .opacity(isVisible ? 1 : 0)
        .dynamicTypeSize(...SkyTone.largestType)
        .presentationBackground(.clear)
        .onAppear { withAnimation(.easeInOut(duration: 0.7)) { isVisible = true } }
        .sensoryFeedback(.success, trigger: isVisible) { _, isVisible in isVisible }
        .sheet(item: $share) { ActivityView(items: [RankShareItem(rank: rank, image: $0.image)]).presentationDetents([.medium, .large]) }
    }

    private func words(k: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("NEW RANK")
                .font(.system(size: 13.4 * type, weight: .heavy))
                .tracking(2.4)
                .padding(.top, 1.5)
                .foregroundStyle(.white.opacity(0.88))
            Text(rank.name)
                .font(Theme.exactFont(size: 63.5 * k, .semibold))
                .foregroundStyle(LinearGradient(colors: [.white, Color(hex: 0xF4ECDF)], startPoint: .top, endPoint: .bottom))
                .fixedSize()
                .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
                .frame(height: 74 * k)
                .capCentered(63.5 * k)
                .padding(.top, -4 * k)
            Text("\(StreakWords.days(rank.days)) in a row, MashaAllah.\nYour flame has a new color.")
                .font(.system(size: 17 * type, weight: .semibold))
                .lineSpacing(4.5)
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 13 * k)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button("Share") {
                if let image = RankShareCard.render(rank) { share = ShareableImage(image: image) }
            }
            .buttonStyle(StreakButtonStyle(isGold: false, width: .infinity, height: 53.5, size: 17))
            Button("Continue", action: finish)
                .buttonStyle(StreakButtonStyle(width: .infinity, height: 53.5, size: 17))
        }
        .padding(.horizontal, 18.5)
    }

    private func finish() {
        guard isVisible else { return }
        withAnimation(.easeInOut(duration: 0.45)) { isVisible = false } completion: { onDone() }
    }
}

private struct RankBadge: View {
    let rank: StreakRank
    let size: CGFloat

    var body: some View {
        // The picture itself, not a copy made small: it is about this size.
        if let badge = rank.badge {
            Image(badge)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.32), radius: size * 0.055, y: size * 0.035)
                .accessibilityHidden(true)
        }
    }
}

/// The rank's sky with soft light around the badge.
private struct RankLight: View {
    let rank: StreakRank
    /// Where the light comes from, as a share of the height.
    var source: CGFloat = 0.35

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let look = StreakLook.of(rank)
        let isLow = verticalSizeClass == .compact
        let middle = isLow ? UnitPoint(x: 0.27, y: 0.5) : UnitPoint(x: 0.5, y: source)
        GeometryReader { proxy in
            let reach = hypot(proxy.size.width, proxy.size.height)
            ZStack {
                Rectangle().fill(LinearGradient(stops: [
                    .init(color: look.sky[0].mixed(0.10, look.sky[1]).color, location: 0),
                    .init(color: look.sky[1].mixed(0.42, look.sky[2]).color, location: 0.24),
                    .init(color: look.sky[2].mixed(0.10, look.glow).color, location: 0.50),
                    .init(color: look.sky[3].mixed(0.20, look.sky[2]).color, location: 0.68),
                    .init(color: look.sky[3].mixed(0.45, StreakLook.page).color, location: 0.84),
                    .init(color: look.sky[3].mixed(0.82, StreakLook.page).color, location: 1),
                ], startPoint: .top, endPoint: .bottom))
                rays(look, from: middle)
                    .blur(radius: 5)
                    .mask(RadialGradient(stops: [
                        .init(color: .clear, location: 0.10), .init(color: .black, location: 0.25),
                        .init(color: .black.opacity(0.8), location: 0.42), .init(color: .clear, location: 0.68),
                    ], center: middle, startRadius: 0, endRadius: reach))
                    // Gone before the buttons.
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.52), .init(color: .clear, location: 0.85)],
                                         startPoint: .top, endPoint: .bottom))
                RadialGradient(colors: [look.glow.color.opacity(0.34), .clear], center: middle,
                               startRadius: 0, endRadius: min(proxy.size.width, proxy.size.height) * 0.62)
                StarField(count: 70, seed: 23, maxY: 0.66, opacity: 0.75,
                          textAreas: isLow ? [] : [CGRect(x: 0.2, y: source - 0.13, width: 0.6, height: 0.26),
                                                   CGRect(x: 0.15, y: 0.52, width: 0.7, height: 0.2)])
            }
        }
        .accessibilityHidden(true)
    }

    private func rays(_ look: StreakLook, from middle: UnitPoint) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * middle.x, y: size.height * middle.y)
            let reach = hypot(size.width, size.height)
            let color = look.glow.mixed(0.62, Tint(hex: 0xFFE4B0)).color
            for index in 0..<22 {
                let angle = (Double(index) + 0.4) / 22 * 2 * .pi
                let half = 0.068
                var ray = Path()
                ray.move(to: center)
                for edge in [angle - half, angle + half] {
                    ray.addLine(to: CGPoint(x: center.x + sin(edge) * reach, y: center.y - cos(edge) * reach))
                }
                ray.closeSubpath()
                context.fill(ray, with: .color(color.opacity(0.27)))
            }
        }
    }
}

// MARK: - To share

/// The picture, with a name and a small preview at the top of the share sheet.
private final class RankShareItem: NSObject, UIActivityItemSource {
    let rank: StreakRank
    let image: UIImage

    init(rank: StreakRank, image: UIImage) {
        self.rank = rank
        self.image = image
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { image }

    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType type: UIActivity.ActivityType?) -> Any? { image }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = "\(rank.name) · \(StreakWords.days(rank.days)) in a row"
        metadata.iconProvider = NSItemProvider(object: RankArt.badge(rank, size: 60) ?? image)
        return metadata
    }
}

/// A 1080 × 1920 picture of the badge.
struct RankShareCard: View {
    let rank: StreakRank

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image("LogoCard")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text("SmartSalat").font(Theme.exactFont(size: 29, .bold)).capCentered(29)
            }
            .padding(.top, 62)
            Spacer()
            RankBadge(rank: rank, size: 316)
            Spacer().frame(height: 48)
            Text("NEW RANK")
                .font(.system(size: 18, weight: .bold))
                .tracking(4)
                .opacity(0.88)
            Text(rank.name)
                .font(Theme.exactFont(size: 86, .semibold))
                .frame(height: 104)
                .capCentered(50)
            Text("\(StreakWords.days(rank.days)) in a row, MashaAllah")
                .font(.system(size: 24, weight: .semibold))
                .opacity(0.92)
                .padding(.top, 18)
            Image(rank.flame)
                .resizable()
                .interpolation(.high)
                .frame(width: 84, height: 84)
                .padding(.top, 14)
            Spacer()
            Text("Get SmartSalat on the App Store")
                .font(.system(size: 18, weight: .semibold))
                .opacity(0.72)
                .padding(.bottom, 62)
        }
        .foregroundStyle(.white)
        .frame(width: 540, height: 960)
        .background { RankLight(rank: rank, source: 0.33) }
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    static func render(_ rank: StreakRank) -> UIImage? {
        let renderer = ImageRenderer(content: RankShareCard(rank: rank))
        renderer.scale = 2
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
