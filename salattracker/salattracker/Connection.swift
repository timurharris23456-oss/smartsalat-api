//
//  Connection.swift
//  salattracker
//
//  Notices when the phone is connected again, so that whatever waited for the internet
//  goes on by itself.
//

import Combine
import Foundation
import Network

@MainActor
final class Connection: ObservableObject {
    static let shared = Connection()

    /// Goes up each time the internet is back.
    @Published private(set) var returns = 0
    private var wasOffline = false
    private let monitor = NWPathMonitor()

    /// `isWatching` is false only in tests.
    init(isWatching: Bool = true) {
        guard isWatching else { return }
        monitor.pathUpdateHandler = { path in
            let isOnline = path.status == .satisfied
            Task { @MainActor [weak self] in self?.changed(isOnline: isOnline) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    func changed(isOnline: Bool) {
        if isOnline, wasOffline { returns += 1 }
        wasOffline = !isOnline
    }
}
