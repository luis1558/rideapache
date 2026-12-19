import RideApacheCore
import SwiftUI
import MapKit

/// T1 spike: proves MapKit links and routes with the xtool toolchain.
struct ContentView: View {
    @State private var lines: [String] = ["Ride Apache"]
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
            }
            .navigationTitle("Ride Apache")
            .toolbar {
                Button(loading ? "…" : "Probar ruta") { Task { await probe() } }
                    .disabled(loading)
            }
        }
    }

    private func probe() async {
        loading = true
        defer { loading = false }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(
            coordinate: CLLocationCoordinate2D(latitude: 9.9281, longitude: -84.0907)))
        request.destination = MKMapItem(placemark: MKPlacemark(
            coordinate: CLLocationCoordinate2D(latitude: 9.9341, longitude: -84.0877)))
        request.transportType = .automobile
        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else { lines = ["Sin ruta"]; return }
            lines = ["\(Int(route.distance)) m, \(Int(route.expectedTravelTime / 60)) min"]
                + route.steps.map { "\(Int($0.distance)) m · \($0.instructions)" }
        } catch {
            lines = ["Error: \(error.localizedDescription)"]
        }
    }
}
