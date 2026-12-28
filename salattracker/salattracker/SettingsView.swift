//
//  SettingsView.swift
//  salattracker
//
//  Settings, in the style of the login screens: everything on one page, with a page of
//  its own for the profile, the location, the method and what friends see. It fits on a
//  normal iPhone and scrolls on a small one or with large text.
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var locationManager: LocationManager
    /// Where the prayer times are for, as the prayer page calls it.
    let placeName: String
    let onClose: () -> Void

    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var onboarding: OnboardingCoordinator
    @EnvironmentObject private var store: PrayerStore
    // Stored in the shared App Group suite so the widget calculates prayer times
    // with the same method and madhab.
    @AppStorage(SharedKeys.calcMethod, store: AppGroup.defaults) private var calcMethod = CalcMethod.standard.rawValue
    @AppStorage(SharedKeys.asrMadhab, store: AppGroup.defaults) private var asrMadhab = AsrTime.standard.rawValue
    @AppStorage(SoundEffects.key) private var soundEffects = SoundEffects.isOnByDefault
    @AppStorage(SharedKeys.streakReminder, store: AppGroup.defaults) private var streakReminder = true
    /// Nil until iOS has answered.
    @State private var permission: NotificationScheduler.Permission?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private enum Page: Hashable { case profile, location, method, friends }
    @State private var path: [Page] = []
    @State private var showPrivacy = false
    @State private var showLogOutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var hasNoMail = false
    /// How much of the page fits below the title.
    @State private var height: CGFloat = 0

    var body: some View {
        NavigationStack(path: $path) {
            page
                .background { SwipeBack() }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Page.self) { page in
                    Group {
                        switch page {
                        case .profile: YourProfilePage(auth: auth, streak: store.streak, onBack: back)
                        case .location: LocationPage(store: store, locationManager: locationManager, onBack: back)
                        case .method: MethodPage(store: store, onBack: back)
                        case .friends:
                            FriendsSeePage(auth: auth, streak: store.streak,
                                           today: store.record(for: Date()).fard, onBack: back)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
                }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: streakReminder) { _, _ in store.refreshStreakReminder() }
        // Apply the new Asr immediately: recomputes today's times, the NEXT
        // badge/countdown, and cancels + reschedules prayer notifications.
        .onChange(of: asrMadhab) { _, _ in store.reloadPreferences() }
        // Again after a visit to the iPhone's own settings.
        .task(id: scenePhase) { if scenePhase == .active { await checkPermission() } }
        .privacyPolicy(isPresented: $showPrivacy)
        .alert("Are you sure you want to log out?", isPresented: $showLogOutConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Log out", role: .destructive) { auth.signOut() }
        }
        .sheet(isPresented: $showDeleteConfirm) { DeleteAccountSheet(auth: auth) }
        .alert("No email app", isPresented: $hasNoMail) {
            Button("Copy address") { UIPasteboard.general.string = PrivacyPolicy.email }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Write to us at \(PrivacyPolicy.email).")
        }
    }

    private func open(_ page: Page) { path.append(page) }
    private func back() { if !path.isEmpty { path.removeLast() } }

    // MARK: - The page

    private var page: some View {
        SkyScroll(topFade: 7, bottomRoom: 3) {
            topBar
        } content: {
            VStack(spacing: 0) {
                profile.padding(.top, 7.5)
                section("Prayer times")
                SettingCard {
                    row(.location, "Location", value: placeName) { open(.location) }
                    SettingLine()
                    row(.method, "Method", value: CalcMethod.saved(calcMethod).shortName) { open(.method) }
                    SettingLine()
                    asrRow
                }
                section("App")
                SettingCard {
                    reminderRow
                    SettingLine()
                    toggle(.sound, "Sound effects", isOn: $soundEffects)
                    SettingLine()
                    row(.friends, FriendPrivacy.title, value: auth.shownPrivacy?.label ?? "—") { open(.friends) }
                }
                section("Help")
                SettingCard {
                    row(.tutorial, "Replay tutorial") { onboarding.start() }
                    SettingLine()
                    row(.contact, "Contact us", action: writeToUs)
                    SettingLine()
                    row(.policy, "Privacy Policy") { showPrivacy = true }
                }
                logOut.padding(.top, 14.5)
                delete
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .accessibilityAction(.escape, onClose)
    }

    /// A bit taller where there is room to spare, up to a large iPhone.
    private var rowHeight: CGFloat { min(51, max(46, 46 + (height - 44 - 715) / 9)) }

    private var topBar: some View {
        HStack {
            AuthHeading(text: "Settings")
                .font(Theme.exactFont(size: 38, .bold))
                .foregroundStyle(AuthTone.text)
                .capCentered(38)
            Spacer()
            AuthBackButton(label: "Close", symbol: "xmark", action: onClose)
        }
        .padding(.leading, 24)
        .padding(.trailing, 15)
        .frame(maxWidth: 640)
        .padWindowButtons()
        .frame(maxWidth: .infinity)
    }

    private func section(_ title: String) -> some View {
        SettingLabel(title)
            .padding(.top, 9)
            .frame(minHeight: 40)
    }

    private func row(_ look: PrivacyLook, _ title: String, value: String? = nil,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) { SettingRow(look, title, value: value, minHeight: rowHeight) }
            .buttonStyle(SettingPress())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }

    private func toggle(_ look: PrivacyLook, _ title: String, isOn: Binding<Bool>) -> some View {
        SettingRow(look: look, title: title, minHeight: rowHeight, trailing: 12) {
            Toggle(title, isOn: isOn).labelsHidden().tint(AuthTone.amber)
        }
    }

    // MARK: Profile

    private var profile: some View {
        Button { open(.profile) } label: { ProfileCard(auth: auth, streak: store.streak) }
            .buttonStyle(CardPress())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your profile")
            .accessibilityValue("\(auth.shownName ?? ""), \(StreakWords.days(store.streak)), \(StreakRank.earned(by: store.streak).name)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open(.profile) }
    }

    // MARK: Asr

    private var asrRow: some View {
        SettingRow(.asr, "Asr time", value: AsrTime.saved(asrMadhab).shortName, minHeight: rowHeight,
                   symbol: "chevron.up.chevron.down")
            .accessibilityHidden(true)
            .opensMenu {
                Picker("Asr time", selection: $asrMadhab) {
                    ForEach(AsrTime.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            .accessibilityLabel("Asr time")
            .accessibilityValue(AsrTime.saved(asrMadhab).shortName)
    }

    // MARK: Notifications

    /// While iOS has notifications turned off there can't be a reminder: the switch is
    /// off, and the row turns them on.
    @ViewBuilder private var reminderRow: some View {
        if notificationsAreOff {
            Button(action: turnOnNotifications) {
                SettingRow(look: .reminder, title: "Streak reminder",
                           note: Text("Notifications are off. ")
                               + Text("Turn on").fontWeight(.semibold).foregroundStyle(AuthTone.link),
                           minHeight: rowHeight, trailing: 12) {
                    Toggle("", isOn: .constant(false)).labelsHidden().disabled(true).allowsHitTesting(false)
                }
            }
            .buttonStyle(SettingPress())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Streak reminder")
            .accessibilityValue("Off. Notifications are off.")
            .accessibilityHint("Turns on notifications")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, turnOnNotifications)
        } else {
            toggle(.reminder, "Streak reminder", isOn: $streakReminder)
        }
    }

    private var notificationsAreOff: Bool { permission == .off || permission == .notAsked }

    private func checkPermission() async {
        let wereOff = notificationsAreOff
        permission = await NotificationScheduler.shared.permission()
        // iOS takes no notifications while they are off, so none are waiting.
        if wereOff, !notificationsAreOff { store.scheduleNotifications() }
    }

    private func turnOnNotifications() {
        if permission == .off {
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        } else {
            Task {
                await auth.enableNotifications()
                await checkPermission()
            }
        }
    }

    // MARK: Help

    private func writeToUs() {
        guard let mail = URL(string: "mailto:\(PrivacyPolicy.email)") else { return }
        openURL(mail) { isOpen in if !isOpen { hasNoMail = true } }
    }

    // MARK: Leaving

    private var logOut: some View {
        Button { showLogOutConfirm = true } label: {
            Text("Log out")
                .font(.body.weight(.semibold))
                .foregroundStyle(AuthTone.text)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 46)
                .privacyCard(corner: SettingTone.corner)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardPress())
    }

    private var delete: some View {
        Button { showDeleteConfirm = true } label: {
            Text("Delete account")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SettingTone.delete)
                .opacity(auth.isWorking ? 0.5 : 1)
                .padding(.horizontal, 20)
                .frame(minHeight: 34)
                // Room for a finger, without taking any on the page.
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .padding(.vertical, -5)
        }
        .buttonStyle(CardPress())
        .disabled(auth.isWorking)
        .padding(.top, 2)
    }
}

/// The photo, the name, and the streak with its rank.
private struct ProfileCard: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    @ScaledMetric(relativeTo: .subheadline) private var type: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var textSize

    private var rank: StreakRank { .earned(by: streak) }
    private var isLarge: Bool { textSize > .xLarge }

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        photo
                        Spacer()
                        edit
                    }
                    name
                    streakAndRank
                }
            } else {
                HStack(spacing: 12) {
                    photo
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        streakAndRank
                    }
                    Spacer(minLength: 0)
                    // Large text needs the room for the name and the rank.
                    if isLarge { SettingArrow() } else { edit }
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 9.5)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SettingTone.warm)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(colors: [SettingTone.gold.opacity(0.6), Color(hex: 0xC9A3E6).opacity(0.32)],
                                             startPoint: .leading, endPoint: .trailing), lineWidth: 1.2)
        }
        .privacyCard(corner: 22)
    }

    private var photo: some View { MyPhoto(auth: auth, size: 56) }

    private var name: some View {
        Text(auth.shownName ?? "—")
            .font(.title3.weight(.bold))
            .foregroundStyle(AuthTone.text)
            .lineLimit(isLarge ? 2 : 1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.leading)
    }

    private var streakAndRank: some View {
        HStack(spacing: 5) {
            Group { streak == 0 ? RankPicture(smoke: 19 * type, lift: 0.085) : RankPicture(flame: rank, size: 19 * type) }
                .offset(y: -1)
            Text("\(StreakWords.days(streak)) · \(rank.name)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let badge = RankPicture(badge: rank, size: 19 * type) { badge }
        }
    }

    private var edit: some View {
        HStack(spacing: 14) {
            Text("Edit")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AuthTone.link)
                .lineLimit(1)
                .fixedSize()
            SettingArrow()
        }
    }
}

/// My photo, or the first letter of my name, as friends see it.
struct MyPhoto: View {
    @ObservedObject var auth: AuthManager
    let size: CGFloat

    var body: some View {
        StreakAvatar(id: auth.username ?? "", name: auth.shownName ?? "", photo: auth.avatarData, size: size,
                     edge: .white.opacity(0.28), line: size > 60 ? 2 : 1.5)
    }
}

/// A card or a button sinks in a little when it's pressed.
struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(Theme.quickMotion, value: configuration.isPressed)
    }
}

extension AuthManager {
    /// My name. Without internet it isn't here yet, but the phone still knows it.
    var shownName: String? {
        if let displayName, !displayName.isEmpty { return displayName }
        guard isSignedIn, let saved = AppGroup.defaults.string(forKey: SharedKeys.displayName), !saved.isEmpty else { return nil }
        return saved
    }

    /// What friends see now, or nil while the server hasn't said it.
    var shownPrivacy: FriendPrivacy? {
        friendPrivacy == nil && !profileLoaded ? nil : .from(friendPrivacy)
    }
}

// MARK: - Swiping back

/// Keeps the swipe from the edge that goes back. iOS turns it off along with its own bar
/// at the top.
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Keeper { Keeper() }
    func updateUIViewController(_ keeper: Keeper, context: Context) {}

    final class Keeper: UIViewController, UIGestureRecognizerDelegate {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            navigationController.map { $0.viewControllers.count > 1 && $0.transitionCoordinator == nil } ?? false
        }
    }
}
