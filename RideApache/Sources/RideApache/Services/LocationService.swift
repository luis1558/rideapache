import CoreLocation
import Foundation
import Observation
import RideApacheCore

/// GPS (Android TripTracker's location side): best accuracy, background updates, feeds TripTracker.
@MainActor
@Observable
final class LocationService: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var gpsOn = false
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastLocation: CLLocation?
    private(set) var speedKmh: Double = -1

    @ObservationIgnored let tracker: TripTracker
    @ObservationIgnored let store: FileTripStore
    @ObservationIgnored private let manager = CLLocationManager()

    /// Wired by AppModel.
    @ObservationIgnored var bikeFresh: () -> Bool = { false }
    @ObservationIgnored var onTripEvents: ([TripEvent]) -> Void = { _ in }
    @ObservationIgnored var onLocation: (CLLocation) -> Void = { _ in }

    override init() {
        store = FileTripStore()
        tracker = TripTracker(store: store)
        super.init()
        let trips = Prefs.suite(PrefsSuite.trips)
        tracker.auto = trips.object(forKey: TripsKey.auto) as? Bool ?? SettingsDefaults.tripsAuto
        tracker.limit = trips.object(forKey: TripsKey.limit) as? Int ?? SettingsDefaults.tripsLimit
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
        tracker.start(nowMs: Prefs.nowMs())
    }

    /// Asks for permission (When In Use, then Always) and starts updates.
    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
            begin()
        case .authorizedAlways:
            begin()
        default:
            gpsOn = false
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        gpsOn = false
    }

    private func begin() {
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        gpsOn = true
    }

    /// Saves the current trip ("Guardar viaje").
    func saveTrip() -> TripRecord? { tracker.save(nowMs: Prefs.nowMs()) }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if authorization == .authorizedWhenInUse || authorization == .authorizedAlways { start() } else { gpsOn = false }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations { handle(loc) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient errors (kCLErrorLocationUnknown) are retried by CoreLocation.
    }

    private func handle(_ loc: CLLocation) {
        lastLocation = loc
        let nowMs = Prefs.nowMs()
        let fix = LocationFix(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                              timeMs: loc.timestamp.timeIntervalSince1970 * 1000,
                              accuracy: loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : nil,
                              speed: loc.speed >= 0 ? loc.speed : nil)
        let events = tracker.onLocation(fix, bikeFresh: bikeFresh(), nowMs: nowMs)
        speedKmh = tracker.speedNow
        if !events.isEmpty { onTripEvents(events) }
        onLocation(loc)
    }
}
