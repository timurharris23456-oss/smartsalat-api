//
//  LocationManager.swift
//  salattracker
//

import Foundation
import Combine
import CoreLocation

/// Wraps CLLocationManager: requests when-in-use permission and publishes
/// the device's coordinate as fixes arrive.
@MainActor
final class LocationManager: NSObject, ObservableObject {
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    /// Device compass heading in degrees from true north (0–360), or nil if unavailable.
    @Published private(set) var heading: CLLocationDirection?
    /// Reverse-geocoded city name for the current location, cached across
    /// launches. nil until resolved (callers fall back to "Your location").
    @Published private(set) var localityName: String?

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var headingAvailable: Bool { CLLocationManager.headingAvailable() }

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocoded: CLLocationCoordinate2D?
    private static let localityCacheKey = "cachedLocalityName"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.headingFilter = 1
        authorizationStatus = manager.authorizationStatus
        // Show the last known city immediately on launch.
        localityName = AppGroup.defaults.string(forKey: Self.localityCacheKey)
    }

    /// Reverse-geocode a fix into a city name, throttled so we don't re-query for
    /// small movements. Keeps the last good name (and cache) if it fails.
    private func resolveLocality(for coordinate: CLLocationCoordinate2D) {
        // Never name a place the prayer times aren't for.
        guard PrayerStore.isPlausible(coordinate) else { return }
        if let last = lastGeocoded, localityName != nil {
            let a = CLLocation(latitude: last.latitude, longitude: last.longitude)
            let b = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            if a.distance(from: b) < 3000 { return }   // < 3 km — same place
        }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            guard let placemark = placemarks?.first else { return }
            let name = placemark.locality
                ?? placemark.subAdministrativeArea
                ?? placemark.administrativeArea
            guard let name else { return }
            Task { @MainActor [weak self] in
                // Only a successful lookup counts, so a failed one is retried.
                self?.lastGeocoded = coordinate
                self?.localityName = name
                AppGroup.defaults.set(name, forKey: Self.localityCacheKey)
            }
        }
    }

    func startHeading() {
        guard CLLocationManager.headingAvailable() else { return }
        manager.startUpdatingHeading()
    }

    func stopHeading() {
        manager.stopUpdatingHeading()
    }

    /// Asks for when-in-use permission if needed, then requests a single fix.
    /// Once permission is granted, the fix is requested automatically from
    /// the authorization callback.
    func requestLocation() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.coordinate = coordinate
            self.resolveLocality(for: coordinate)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            self.heading = value
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Keep the last published coordinate; callers fall back to saved values.
    }
}
