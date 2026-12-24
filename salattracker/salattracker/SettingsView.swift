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
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .dynamic
    @AppStorage(SoundEffects.key) private var soundEffects = SoundEffects.isOnByDefault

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
                    TextField("Type a city, e.g. Springfield, Virginia", text: $cityQuery)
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
                Picker("Appearance", selection: $appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Label(mode.label, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Appearance")
            } footer: {
                Text("Dynamic follows the sun for your location — light after sunrise, dark after sunset.")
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
                Button("Change Password") { showChangePassword = true }
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(Theme.primary)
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
            ChangeDisplayNameSheet(auth: auth)
        }
        .sheet(isPresented: $showChangePassword) {
            ChangePasswordSheet(auth: auth)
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

/// Change the display name other users see (2–20 chars, not unique).
private struct ChangeDisplayNameSheet: View {
    @ObservedObject var auth: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var seeded = false

    private var canSave: Bool { DisplayName.isValid(text) && !isSaving }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Display name", text: $text)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                } header: {
                    Text("Display Name")
                } footer: {
                    Text(DisplayName.rule)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(Theme.font(.footnote)).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(action: save) {
                        HStack {
                            if isSaving { ProgressView() }
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Display Name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if !seeded { text = auth.displayName ?? ""; seeded = true }
            }
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await auth.updateDisplayName(DisplayName.normalized(text))
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

/// Change the account password (requires the current one; new one is 8+ chars).
private struct ChangePasswordSheet: View {
    @ObservedObject var auth: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var current = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var mismatch: Bool { !confirm.isEmpty && newPassword != confirm }
    private var canSave: Bool {
        !current.isEmpty && Password.isValid(newPassword) && newPassword == confirm && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Current password", text: $current)
                        .textContentType(.password)
                } header: {
                    Text("Current Password")
                }

                Section {
                    SecureField("New password", text: $newPassword)
                        .textContentType(.newPassword)
                    SecureField("Confirm new password", text: $confirm)
                        .textContentType(.newPassword)
                } header: {
                    Text("New Password")
                } footer: {
                    Text(Password.rule)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(Theme.font(.footnote)).foregroundStyle(.red)
                    }
                } else if mismatch {
                    Section {
                        Text("Passwords don't match.").font(Theme.font(.footnote)).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(action: save) {
                        HStack {
                            if isSaving { ProgressView() }
                            Text("Change Password")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Change Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await auth.changePassword(current: current, newPassword: newPassword)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

/// Account-deletion confirmation. The user must type "DELETE" before the
/// destructive action is enabled, guarding against accidental deletion.
private struct DeleteAccountSheet: View {
    @ObservedObject var auth: AuthManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirmation = ""

    /// The exact word the user must type to enable deletion.
    private let phrase = "DELETE"
    private var canDelete: Bool {
        confirmation.trimmingCharacters(in: .whitespaces) == phrase
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("This can't be undone", systemImage: "exclamationmark.triangle.fill")
                            .font(Theme.font(.subheadline, .semibold))
                            .foregroundStyle(.red)
                        Text("Deleting your account permanently removes your prayer history, streaks, and friends from our servers.")
                            .font(Theme.font(.subheadline))
                            .foregroundStyle(Theme.text.opacity(0.85))
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    TextField(phrase, text: $confirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                } header: {
                    Text("Type \(phrase) to confirm")
                }

                if let error = auth.errorMessage {
                    Section {
                        Text(error)
                            .font(Theme.font(.footnote))
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await auth.deleteAccount()
                            // On success the user is signed out and this screen is
                            // torn down anyway; if we're still signed in the delete
                            // failed, so keep the sheet open to show the error.
                            if !auth.isSignedIn { dismiss() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if auth.isWorking {
                                ProgressView()
                            } else {
                                Text("Delete My Account")
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canDelete || auth.isWorking)
                }
            }
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(auth.isWorking)
                }
            }
        }
    }
}
