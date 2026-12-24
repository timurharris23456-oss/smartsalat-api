//
//  QiblaPreviewHarness.swift
//  salattracker
//
//  DEBUG-only. Shows the Qibla page without signing in and with a made-up compass,
//  which the simulator doesn't have. Not compiled into release builds.
//
//  Launch with `-QIBLA_PREVIEW 1`, plus optionally:
//    -QIBLA_LEFT 64          how many degrees are left to turn (below 0: to the left)
//    -QIBLA_LAT 40.71 -QIBLA_LON -74.0 -QIBLA_CITY "New York"
//    -QIBLA_ACCURACY 5       how far off the compass may be, in degrees
//    -QIBLA_SWEEP 1          turns from there to the Qibla and past it, over and over
//    -QIBLA_ACCESS 0…2       location not asked for, denied, or granted
//    -QIBLA_SILENT 1         a compass that says nothing
//

#if DEBUG
import CoreLocation
import SwiftUI

struct QiblaPreviewHarness: View {
    @State private var selectedTab: AppTab = .qibla
    @State private var compass: QiblaCompass
    private let path: QiblaPath

    init() {
        let path = QiblaPath(latitude: Self.number("QIBLA_LAT", or: 40.71), longitude: Self.number("QIBLA_LON", or: -74))
        self.path = path
        _compass = State(initialValue: QiblaCompass(source: PreviewHeading(direction: path.direction),
                                                    feeling: QiblaHaptics()))
    }

    var body: some View {
        QiblaPage(compass: compass,
                  placeName: UserDefaults.standard.string(forKey: "QIBLA_CITY") ?? "New York",
                  path: path,
                  access: [.notAsked, .denied, .granted][Int(Self.number("QIBLA_ACCESS", or: 2))],
                  onAskForLocation: {})
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingTabBar(selectedTab: $selectedTab) }
    }

    /// Read from the arguments themselves: UserDefaults takes a "-40" for another key.
    static func number(_ key: String, or standard: Double) -> Double {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-" + key), arguments.indices.contains(index + 1) else { return standard }
        return Double(arguments[index + 1]) ?? standard
    }
}

/// A compass that points where the launch arguments say.
@MainActor
private final class PreviewHeading: HeadingSource {
    var onReading: ((CompassReading) -> Void)?
    let isAvailable = true
    private let direction: Double
    private var turning: Task<Void, Never>?

    init(direction: Double) { self.direction = direction }

    func start() {
        guard !UserDefaults.standard.bool(forKey: "QIBLA_SILENT") else { return }
        let left = QiblaPreviewHarness.number("QIBLA_LEFT", or: 64)
        let accuracy = QiblaPreviewHarness.number("QIBLA_ACCURACY", or: 5)
        let sweeps = UserDefaults.standard.bool(forKey: "QIBLA_SWEEP")
        turning = Task { [direction] in
            var time = 0.0
            repeat {
                // There and back in 16 seconds, resting at both ends.
                let share = sweeps ? 0.5 - 0.5 * cos(min(1, max(0, abs(time.truncatingRemainder(dividingBy: 16) - 8) / 6 - 1 / 6)) * .pi) : 1
                onReading?(CompassReading(heading: direction - left * share, accuracy: accuracy))
                try? await Task.sleep(for: .seconds(0.03))
                time += 0.03
            } while sweeps && !Task.isCancelled
        }
    }

    func stop() { turning?.cancel() }
}
#endif
