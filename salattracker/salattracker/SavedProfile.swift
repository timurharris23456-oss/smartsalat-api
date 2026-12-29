//
//  SavedProfile.swift
//  salattracker
//
//  What this phone keeps about the account that is logged in, for when there is no
//  internet. All of it is one file per account in the app's own folders, and all of it
//  goes when they log out.
//

import Foundation

/// One file for one account. iOS keeps it locked until the phone is first unlocked.
struct AccountFile<Copy: Codable> {
    let account: String
    let folder: URL?

    private var file: URL? {
        // The account's id could be anything, so not as it is.
        let name = Data(account.utf8).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent("\(name).json")
    }

    func load() -> Copy? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Copy.self, from: data)
    }

    func save(_ copy: Copy) {
        guard let file, let folder, let data = try? JSONEncoder().encode(copy) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func forget() {
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}

/// The app's own folder for copies of what is on the server. iOS may empty it when the
/// phone is full, and doesn't back it up.
nonisolated func cachesFolder(_ name: String) -> URL? {
    try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        .appendingPathComponent(name, isDirectory: true)
}

/// My friend code, email, photo and what friends see, as the server last said them.
struct SavedProfile: Codable, Equatable {
    var friendCode: String?
    var email: String?
    var emailVerified = false
    var displayName: String?
    var photo: Data?
    /// What was chosen, and what friends see now (`AuthManager`).
    var friendPrivacy: String?
    var friendsSee: String?
    var hasPassword = true
    var usesApple = false

    static func file(of account: String) -> AccountFile<SavedProfile> {
        AccountFile(account: account, folder: cachesFolder("Profile"))
    }
}

/// A new account whose owner hasn't said yet what friends can see. Remembered here,
/// because a server from before 1.5 can't tell it from a choice.
struct OpenPrivacyChoice {
    let account: String

    private var key: String { "privacyChoiceOpen_\(account)" }
    var isOpen: Bool { UserDefaults.standard.bool(forKey: key) }
    func open() { UserDefaults.standard.set(true, forKey: key) }
    func close() { UserDefaults.standard.removeObject(forKey: key) }
}
