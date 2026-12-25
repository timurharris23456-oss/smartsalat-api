import SwiftUI
import MapKit
import CoreLocation
import PhotosUI

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var onboarding: OnboardingCoordinator
    @EnvironmentObject private var store: PrayerStore
    // Stored in the shared App Group suite so the widget calculates prayer times
    // with the same method and madhab.
    @AppStorage("calcMethod", store: AppGroup.defaults) private var calcMethod = "northAmerica"
    @AppStorage("asrMadhab", store: AppGroup.defaults) private var asrMadhab = "standard"
    @AppStorage(SoundEffects.key) private var soundEffects = SoundEffects.isOnByDefault
    @AppStorage(SharedKeys.streakReminder, store: AppGroup.defaults) private var streakReminder = true
    /// Nil until iOS has answered.
    @State private var permission: NotificationScheduler.Permission?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var selectedCity = City.loadSelected()
    @State private var cityQuery = ""
    @State private var searchResults: [City] = []
    @State private var isSearching = false
    @State private var searchFailed = false
    @State private var showPrivacy = false
    @State private var showDeleteConfirm = false
    @State private var showChangeName = false
    @State private var showChangePassword = false
    @State private var avatarItem: PhotosPickerItem?

    private var avatarInitials: String {
        let letters = (auth.displayName ?? "").split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }

    /// Current friend-privacy mode; changing it saves to the backend.
    private var friendPrivacyBinding: Binding<FriendPrivacy> {
        Binding(
            get: { FriendPrivacy.from(auth.friendPrivacy) },
            set: { newValue in Task { await auth.setFriendPrivacy(newValue) } }
        )
    }

    private let methods: [(key: String, label: String)] = [
        ("northAmerica", "ISNA (North America)"),
        ("muslimWorldLeague", "Muslim World League"),
        ("egyptian", "Egyptian General Authority"),
        ("karachi", "Univ. of Islamic Sciences, Karachi"),
        ("ummAlQura", "Umm al-Qura (Makkah)"),
        ("dubai", "Dubai"),
        ("kuwait", "Kuwait"),
        ("qatar", "Qatar"),
        ("singapore", "Singapore"),
        ("turkey", "Diyanet (Turkey)"),
        ("tehran", "Tehran")
    ]

    var body: some View {
        Form {
            Section {
                Button {
                    selectedCity = nil
                    City.saveSelected(nil)
                    searchResults = []
                } label: {
                    HStack {
                        Label("Use My Location (GPS)", systemImage: "location.fill")
                        Spacer()
                        if selectedCity == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.green)
                        }
                    }
                }
                .foregroundStyle(.primary)

                if let city = selectedCity {
                    HStack {
                        Label(city.id, systemImage: "building.2.fill")
                        Spacer()
                        Image(systemName: "checkmark")
                            .foregroundStyle(.green)
                    }
                }

                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Type a city, e.g. Springfield, Virginia", text: $cityQuery,
                              prompt: .fieldHint("Type a city, e.g. Springfield, Virginia"))
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit(runSearch)
                    if isSearching {
                        ProgressView()
                    }
                }

                if searchFailed {
                    Text("No matches found — try adding the state or country.")
                        .font(Theme.font(.footnote))
                        .foregroundStyle(.secondary)
                }

                ForEach(searchResults) { result in
                    Button {
                        selectedCity = result
                        City.saveSelected(result)
                        searchResults = []
                        cityQuery = ""
                    } label: {
                        Label(result.id, systemImage: "mappin.circle")
                    }
                }
            } header: {
                Text("Location")
            } footer: {
                Text("Times follow your GPS location, or a city you set here. Type a city, press search, then tap a match.")
            }

            Section {
                Toggle(isOn: Binding(get: { streakReminder && !notificationsAreOff }, set: { streakReminder = $0 })) {
                    Label("Streak reminder", systemImage: "bell.badge.fill")
                }
                .tint(Theme.primary)
                .disabled(notificationsAreOff)
                if notificationsAreOff {
                    Button("Turn On Notifications", action: turnOnNotifications)
                        .foregroundStyle(Theme.primary)
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text(notificationsHint)
            }

            Section {
                Toggle(isOn: $soundEffects) {
                    Label("Sound effects", systemImage: "speaker.wave.2.fill")
                }
                .tint(Theme.primary)
            } header: {
                Text("Sound")
            } footer: {
                Text("A soft whoosh when your streak goes up. Haptics and prayer notifications stay as they are.")
            }

            Section {
                Picker("Calculation Method", selection: $calcMethod) {
                    ForEach(methods, id: \.key) { Text($0.label).tag($0.key) }
                }
            } header: {
                Text("Calculation")
            }

            Section {
                Picker("Asr Time", selection: $asrMadhab) {
                    Text("Standard (Shafi'i, Maliki, Hanbali)").tag("standard")
                    Text("Hanafi").tag("hanafi")
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Asr Time")
            } footer: {
                Text("Hanafi Asr is later than the standard time.")
            }

            Section {
                let hasPhoto = auth.avatarData != nil
                HStack(spacing: 16) {
                    AvatarView(initials: avatarInitials, imageData: auth.avatarData, size: 60)
                    VStack(alignment: .leading, spacing: 6) {
                        PhotosPicker(selection: $avatarItem, matching: .images) {
                            Text(hasPhoto ? "Change Photo" : "Add Photo")
                                .font(Theme.font(.subheadline, .semibold))
                                .foregroundStyle(Theme.primary)
                        }
                        if hasPhoto {
                            Button(role: .destructive) {
                                Task { await auth.removeAvatar() }
                            } label: {
                                Text("Remove Photo").font(Theme.font(.subheadline))
                            }
                        }
                    }
                    Spacer()
                    if auth.isWorking {
                        ProgressView()
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Profile Photo")
            }

            Section {
                Picker("Friend Privacy", selection: friendPrivacyBinding) {
                    ForEach(FriendPrivacy.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Friend Privacy")
            } footer: {
                Text(FriendPrivacy.from(auth.friendPrivacy).caption)
            }

            Section {
                HStack {
                    Label(auth.displayName ?? "—", systemImage: "person.fill")
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button("Change") { showChangeName = true }
                        .font(Theme.font(.subheadline, .semibold))
                        .foregroundStyle(Theme.primary)
                }
                HStack {
                    Label(auth.email ?? "—", systemImage: "envelope.fill")
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if auth.emailVerified {
                        Label("Verified", systemImage: "checkmark.seal.fill")
                            .font(Theme.font(.caption, .semibold))
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.green)
                    }
                }
                if auth.isAppleOnly {
                    // No password to change.
                    Label("You log in with Apple", systemImage: "apple.logo")
                        .foregroundStyle(Theme.text)
                } else {
                    Button("Change Password") { showChangePassword = true }
                        .font(Theme.font(.subheadline, .semibold))
                        .foregroundStyle(Theme.primary)
                }
            } header: {
                Text("Account")
            }

            Section {
                Button(role: .destructive) {
                    auth.signOut()
                } label: {
                    Text("Sign Out")
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    if auth.isWorking {
                        ProgressView()
                    } else {
                        Text("Delete Account")
                    }
                }
                .disabled(auth.isWorking)
            } footer: {
                Text("Deleting your account permanently removes your prayer history, streaks, and friends. This can't be undone.")
            }

            Section {
                Button {
                    onboarding.start()
                } label: {
                    HStack {
                        Label("Replay Tutorial", systemImage: "sparkles")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(Theme.font(.caption, .semibold))
                            .foregroundStyle(Theme.subtle)
                    }
                }
                .tint(Theme.text)
            } header: {
                Text("Help")
            } footer: {
                Text("Replay the welcome walkthrough and guided tour of the app.")
            }

            Section {
                Button {
                    showPrivacy = true
                } label: {
                    HStack {
                        Label("Privacy Policy", systemImage: "hand.raised.fill")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(Theme.font(.caption, .semibold))
                            .foregroundStyle(Theme.subtle)
                    }
                }
                .tint(Theme.text)
            } header: {
                Text("About")
            }
        }
        .navigationTitle("Settings")
        .onChange(of: streakReminder) { _, _ in store.refreshStreakReminder() }
        // Again after a visit to the iPhone's own settings.
        .task(id: scenePhase) { if scenePhase == .active { await checkPermission() } }
        .onChange(of: asrMadhab) { _, _ in
            // Apply the new Asr immediately: recomputes today's times, the NEXT
            // badge/countdown, and cancels + reschedules prayer notifications.
            store.reloadPreferences()
        }
        .onChange(of: calcMethod) { _, _ in store.reloadPreferences() }
        .onChange(of: avatarItem) { _, item in
            Task {
                if let item, let raw = try? await item.loadTransferable(type: Data.self),
                   let jpeg = ProfileImage.jpeg(from: raw) {
                    await auth.setAvatar(jpeg)
                }
            }
        }
        .sheet(isPresented: $showPrivacy) {
            NavigationStack {
                PrivacyPolicyView()
                    .navigationTitle("Privacy Policy")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .sheet(isPresented: $showDeleteConfirm) {
            DeleteAccountSheet(auth: auth)
        }
        .sheet(isPresented: $showChangeName) {
            ChangeNameSheet(auth: auth, streak: store.streak)
        }
        .sheet(isPresented: $showChangePassword) {
            ChangePasswordSheet(auth: auth)
        }
    }

    // MARK: Notifications

    private var notificationsAreOff: Bool { permission == .off || permission == .notAsked }

    private var notificationsHint: String {
        switch permission {
        case .off: "Notifications are off for SmartSalat. In Settings, tap Notifications and allow them."
        case .notAsked: "Notifications are off for SmartSalat."
        default: "One reminder in the evening if your streak is about to end and you haven't marked a prayer that day."
        }
    }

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

    private func runSearch() {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearching = true
        searchFailed = false
        Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = .address
            let response = try? await MKLocalSearch(request: request).start()
            var seen = Set<String>()
            searchResults = (response?.mapItems ?? [])
                .compactMap { cityResult(from: $0) }
                .filter { seen.insert($0.id).inserted }
            isSearching = false
            searchFailed = searchResults.isEmpty
        }
    }

    private func cityResult(from item: MKMapItem) -> City? {
        let coordinate: CLLocationCoordinate2D
        let cityName: String?
        let regionName: String?

        if #available(iOS 26, *) {
            coordinate = item.location.coordinate
            let address = item.addressRepresentations
            cityName = address?.cityWithContext
            regionName = address?.regionName
        } else {
            // Pre-iOS-26: MKMapItem.placemark (an MKPlacemark / CLPlacemark)
            // carries the same coordinate and address components synchronously.
            let placemark = item.placemark
            coordinate = placemark.coordinate
            cityName = placemark.locality
            regionName = placemark.country
        }

        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return City(
            name: cityName ?? item.name ?? cityQuery,
            country: regionName ?? "",
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timeZoneID: item.timeZone?.identifier ?? TimeZone.current.identifier
        )
    }
}
