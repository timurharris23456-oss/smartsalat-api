//
//  StreakShareCard.swift
//  salattracker
//
//  A shareable 1080×1920 "story" image of the user's own prayer streak, built
//  with SwiftUI's ImageRenderer. Only the signed-in user's streak is shown —
//  no friends or their data. The card is always the dark design; the Share
//  button, preview and milestone prompt follow the app's light/dark theme.
//

import SwiftUI
import CoreImage

// MARK: - App Store link

enum AppInfo {
    /// The app's App Store URL (read from Info.plist, with a fallback).
    static var appStoreURL: String {
        (Bundle.main.object(forInfoDictionaryKey: "AppStoreURL") as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? "https://apps.apple.com/app/id6792150403"
    }
}

// MARK: - The story card (540×960 pt → 1080×1920 px at scale 2)

struct StreakShareCard: View {
    let streak: Int

    // Fixed dark palette (the card is always dark, matching the app's dark mode).
    private let bgTop = Color(hex: 0x1A1510)
    private let bgBottom = Color(hex: 0x0F0C08)
    private let amber = Color(hex: 0xF59E0B)
    private let text = Color(hex: 0xF6EFE6)
    private let subtle = Color(hex: 0xADA294)

    var body: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [amber.opacity(0.45), .clear],
                           center: .init(x: 0.5, y: 0.42), startRadius: 0, endRadius: 360)

            VStack(spacing: 0) {
                Spacer().frame(height: 56)

                // Logo + name
                HStack(spacing: 12) {
                    Image("LogoCard")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 46, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    Text("SmartSalat")
                        .font(Theme.font(size: 30, .bold))
                        .foregroundStyle(text)
                }

                Spacer()

                // Streak
                Text("🔥").font(.system(size: 132))
                Text("\(streak)")
                    .font(Theme.font(size: 128, .bold))
                    .foregroundStyle(amber)
                    .shadow(color: amber.opacity(0.4), radius: 24)
                Text("DAY STREAK")
                    .font(Theme.font(size: 26, .semibold))
                    .tracking(6)
                    .foregroundStyle(text.opacity(0.92))
                    .padding(.top, 2)

                Spacer().frame(height: 22)
                Text("Praying every day with SmartSalat")
                    .font(Theme.font(size: 21))
                    .foregroundStyle(subtle)
                    .multilineTextAlignment(.center)

                Spacer()

                // App Store call-to-action + QR
                VStack(spacing: 14) {
                    if let qr = Self.qrCode(from: AppInfo.appStoreURL) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 118, height: 118)
                            .padding(11)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text("Get SmartSalat on the App Store")
                        .font(Theme.font(size: 21, .semibold))
                        .foregroundStyle(text)
                    Text(AppInfo.appStoreURL)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(subtle)
                }

                Spacer().frame(height: 56)
            }
            .padding(.horizontal, 44)
        }
        .frame(width: 540, height: 960)
    }

    /// A crisp black-on-transparent QR code for `string` (shown on a white panel).
    static func qrCode(from string: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(string.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 18, y: 18))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Render to a 1080×1920 image

enum StreakShare {
    @MainActor
    static func render(streak: Int) -> UIImage? {
        let renderer = ImageRenderer(content: StreakShareCard(streak: streak))
        renderer.scale = 2            // 540×960 @2 = 1080×1920
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

/// A rendered image wrapped for `.sheet(item:)`.
struct ShareableImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

// MARK: - Preview sheet (shows the image, then opens the iOS share sheet)

struct StreakSharePreview: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var showActivity = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: Theme.shadow.opacity(0.25), radius: 16, y: 8)
                        .padding(.horizontal, 24)
                        .padding(.top, 8)

                    Button {
                        showActivity = true
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(Theme.font(.headline))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, 24)
                }
                .padding(.bottom, 20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Share your streak")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showActivity) {
                ActivityView(items: [image])
            }
        }
    }
}

/// Minimal UIActivityViewController wrapper — the system share sheet (Instagram,
/// TikTok, Messages, Save Image, …). No third-party SDKs.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Streak milestones

enum StreakMilestone {
    static let values = [7, 30, 100, 365]
    private static let key = "sharedStreakMilestones"

    /// The milestone `streak` just reached that hasn't been celebrated yet, if any.
    static func unseen(for streak: Int) -> Int? {
        guard values.contains(streak) else { return nil }
        let seen = Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
        return seen.contains(streak) ? nil : streak
    }

    static func markSeen(_ milestone: Int) {
        var seen = Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
        seen.insert(milestone)
        UserDefaults.standard.set(Array(seen), forKey: key)
    }
}
