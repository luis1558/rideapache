import CoreLocation
import Foundation
import MapKit
import Observation
import RideApacheCore

/// Apple Maps navigation (S5): destination search, MKDirections route, guidance -> dash.
@MainActor
@Observable
final class NavService: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    static let source = "Maps"
    static let rerouteThrottleMs = 10_000.0
    static let arrivedHoldMs = 15_000.0

    private(set) var completions: [MKLocalSearchCompletion] = []
    private(set) var results: [MKMapItem] = []
    private(set) var destination: MKMapItem?
    private(set) var route: MKRoute?
    private(set) var isNavigating = false
    private(set) var isRouting = false
    private(set) var lastNav: Nav?
    private(set) var statusText = ""

    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    @ObservationIgnored private var engine: GuidanceEngine?
    @ObservationIgnored private var lastRerouteMs = -Double.infinity
    @ObservationIgnored private var arrivedAtMs: Double?
    @ObservationIgnored private var lastCoordinate: CLLocationCoordinate2D?

    /// Wired by AppModel (BikeBLE.pushNav / closeRoute / endNav).
    @ObservationIgnored var deliver: (Nav) -> Void = { _ in }
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var end: (String) -> Void = { _ in }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    // MARK: Search

    func updateQuery(_ text: String, near: CLLocation? = nil) {
        if let near {
            completer.region = MKCoordinateRegion(center: near.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        }
        if text.trimmingCharacters(in: .whitespaces).isEmpty { completions = [] }
        completer.queryFragment = text
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        completions = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        statusText = "Búsqueda: \(error.localizedDescription)"
    }

    /// MKLocalSearch for free text.
    func search(query: String, near: CLLocation?) async {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        if let near {
            req.region = MKCoordinateRegion(center: near.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        }
        await run(req)
    }

    /// MKLocalSearch for a tapped completion.
    func search(completion: MKLocalSearchCompletion) async {
        await run(MKLocalSearch.Request(completion: completion))
    }

    private func run(_ req: MKLocalSearch.Request) async {
        do {
            let resp = try await MKLocalSearch(request: req).start()
            results = resp.mapItems
            statusText = results.isEmpty ? "Sin resultados" : ""
        } catch {
            results = []
            statusText = "Búsqueda: \(error.localizedDescription)"
        }
    }

    // MARK: Routing

    /// Starts guidance to `item` from the current location.
    func startNavigation(to item: MKMapItem, from location: CLLocation?) async {
        destination = item
        arrivedAtMs = nil
        guard let from = location?.coordinate ?? lastCoordinate else {
            statusText = "Sin ubicación GPS todavía"
            return
        }
        lastCoordinate = from
        await calculate(from: from, to: item)
    }

    private func calculate(from: CLLocationCoordinate2D, to item: MKMapItem) async {
        isRouting = true
        defer { isRouting = false }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        req.destination = item
        req.transportType = .automobile
        req.requestsAlternateRoutes = false
        do {
            let resp = try await MKDirections(request: req).calculate()
            guard let r = resp.routes.first else { statusText = "Sin ruta"; return }
            apply(r)
        } catch {
            statusText = "Ruta: \(error.localizedDescription)"
        }
    }

    private func apply(_ r: MKRoute) {
        route = r
        let steps = r.steps.map { s in
            RouteStep(instructions: s.instructions, distance: s.distance, polyline: Self.coordinates(of: s.polyline))
        }
        engine = GuidanceEngine(steps: steps, expectedTravelTime: r.expectedTravelTime, source: Self.source)
        isNavigating = true
        statusText = ""
        if let c = lastCoordinate { update(c) }
    }

    nonisolated static func coordinates(of line: MKPolyline) -> [Coordinate] {
        var buf = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: line.pointCount)
        line.getCoordinates(&buf, range: NSRange(location: 0, length: line.pointCount))
        return buf.map { Coordinate(lat: $0.latitude, lon: $0.longitude) }
    }

    /// "Detener navegación": NavController.closeRoute (source muted 60 s).
    func stopNavigation() {
        engine = nil
        route = nil
        destination = nil
        isNavigating = false
        lastNav = nil
        arrivedAtMs = nil
        close()
    }

    // MARK: Location input

    func onLocation(_ loc: CLLocation) {
        lastCoordinate = loc.coordinate
        update(loc.coordinate)
    }

    private func update(_ c: CLLocationCoordinate2D) {
        guard isNavigating, var eng = engine else { return }
        let nowMs = Prefs.nowMs()
        guard let out = eng.update(Coordinate(lat: c.latitude, lon: c.longitude), now: Date()) else { return }
        engine = eng

        if out.arrived {
            lastNav = out.nav
            deliver(out.nav)
            if let at = arrivedAtMs {
                if nowMs - at > Self.arrivedHoldMs {
                    engine = nil; route = nil; destination = nil; isNavigating = false; lastNav = nil; arrivedAtMs = nil
                    end(Self.source)
                }
            } else {
                arrivedAtMs = nowMs
            }
            return
        }
        arrivedAtMs = nil

        if out.offRoute {
            let n = GuidanceEngine.recalculating(source: Self.source)
            lastNav = n
            deliver(n)
            if nowMs - lastRerouteMs >= Self.rerouteThrottleMs, let dest = destination, !isRouting {
                lastRerouteMs = nowMs
                Task { await calculate(from: c, to: dest) }
            }
            return
        }
        lastNav = out.nav
        deliver(out.nav)
    }
}
