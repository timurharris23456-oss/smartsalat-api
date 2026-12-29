//
//  TutorialPages.swift
//  salattracker
//
//  The tutorial's full pages, in front of the sky of the login and privacy pages: where
//  you are, the reminders and what friends see, and at the end two more things to try.
//  The four tips between them are in TutorialTips.
//
//  Apple's rules for the first two: our page comes first, "Continue" always leads to
//  Apple's own question, and there is no button to get around it. Whatever the answer is,
//  the tutorial goes on.
//

import CoreLocation
import SwiftUI

/// Puts the tutorial over the app: its tips over the real pages, and its own full pages
/// before and after them.
struct TutorialLayers: ViewModifier {
    @ObservedObject var onboarding: OnboardingCoordinator
    let auth: AuthManager
    let locationManager: LocationManager
    let store: PrayerStore

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(TourAnchorKey.self) { anchors in
                GeometryReader { geo in
                    if onboarding.isOnTips {
                        TipOverlay(onboarding: onboarding, anchors: anchors, proxy: geo)
                    }
                }
            }
            .overlay {
                if onboarding.isActive && !onboarding.isOnTips {
                    TutorialPages(onboarding: onboarding, auth: auth, locationManager: locationManager, store: store)
                }
            }
    }
}

struct TutorialPages: View {
    @ObservedObject var onboarding: OnboardingCoordinator
    @ObservedObject var auth: AuthManager
    @ObservedObject var locationManager: LocationManager
    @ObservedObject var store: PrayerStore

    var body: some View {
        ZStack {
            AuthSky(dawn: PrivacyLook.dawn)
            Group {
                switch onboarding.phase {
                case .location:
                    LocationStep(locationManager: locationManager, store: store, onNext: onboarding.next)
                case .notifications:
                    NotificationStep(auth: auth, store: store, onNext: onboarding.next)
                case .friends:
                    FriendsStep(auth: auth, streak: store.streak, today: store.record(for: Date()).fard,
                                onNext: onboarding.next)
                case .ready:
                    ReadyPage(onDone: onboarding.complete)
                case .inactive, .tips:
                    EmptyView()
                }
            }
            .transition(.opacity)
        }
        .announcesPage(onboarding.phase)
        .accessibilityAddTraits(.isModal)
        .transition(.opacity)
        // Right after signing up, the app doesn't know yet what friends see. The third page
        // shows it, so it is asked for while the first two are read.
        .task(id: onboarding.phase) {
            if auth.shownPrivacy == nil { await auth.refreshMe() }
        }
    }
}

// MARK: - The frame of a page

/// The steps at the top, a title with a line under it, and the button at the bottom,
/// which is always on the screen. What's between them scrolls when it doesn't fit.
struct TutorialPage<Content: View, Extra: View>: View {
    /// Which of the three steps this is.
    var step: Int?
    var logo: CGFloat?
    let title: String
    let detail: String
    let button: String
    var isWorking = false
    let action: () -> Void
    /// Gets the height between the clock and the button.
    @ViewBuilder var content: (CGFloat) -> Content
    /// Below the button. Its place is there on every page, so the button never moves.
    @ViewBuilder var extra: Extra

    @State private var height: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if let step { TutorialProgress(step: step).padding(.horizontal, 24).padding(.top, 6.5).padding(.bottom, 4) }
            ScrollView {
                VStack(spacing: 0) {
                    if let logo { AppLogo(size: logo).padding(.top, height * 0.115) }
                    heading
                    content(height)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 14)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 5)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                }
            }
            footer
        }
    }

    private var heading: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(Theme.font(size: logo == nil ? 37 : 42, .bold, relativeTo: .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(AuthTone.text)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.body)
                .lineSpacing(3)
                .foregroundStyle(AuthTone.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, logo == nil ? 21 : 9)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            AuthButton(title: button, isWorking: isWorking, action: action)
            ZStack { Color.clear; extra }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 52)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 480)
        .dynamicTypeSize(...SkyTone.largestType)
    }
}

extension TutorialPage where Extra == EmptyView {
    init(step: Int? = nil, logo: CGFloat? = nil, title: String, detail: String, button: String,
         isWorking: Bool = false, action: @escaping () -> Void, @ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.init(step: step, logo: logo, title: title, detail: detail, button: button, isWorking: isWorking,
                  action: action, content: content, extra: { EmptyView() })
    }
}

/// Three bars from edge to edge, gold up to this step.
private struct TutorialProgress: View {
    let step: Int
    private let steps = 3

    var body: some View {
        HStack(spacing: 7.5) {
            ForEach(1...steps, id: \.self) { index in
                Capsule().fill(index <= step ? AnyShapeStyle(Color(hex: 0xFBBE5C)) : AnyShapeStyle(.white.opacity(0.24)))
            }
        }
        .frame(maxWidth: 432)
        .frame(height: 5.5)
        .accessibilityElement()
        .accessibilityLabel("Step \(step) of \(steps)")
    }
}

// MARK: - 1. Where are you?

private struct LocationStep: View {
    @ObservedObject var locationManager: LocationManager
    @ObservedObject var store: PrayerStore
    let onNext: () -> Void

    /// Apple's question is on the screen.
    @State private var isAsking = false
    @State private var picksCity = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ZStack {
            if picksCity {
                SkyPage(title: "Pick a city", gap: 14, onBack: { picksCity = false }) {
                    CitySearchBox(onPick: use)
                }
                .scrollDismissesKeyboard(.interactively)
                .transition(.opacity)
            } else {
                page.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: picksCity)
        .announcesPage(picksCity)
        .onChange(of: locationManager.authorizationStatus) { _, status in
            guard isAsking, status != .notDetermined else { return }
            isAsking = false
            onNext()   // also after a no
        }
    }

    private var page: some View {
        TutorialPage(step: 1, title: "Where are you?", detail: "We use this for your prayer times and the Qibla.",
                     button: "Continue", action: ask) { height in
            VStack(spacing: 0) {
                Spacer(minLength: 20)
                PlacePicture(size: min(248, max(150, height * 0.39)))
                Spacer(minLength: 20)
                note
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
        } extra: {
            AuthLink("Pick a city instead", font: .callout) { picksCity = true }
        }
    }

    private var note: some View {
        // Very large text gets the whole width, below the icon.
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            PrivacyTile(look: .init(symbol: .system("checkmark.shield", size: 17), colors: PrivacyLook.green), size: 36)
            Text("We never get your location. Your \(Pad.device) calculates the times.")
                .font(.subheadline)
                .foregroundStyle(PrivacyLook.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .privacyCard(corner: AuthTone.corner)
        .accessibilityElement(children: .combine)
    }

    /// iOS asks only once. After that the answer is known, and it goes on.
    private func ask() {
        guard locationManager.authorizationStatus == .notDetermined else { return onNext() }
        isAsking = true
        locationManager.requestLocation()
    }

    private func use(_ city: City) {
        City.saveSelected(city)
        store.reloadPreferences()
        onNext()
    }
}

/// A pin in the middle of blue rings.
private struct PlacePicture: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x4B5CE0).opacity(0.42), Color(hex: 0x4B5CE0).opacity(0)],
                                     center: .center, startRadius: size * 0.42, endRadius: size * 0.72))
                .frame(width: size * 1.44, height: size * 1.44)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x5A67E6), Color(hex: 0x3B43B4), Color(hex: 0x23287A)],
                                     center: UnitPoint(x: 0.42, y: 0.28), startRadius: 0, endRadius: size * 0.78))
                .frame(width: size, height: size)
            ForEach([1, 0.838, 0.64, 0.436], id: \.self) { share in
                Circle().strokeBorder(Color(hex: 0x9FA8FF).opacity(share == 1 ? 0.45 : 0.38), lineWidth: 1)
                    .frame(width: size * share, height: size * share)
            }
            LineIcon.place.stroke(.white, style: StrokeStyle(lineWidth: size * 0.0155, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.178, height: size * 0.178)
                .frame(width: size * 0.345, height: size * 0.345)
                .background {
                    RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0xFFC765), Color(hex: 0xF5A33A)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: Color(hex: 0x14184F).opacity(0.5), radius: 12, y: 6)
                }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 2. Prayer reminders

private struct NotificationStep: View {
    @ObservedObject var auth: AuthManager
    let store: PrayerStore
    let onNext: () -> Void
    @State private var isAsking = false

    var body: some View {
        TutorialPage(step: 2, title: "Prayer reminders", detail: "We'll tell you when it's time.",
                     button: "Continue", isWorking: isAsking, action: ask) { height in
            VStack(spacing: 10) {
                ForEach(ExampleNotification.all) { NotificationCard(notification: $0) }
            }
            .padding(.top, min(46, max(20, height * 0.07)))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Examples")
        }
    }

    /// iOS asks only once. After that the answer is known, and it goes on.
    private func ask() {
        isAsking = true
        Task {
            switch await NotificationScheduler.shared.permission() {
            case .notAsked:
                if await auth.enableNotifications() { store.scheduleNotifications() }
            case .allowed where !OnboardingCoordinator.hasCompleted:
                // Allowed already, but the tutorial was left before its end.
                Task { await auth.enableNotifications() }
            case .allowed, .off:
                break
            }
            isAsking = false
            onNext()
        }
    }
}

/// Notifications as they come from the app, in their real words.
struct ExampleNotification: Identifiable {
    let id: Int
    let title: String
    let body: String
    let time: String

    /// The nudge is written on the server (`nudge` in app.py).
    static func nudge(from name: String, for prayer: Prayer) -> (title: String, body: String) {
        ("SmartSalat", "\(name) nudged you to pray \(prayer.displayName(friday: false)).")
    }

    static var all: [ExampleNotification] {
        let prayer = NotificationScheduler.words(for: Prayer.maghrib.displayName(friday: false))
        let nudge = nudge(from: "Yusuf", for: .asr)
        let reminder = StreakReminder(day: "", time: Date(), streak: 43)
        return [
            ExampleNotification(id: 1, title: prayer.title, body: prayer.body, time: "now"),
            ExampleNotification(id: 2, title: nudge.title, body: nudge.body, time: clock(15, 10)),
            ExampleNotification(id: 3, title: reminder.title, body: reminder.body, time: clock(21, 0)),
        ]
    }

    private static func clock(_ hour: Int, _ minute: Int) -> String {
        let time = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        return clockString(time, in: .current)
    }
}

private struct NotificationCard: View {
    let notification: ExampleNotification
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(alignment: type.isAccessibilitySize ? .top : .center, spacing: 11) {
            Image("LogoIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if type.isAccessibilitySize {
                    time
                    title
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        title.frame(maxWidth: .infinity, alignment: .leading)
                        time
                    }
                }
                Text(notification.body)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 13)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .background {
            let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
            shape.fill(.white.opacity(0.17)).overlay(shape.strokeBorder(.white.opacity(0.10), lineWidth: 1))
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        // The flame never stands alone on a line.
        Text(notification.title.replacingOccurrences(of: " 🔥", with: "\u{A0}🔥"))
            .font(.subheadline.weight(.bold)).foregroundStyle(.white)
    }

    private var time: some View {
        Text(notification.time).font(.footnote).foregroundStyle(.white.opacity(0.68)).fixedSize()
    }
}

// MARK: - 3. What friends see

private struct FriendsStep: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    let today: Set<Prayer>
    let onNext: () -> Void

    /// Only what was tapped here. Until then the page shows what was chosen before, or
    /// offers Full to someone new. It counts once they tap Continue.
    @State private var picked: FriendPrivacy?
    @State private var isSaving = false
    @State private var hasFailed = false

    var body: some View {
        TutorialPage(step: 3, title: FriendPrivacy.title, detail: "You can change this any time.",
                     button: "Continue", isWorking: isSaving, action: save) { height in
            VStack(spacing: 13) {
                ForEach(FriendPrivacy.allCases) { mode in
                    FriendsSeeCard(auth: auth, mode: mode, isChosen: (picked ?? auth.offeredPrivacy) == mode,
                                   streak: streak, today: today) {
                        withAnimation(Theme.quickMotion) { picked = mode }
                        hasFailed = false
                    }
                    .disabled(isSaving)
                }
                if hasFailed {
                    SettingProblem(text: "That couldn't be saved. Try again, or change it later in Settings.")
                }
            }
            .padding(.top, min(34, max(16, height * 0.05)))
        } extra: {
            if hasFailed { AuthLink("Go on without saving", font: .callout, action: onNext) }
        }
    }

    private func save() {
        guard let choice = auth.privacyToSave(picked) else { return onNext() }
        isSaving = true
        hasFailed = false
        Task {
            await auth.setFriendPrivacy(choice)
            isSaving = false
            hasFailed = auth.friendPrivacy != choice.rawValue
            if hasFailed { auth.errorMessage = nil } else { onNext() }
        }
    }
}

extension AuthManager {
    var offeredPrivacy: FriendPrivacy? { shownPrivacy == nil ? nil : .from(friendPrivacy) }

    /// What "Continue" has to send to the server, if anything: nothing when it is saved
    /// already, and nothing when nobody has picked or seen a choice.
    func privacyToSave(_ picked: FriendPrivacy?) -> FriendPrivacy? {
        guard let choice = picked ?? offeredPrivacy, friendPrivacy != choice.rawValue else { return nil }
        return choice
    }
}

// MARK: - The end

private struct ReadyPage: View {
    let onDone: () -> Void

    var body: some View {
        TutorialPage(logo: 120, title: "You're ready", detail: "Two more things you might like:",
                     button: "Go to my prayers", action: onDone) { height in
            VStack(spacing: 13) {
                PointCard(look: .init(symbol: .drawn(.widgets), colors: PrivacyLook.purple), title: "Add a widget",
                          detail: "See your prayers on your home screen.")
                PointCard(look: .init(symbol: .system("gearshape", size: 19), colors: PrivacyLook.blue), title: "Make it yours",
                          detail: "Change your city, method and more in Settings.")
            }
            .padding(.top, min(66, max(22, height * 0.1)))
        }
    }
}
