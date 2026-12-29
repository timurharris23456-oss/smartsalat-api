//
//  SettingsPages.swift
//  salattracker
//
//  The pages that Settings opens: your profile, the location, the calculation method and
//  what friends see.
//

import MapKit
import PhotosUI
import SwiftUI

// MARK: - Your profile

struct YourProfilePage: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    let onBack: () -> Void

    @State private var showChangeName = false
    @State private var showChangePassword = false
    @State private var showPhotos = false
    @State private var picked: PhotosPickerItem?
    @State private var photoFailed = false

    var body: some View {
        SkyPage(title: "Your profile", gap: 0, onBack: onBack) {
            VStack(spacing: 0) {
                photo.padding(.top, 29)
                changePhoto.padding(.top, 1)
                if let problem = photoFailed ? "That photo couldn't be opened. Try another one." : auth.errorMessage {
                    SettingProblem(text: problem).padding(.bottom, 4)
                }
                account.padding(.top, 14)
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil   // the same one can be picked again after removing it
            Task {
                let raw = try? await item.loadTransferable(type: Data.self)
                let jpeg = raw.flatMap { ProfileImage.jpeg(from: $0) }
                photoFailed = jpeg == nil
                if let jpeg { await auth.setAvatar(jpeg) }
            }
        }
        .onAppear { auth.errorMessage = nil }
        .sheet(isPresented: $showChangeName) { ChangeNameSheet(auth: auth, streak: streak) }
        .sheet(isPresented: $showChangePassword) { ChangePasswordSheet(auth: auth) }
    }

    // MARK: Photo

    private var photo: some View {
        MyPhoto(auth: auth, size: 124)
            .overlay {
                if auth.isWorking {
                    Circle().fill(.black.opacity(0.45))
                    ProgressView().controlSize(.large).tint(.white)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "camera")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AuthTone.onButton)
                    .frame(width: 38, height: 38)
                    .background(.white, in: Circle())
                    .background { Circle().fill(Color(hex: 0x151A45)).padding(-3) }
                    .accessibilityHidden(true)
            }
            .opensMenu { photoChoices }
            .disabled(auth.isWorking)
            .accessibilityLabel(auth.avatarData == nil ? "Add a profile photo" : "Change profile photo")
            .accessibilityValue(auth.isWorking ? "Loading" : "")
    }

    private var changePhoto: some View {
        Text(auth.avatarData == nil ? "Add photo" : "Change photo")
            .font(.callout.weight(.semibold))
            .foregroundStyle(AuthTone.link)
            .opacity(auth.isWorking ? 0.5 : 1)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .opensMenu { photoChoices }
            .disabled(auth.isWorking)
            .accessibilityHidden(true)   // the photo above does the same
    }

    @ViewBuilder private var photoChoices: some View {
        Button { showPhotos = true } label: { Label("Choose a photo", systemImage: "photo.on.rectangle") }
        if auth.avatarData != nil {
            Button(role: .destructive) {
                photoFailed = false
                Task { await auth.removeAvatar() }
            } label: {
                Label("Remove photo", systemImage: "trash")
            }
        }
    }

    // MARK: Account

    private var account: some View {
        SettingCard {
            Button { showChangeName = true } label: {
                SettingRow(.name, "Name", value: auth.shownName ?? "—", minHeight: 54)
            }
            .buttonStyle(SettingPress())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Name")
            .accessibilityValue(auth.shownName ?? "")
            .accessibilityHint("Changes your name")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showChangeName = true }
            SettingLine()
            email
            SettingLine()
            if auth.isAppleOnly {
                // No password to change.
                SettingRow(look: .apple, title: "You log in with Apple", minHeight: 56) { EmptyView() }
                    .accessibilityElement(children: .combine)
            } else {
                Button { showChangePassword = true } label: {
                    SettingRow(.password, "Change password", minHeight: 56)
                }
                .buttonStyle(SettingPress())
            }
        }
    }

    private var email: some View {
        HStack(spacing: 12) {
            PrivacyTile(look: .contact, size: 30)
            // A long address gets the whole width, and more lines if it needs them.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        emailTitle
                        address.lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    verified
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 10) {
                        emailTitle
                        Spacer(minLength: 0)
                        verified
                    }
                    address
                }
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }

    private var emailTitle: some View {
        Text("Email").font(.body.weight(.semibold)).foregroundStyle(AuthTone.text)
    }

    /// With Apple there may be none. A dash means that the server hasn't answered yet.
    private var address: some View {
        let text = auth.email ?? (auth.profileLoaded || auth.showsSavedProfile ? "No email" : "—")
        // Invisible places to break a long address. Otherwise iOS adds a hyphen that isn't in it.
        return Text(verbatim: auth.email == nil ? text : text.map(String.init).joined(separator: "\u{200B}"))
            .font(.subheadline)
            .foregroundStyle(SettingTone.value)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(text)
    }

    @ViewBuilder private var verified: some View {
        if auth.emailVerified {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color(hex: 0x08240F), AuthTone.good)
                    .accessibilityHidden(true)
                Text("Verified").foregroundStyle(AuthTone.good)
            }
            .font(.subheadline.weight(.semibold))
            .fixedSize()
        }
    }
}

// MARK: - Location

struct LocationPage: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var locationManager: LocationManager
    let onBack: () -> Void

    /// Counts the times a search was left for something else.
    @State private var stops = 0
    @Environment(\.openURL) private var openURL

    var body: some View {
        SkyPage(title: "Location", gap: 14, onBack: onBack) {
            VStack(spacing: 0) {
                myLocation
                if locationManager.isDenied { turnOn.padding(.top, 10) }
                SettingLabel("Or pick a city").padding(.top, 12).padding(.bottom, 2)
                if let city = store.selectedCity {
                    picked(city).padding(.bottom, 12)
                }
                CitySearchBox(stops: stops, onPick: use)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(Theme.motion, value: store.selectedCity)
    }

    // MARK: The one in use

    private var myLocation: some View {
        let isChosen = store.selectedCity == nil
        return Button(action: useMyLocation) {
            HStack(spacing: 13) {
                PrivacyTile(look: .gps, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use my location")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AuthTone.text)
                    Text(here)
                        .font(.subheadline)
                        .foregroundStyle(locationManager.isDenied ? AuthTone.error : SettingTone.value)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                ChoiceMark(isChosen: isChosen)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(minHeight: 76)
            .choiceCard(isChosen: isChosen)
        }
        .buttonStyle(CardPress())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var here: String {
        if locationManager.isDenied { return "Location is off" }
        return locationManager.localityName ?? (store.hasPreciseLocation ? "Your location" : "Locating…")
    }

    private func picked(_ city: City) -> some View {
        HStack(spacing: 13) {
            PrivacyTile(look: .location, size: 40)
            CityName(city: city)
            ChoiceMark(isChosen: true)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(minHeight: 76)
        .choiceCard(isChosen: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isSelected)
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    /// iOS won't tell the app where it is. Only the person can change that.
    private var turnOn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.selectedCity == nil
                 ? "Location is off for SmartSalat, so your prayer times may be for another place. Turn it on, or pick a city below."
                 : "Location is off for SmartSalat. To use it, turn it on in \(Pad.isPad ? "iPad" : "iPhone") Settings.")
                .font(.subheadline)
                .foregroundStyle(PrivacyLook.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            } label: {
                Text("Open \(Pad.isPad ? "iPad" : "iPhone") Settings")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(AuthTone.onButton)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(AuthTone.button, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(CardPress())
        }
        .padding(15)
        .privacyCard(corner: 22)
    }

    private func useMyLocation() {
        City.saveSelected(nil)
        store.reloadPreferences()
        locationManager.requestLocation()
        stops += 1
    }

    private func use(_ city: City) {
        City.saveSelected(city)
        store.reloadPreferences()
    }
}

/// A field to look for a city in, and what was found.
struct CitySearchBox: View {
    /// Another number ends the search.
    var stops = 0
    let onPick: (City) -> Void

    @State private var query = ""
    @State private var results: [City] = []
    @State private var isSearching = false
    @State private var searchFailed = false
    @State private var search: Task<Void, Never>?
    @FocusState private var focus: AuthField?

    var body: some View {
        VStack(spacing: 12) {
            AuthTextField(kind: .city, label: "City, e.g. Springfield, Virginia", text: $query, field: .city,
                          focus: $focus, problem: nil, submitLabel: .search, onSubmit: runSearch)
                .overlay(alignment: .trailing) {
                    if isSearching { ProgressView().tint(.white).padding(.trailing, 16) }
                }
            if searchFailed {
                SettingProblem(text: "No matches found. Try adding the state or country.")
            }
            if !results.isEmpty { found }
        }
        .animation(.easeOut(duration: 0.2), value: results)
        .onChange(of: stops) { stopSearching() }
    }

    private var found: some View {
        SettingCard {
            ForEach(results) { city in
                if city != results.first { SettingLine(start: 15) }
                Button { pick(city) } label: {
                    HStack(spacing: 12) {
                        CityName(city: city)
                        SettingArrow()
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SettingPress())
            }
        }
    }

    private func pick(_ city: City) {
        stopSearching()
        query = ""
        onPick(city)
    }

    private func stopSearching() {
        search?.cancel()
        results = []
        isSearching = false
        searchFailed = false
        focus = nil
    }

    private func runSearch() {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        search?.cancel()
        isSearching = true
        searchFailed = false
        search = Task {
            let found = await CitySearch.cities(for: words)
            guard !Task.isCancelled else { return }
            results = found
            isSearching = false
            searchFailed = found.isEmpty
        }
    }
}

/// "Springfield", and under it "VA, United States".
private struct CityName: View {
    let city: City

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(city.parts.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(AuthTone.text)
            if !city.parts.region.isEmpty {
                Text(city.parts.region).font(.subheadline).foregroundStyle(SettingTone.value)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension City {
    /// The city by itself, and where it is. Apple's names of cities can come with the
    /// state: "Springfield, VA".
    var parts: (name: String, region: String) {
        guard let comma = name.firstIndex(of: ",") else { return (name, country) }
        let state = name[name.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        return (String(name[..<comma]), [state, country].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// Finds cities with Apple Maps.
enum CitySearch {
    static func cities(for query: String) async -> [City] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .address
        let response = try? await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        return (response?.mapItems ?? [])
            .compactMap { city(from: $0, query: query) }
            .filter { seen.insert($0.id).inserted }
    }

    private static func city(from item: MKMapItem, query: String) -> City? {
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
            name: cityName ?? item.name ?? query,
            country: regionName ?? "",
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timeZoneID: item.timeZone?.identifier ?? TimeZone.current.identifier
        )
    }
}

// MARK: - Method

struct MethodPage: View {
    @ObservedObject var store: PrayerStore
    let onBack: () -> Void
    @AppStorage(SharedKeys.calcMethod, store: AppGroup.defaults) private var calcMethod = CalcMethod.standard.rawValue

    var body: some View {
        SkyPage(title: "Method", gap: 14, onBack: onBack) {
            VStack(spacing: 8) {
                ForEach(CalcMethod.allCases) { method in
                    let isChosen = method == .saved(calcMethod)
                    Button {
                        withAnimation(Theme.quickMotion) { calcMethod = method.rawValue }
                    } label: {
                        HStack(spacing: 12) {
                            Text(method.label)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(AuthTone.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ChoiceMark(isChosen: isChosen, showsEmpty: false)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 8)
                        .frame(minHeight: 48)
                        .choiceCard(isChosen: isChosen, corner: 17)
                    }
                    .buttonStyle(CardPress())
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        // New times, notifications and widgets right away.
        .onChange(of: calcMethod) { _, _ in store.reloadPreferences() }
    }
}

/// The ways to calculate the prayer times. The raw values are what is saved on the phone
/// and what `PrayerTimeService` reads, so they must never change.
enum CalcMethod: String, CaseIterable, Identifiable {
    case northAmerica, muslimWorldLeague, egyptian, karachi, ummAlQura, dubai, kuwait, qatar, singapore, turkey, tehran

    static let standard = CalcMethod.northAmerica
    var id: String { rawValue }

    /// The times are calculated with the standard one for anything else that was saved.
    static func saved(_ value: String) -> CalcMethod { CalcMethod(rawValue: value) ?? standard }

    var label: String {
        switch self {
        case .northAmerica: "ISNA (North America)"
        case .muslimWorldLeague: "Muslim World League"
        case .egyptian: "Egyptian General Authority"
        case .karachi: "Univ. of Islamic Sciences, Karachi"
        case .ummAlQura: "Umm al-Qura (Makkah)"
        case .dubai: "Dubai"
        case .kuwait: "Kuwait"
        case .qatar: "Qatar"
        case .singapore: "Singapore"
        case .turkey: "Diyanet (Turkey)"
        case .tehran: "Tehran"
        }
    }

    /// For the row in Settings.
    var shortName: String {
        switch self {
        case .northAmerica: "ISNA"
        case .egyptian: "Egyptian"
        case .karachi: "Karachi"
        case .ummAlQura: "Umm al-Qura"
        case .turkey: "Diyanet"
        case .muslimWorldLeague, .dubai, .kuwait, .qatar, .singapore, .tehran: label
        }
    }
}

/// When Asr starts. The raw values are saved, like the ones of `CalcMethod`.
enum AsrTime: String, CaseIterable, Identifiable {
    case standard, hanafi

    var id: String { rawValue }

    static func saved(_ value: String) -> AsrTime { AsrTime(rawValue: value) ?? .standard }

    var label: String {
        switch self {
        case .standard: "Standard (Shafi'i, Maliki, Hanbali)"
        case .hanafi: "Hanafi (later)"
        }
    }

    var shortName: String {
        switch self {
        case .standard: "Standard"
        case .hanafi: "Hanafi"
        }
    }
}

// MARK: - What friends see

struct FriendsSeePage: View {
    @ObservedObject var auth: AuthManager
    let streak: Int
    /// The prayers I marked today.
    let today: Set<Prayer>
    let onBack: () -> Void
    @State private var saving: FriendPrivacy?

    var body: some View {
        SkyPage(title: FriendPrivacy.title, gap: 14, onBack: onBack) {
            VStack(spacing: 14) {
                ForEach(FriendPrivacy.allCases) { mode in
                    FriendsSeeCard(auth: auth, mode: mode, isChosen: auth.shownPrivacy == mode,
                                   isSaving: saving == mode, streak: streak, today: today) { choose(mode) }
                        .disabled(saving != nil)
                }
                if let problem = auth.errorMessage { SettingProblem(text: problem) }
            }
        }
        .animation(Theme.quickMotion, value: auth.friendPrivacy)
        .onAppear { auth.errorMessage = nil }
    }

    /// Saved on the server first, which is what decides what friends get.
    private func choose(_ mode: FriendPrivacy) {
        guard saving == nil, mode != auth.shownPrivacy else { return }
        saving = mode
        auth.errorMessage = nil
        Task {
            await auth.setFriendPrivacy(mode)
            saving = nil
        }
    }
}

/// One of the two to choose from, with my row as it is for a friend.
struct FriendsSeeCard: View {
    @ObservedObject var auth: AuthManager
    let mode: FriendPrivacy
    let isChosen: Bool
    var isSaving = false
    let streak: Int
    /// The prayers I marked today.
    let today: Set<Prayer>
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(mode.label)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AuthTone.text)
                        Text(mode.detail)
                            .font(.callout)
                            .lineSpacing(2)
                            .foregroundStyle(.white.opacity(0.78))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ChoiceMark(isChosen: isChosen, isSaving: isSaving).padding(.top, -3)
                }
                preview
            }
            .padding(15)
            .padding(.top, 4)
            .choiceCard(isChosen: isChosen)
        }
        .buttonStyle(CardPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(mode.label). \(mode.detail)")
        .accessibilityValue(mode == .full ? StreakWords.prayed(today) : "")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }

    private var preview: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                MyPhoto(auth: auth, size: 35)
                name.lineLimit(1)
                Spacer(minLength: 0)
                if mode == .full { TodayChecks(prayed: today, size: 14) }
                flame
            }
            HStack(spacing: 9) {
                MyPhoto(auth: auth, size: 35)
                VStack(alignment: .leading, spacing: 5) {
                    name.lineLimit(2).multilineTextAlignment(.leading)
                    // A little higher than its line, so that the card stays as high as the other one.
                    if mode == .full { TodayChecks(prayed: today, size: 14).frame(height: 10) }
                }
                Spacer(minLength: 0)
                flame
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 50)
        .background(Color(hex: 0x0D0A1E).opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var name: some View {
        Text(auth.shownName ?? "You")
            .font(.callout.weight(.semibold))
            .foregroundStyle(AuthTone.text)
    }

    private var flame: some View {
        HStack(spacing: 3) {
            Group { streak == 0 ? RankPicture(smoke: 22, lift: 0.085) : RankPicture(flame: .earned(by: streak), size: 22) }
                .offset(y: -1)
            Text(StreakWords.number(streak))
                .font(.body.weight(.bold))
                .foregroundStyle(AuthTone.text)
                .fixedSize()
        }
        .padding(.leading, 3)
    }
}
