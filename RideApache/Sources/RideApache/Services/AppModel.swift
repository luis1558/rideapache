import CoreLocation
import Foundation
import Observation
import RideApacheCore

/// Owns the services and wires them together (the Android BikeService + static singletons).
@MainActor
@Observable
final class AppModel {
    let bike = BikeBLE()
    let location = LocationService()
    let nav = NavService()
    let safety = SafetyService()

    @ObservationIgnored private var tripEndTask: Task<Void, Never>?

    init() {
        wire()
        bike.activate()             // early: needed for CoreBluetooth state restoration
        if bike.savedID != nil { bike.connect() }
    }

    /// Starts GPS and safety monitoring (call once the UI is up).
    func start() {
        location.start()
        safety.start()
    }

    private func wire() {
        let tracker = location.tracker

        bike.tripDistM = { tracker.distM }
        bike.gpsOn = { [location] in location.gpsOn }
        bike.onBikeEvents = { [weak self] events in self?.handleBike(events) }
        bike.onReadyChanged = { [weak self] ready in self?.bikeReady(ready) }

        location.bikeFresh = { [bike] in bike.data.isFresh(nowMs: Prefs.nowMs()) }
        location.onTripEvents = { [weak self] events in self?.handleTrip(events) }
        location.onLocation = { [weak self] loc in self?.nav.onLocation(loc) }

        nav.deliver = { [bike] n in bike.pushNav(n) }
        nav.close = { [bike] in bike.closeRoute() }
        nav.end = { [bike] source in bike.endNav(source: source) }

        safety.bikeFresh = { [bike] in bike.data.isFresh(nowMs: Prefs.nowMs()) }
        safety.bikeSpeedKmh = { [bike] in Float(bike.data.speed) }
        safety.gpsKmh = { [location] in Float(location.speedKmh) }
        safety.lastLocation = { [location] in
            location.lastLocation.map {
                SosLocation(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
                            timeMs: $0.timestamp.timeIntervalSince1970 * 1000)
            }
        }
        safety.dashAlert = { [bike] type, text, ms, key in bike.alert(type: type, text: text, durationMs: ms, key: key) }
        safety.dashAlertEnd = { [bike] key in bike.alertEnd(key: key) }
    }

    private func handleBike(_ events: [BikeData.Event]) {
        let tracker = location.tracker
        let now = Prefs.nowMs()
        tracker.bikeMaxRpm = bike.data.maxRpm
        tracker.bikeMaxSpeed = bike.data.maxSpeed
        for e in events {
            switch e {
            case .speed(let s):
                handleTrip(tracker.onBike(speed: s, nowMs: now))
            case .odometer(let odo):
                tracker.bikeOdo(odo, nowMs: now)
                safety.onOdometer(odo)
            case .odometerChanged:
                safety.onOdometer(bike.data.odo3)
            }
        }
    }

    private func handleTrip(_ events: [TripEvent]) {
        for e in events {
            switch e {
            case .speedAlert(let text, let ms):
                bike.alert(text: text, durationMs: ms, key: "velocidad")
            case .tripStarted, .tripSaved, .zeroToSixty:
                break   // UI observes the tracker (T5)
            }
        }
    }

    /// Android: on disconnect, save the parking spot and end the trip after 90 s without the bike.
    private func bikeReady(_ ready: Bool) {
        tripEndTask?.cancel()
        guard !ready else { return }
        tripEndTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(90))
            guard !Task.isCancelled, let self, !self.bike.isReady else { return }
            _ = self.location.tracker.save(nowMs: Prefs.nowMs())
        }
    }
}
