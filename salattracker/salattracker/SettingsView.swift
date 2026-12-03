import SwiftUI
import MapKit
import CoreLocation
import PhotosUI

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var onboarding: OnboardingCoordinator
    @EnvironmentObject private var store: PrayerStore
    @AppStorage("calcMethod") private var calcMethod = "northAmerica"
    @AppStorage("asrMadhab") private var asrMadhab = "standard"
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .dynamic

    @State private var selectedCity = City.loadSelected()
    @State private var cityQuery = ""
    @State private var searchResults: [City] = []
    @State private var isSearching = false
    @State private var searchFailed = false
    @State private var showPrivacy = false
    @State private var showDeleteConfirm = false
    @State private var showChangeUsername = false
    @State private var avatarItem: PhotosPickerItem?

    private var avatarInitials: String {
        let letters = (auth.username ?? "").split(separator: " ").prefix(2).compactMap(\.first)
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
                    Text(auth.username ?? "—")
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button("Change") { showChangeUsername = true }
                        .font(Theme.font(.subheadline, .semibold))
                        .foregroundStyle(Theme.primary)
                }
            } header: {
                Text("Username")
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
            } header: {
                Text("Account")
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
        .sheet(isPresented: $showChangeUsername) {
            ChangeUsernameSheet(auth: auth)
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

/// Change-username flow: enter a new name (same rule as sign-up), with a live
/// availability check and a confirm step, then adopt the fresh token on success.
private struct ChangeUsernameSheet: View {
    @ObservedObject var auth: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var status: Status = .idle
    @State private var checkTask: Task<Void, Never>?
    @State private var showConfirm = false
    @State private var isChanging = false
    @State private var errorMessage: String?

    enum Status: Equatable {
        case idle, checking, available, unavailable(String)
    }

    private var normalized: String { Username.normalized(text) }
    private var canSubmit: Bool { status == .available && !isChanging }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Current", value: auth.username ?? "—")
                }

                Section {
                    TextField("New username", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                    statusRow
                } header: {
                    Text("New Username")
                } footer: {
                    Text(Username.rule)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(Theme.font(.footnote)).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        showConfirm = true
                    } label: {
                        HStack {
                            if isChanging { ProgressView() }
                            Text("Change Username")
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("Change Username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: text) { _, _ in scheduleCheck() }
            .confirmationDialog("Change your username to \(normalized)?",
                                isPresented: $showConfirm, titleVisibility: .visible) {
                Button("Change Username") { performChange() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your friends will see your new name.")
            }
        }
    }

    @ViewBuilder private var statusRow: some View {
        switch status {
        case .idle:
            EmptyView()
        case .checking:
            Label("Checking…", systemImage: "ellipsis")
                .font(Theme.font(.footnote)).foregroundStyle(Theme.subtle)
        case .available:
            Label("Available", systemImage: "checkmark.circle.fill")
                .font(Theme.font(.footnote)).foregroundStyle(Theme.accent)
        case .unavailable(let reason):
            Label(reason, systemImage: "xmark.circle.fill")
                .font(Theme.font(.footnote)).foregroundStyle(.red)
        }
    }

    /// Debounced availability check: validate the format locally, then ask the
    /// server. Ignores stale results if the text changed meanwhile.
    private func scheduleCheck() {
        errorMessage = nil
        checkTask?.cancel()
        let name = normalized
        if name.isEmpty { status = .idle; return }
        if name == (auth.username ?? "") {
            status = .unavailable("This is already your username"); return
        }
        if !Username.isValid(name) { status = .unavailable(Username.rule); return }
        status = .checking
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            let result = await auth.checkUsernameAvailable(name)
            if Task.isCancelled || normalized != name { return }
            if let result {
                status = result.available ? .available : .unavailable(result.reason ?? "Not available")
            } else {
                status = .unavailable("Couldn't check — try again")
            }
        }
    }

    private func performChange() {
        isChanging = true
        errorMessage = nil
        Task {
            do {
                try await auth.changeUsername(to: normalized)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isChanging = false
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
