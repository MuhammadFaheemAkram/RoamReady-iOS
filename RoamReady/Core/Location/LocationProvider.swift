//
//  LocationProvider.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import CoreLocation

/// Phase 7B: ONE position for "Near me", while the app is open.
///
/// `requestLocation()` gives a single fix and stops (no tracking, no
/// battery drain); a 100 m accuracy is plenty for "within a 5 km walk".
/// Android: LocationProvider (LocationManagerCompat.getCurrentLocation).
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    enum Failure: LocalizedError {
        case denied
        case unavailable

        var errorDescription: String? {
            switch self {
            case .denied: "Location is off for RoamReady. Turn it on in Settings › RoamReady › Location."
            case .unavailable: "Your position isn't available right now. Try again in a moment."
            }
        }
    }

    private let manager = CLLocationManager()
    private var authorization: CheckedContinuation<Void, Never>?
    private var fix: CheckedContinuation<CLLocationCoordinate2D, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func currentCoordinate() async throws -> CLLocationCoordinate2D {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorization = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: throw Failure.denied
        }
        fix?.resume(throwing: Failure.unavailable) // an older request, superseded
        return try await withCheckedThrowingContinuation { continuation in
            fix = continuation
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard status != .notDetermined else { return }
            authorization?.resume()
            authorization = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            fix?.resume(returning: coordinate)
            fix = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            fix?.resume(throwing: Failure.unavailable)
            fix = nil
        }
    }
}
