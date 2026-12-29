//
//  WidgetUpload.swift
//  salattracker
//
//  Tells the server about a prayer marked in a widget, without keeping the
//  widget waiting for the answer.
//

import Foundation

/// iOS draws a tapped widget again only once the tap has been dealt with. A server that is
/// slow, or just waking up, can take half a minute to answer. All that time the tap looked
/// as if it did nothing, and a second one took the mark away again.
actor WidgetUpload {
    static let shared = WidgetUpload()

    private var underWay: Task<Void, Never>?

    /// Starts `send` and waits for it, but not longer than `patience`. After that it goes on
    /// for as long as iOS lets the widget run. If it doesn't get through, the app sends the
    /// day again: it is already noted as unsynced.
    func run(patience: Duration = .seconds(1), _ send: @escaping @Sendable () async -> Void) async {
        // A newer tap brings the whole day with it. The older one must not arrive after it.
        let older = underWay
        older?.cancel()
        let upload = Task {
            await older?.value
            if !Task.isCancelled { await send() }
        }
        underWay = upload
        Self.keepRunning(until: upload)

        let (waiting, end) = AsyncStream.makeStream(of: Void.self)
        Task { await upload.value; end.finish() }
        Task { try? await Task.sleep(for: patience); end.finish() }
        for await _ in waiting {}
    }

    /// Asks iOS not to stop the widget in the middle of it.
    private nonisolated static func keepRunning(until upload: Task<Void, Never>) {
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Sending a marked prayer") { isOver in
            guard !isOver else { return upload.cancel() }
            let done = DispatchSemaphore(value: 0)
            Task { await upload.value; done.signal() }
            done.wait()
        }
    }
}
