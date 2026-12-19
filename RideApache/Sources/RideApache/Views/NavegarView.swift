import MapKit
import RideApacheCore
import SwiftUI

/// iOS-only destination search + guidance (replaces the Waze/Maps tiles, S5).
struct NavegarView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var selected: MKMapItem?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        let nav = model.nav
        VStack(spacing: 0) {
            if nav.isNavigating {
                InstructionCard(nav: nav.lastNav)
                    .padding(12)
            } else {
                searchField
            }
            mapView
            if nav.isNavigating {
                Button("Detener") { nav.stopNavigation(); selected = nil }
                    .buttonStyle(BigButtonStyle(tint: .red)).padding(12)
            } else {
                lower
            }
        }
        .pageStyle("Navegar")
        .onChange(of: nav.route?.distance) { _, _ in
            if let r = nav.route {
                camera = .rect(r.polyline.boundingMapRect.insetBy(dx: -1500, dy: -1500))
            } else {
                camera = .userLocation(fallback: .automatic)
            }
        }
    }

    // MARK: Search

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.gray)
            TextField("¿A dónde vamos?", text: $query)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onChange(of: query) { _, text in model.nav.updateQuery(text, near: model.location.lastLocation) }
                .onSubmit { Task { await model.nav.search(query: query, near: model.location.lastLocation) } }
            if !query.isEmpty {
                Button { query = ""; model.nav.updateQuery("") } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.gray)
                }
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 52)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .padding(12)
    }

    // MARK: Map

    private var mapView: some View {
        let nav = model.nav
        return Map(position: $camera) {
            UserAnnotation()
            if let route = nav.route {
                MapPolyline(route.polyline).stroke(Color.accentColor, lineWidth: 6)
            }
            if let dest = nav.destination ?? selected {
                Marker(dest.name ?? "Destino", coordinate: dest.placemark.coordinate)
            }
        }
        .mapControls { MapUserLocationButton(); MapCompass() }
        .frame(minHeight: 220)
    }

    // MARK: Results

    private var lower: some View {
        let nav = model.nav
        return VStack(spacing: 0) {
            if let sel = selected {
                VStack(alignment: .leading, spacing: 8) {
                    Text(sel.name ?? "Destino").font(.headline)
                    if let t = sel.placemark.title { Text(t).font(.footnote).foregroundStyle(Theme.gray) }
                    Button(nav.isRouting ? "Calculando…" : "Iniciar") {
                        Task { await nav.startNavigation(to: sel, from: model.location.lastLocation) }
                    }
                    .buttonStyle(BigButtonStyle())
                    .disabled(nav.isRouting)
                }
                .padding(12)
            }
            if !nav.statusText.isEmpty {
                Text(nav.statusText).font(.footnote).foregroundStyle(Theme.orange).padding(.horizontal, 12)
            }
            List {
                if !nav.results.isEmpty {
                    Section("Resultados") {
                        ForEach(nav.results, id: \.self) { item in
                            Button { selected = item; camera = .region(MKCoordinateRegion(center: item.placemark.coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000)) } label: {
                                VStack(alignment: .leading) {
                                    Text(item.name ?? "Destino").foregroundStyle(.white)
                                    Text(item.placemark.title ?? "").font(.footnote).foregroundStyle(Theme.gray)
                                }
                                .frame(minHeight: 44, alignment: .leading)
                            }
                        }
                    }
                }
                if !nav.completions.isEmpty {
                    Section("Sugerencias") {
                        ForEach(nav.completions, id: \.self) { c in
                            Button { pick(c) } label: {
                                VStack(alignment: .leading) {
                                    Text(c.title).foregroundStyle(.white)
                                    if !c.subtitle.isEmpty { Text(c.subtitle).font(.footnote).foregroundStyle(Theme.gray) }
                                }
                                .frame(minHeight: 44, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func pick(_ c: MKLocalSearchCompletion) {
        Task {
            await model.nav.search(completion: c)
            if let first = model.nav.results.first {
                selected = first
                camera = .region(MKCoordinateRegion(center: first.placemark.coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000))
            }
        }
    }
}

/// Live instruction: picto (SF Symbol), distance, line1/line2, remaining and ETA.
struct InstructionCard: View {
    let nav: Nav?

    static func symbol(_ picto: Int) -> String {
        switch picto {
        case 22: "arrow.turn.up.left"
        case 24, 3: "arrow.turn.up.right"
        case 1: "arrow.turn.down.left"
        case 4: "arrow.turn.down.right"
        case 2: "arrow.up.left"
        case 5: "arrow.up.right"
        case 6: "arrow.uturn.down"
        case 7: "arrow.up"
        case 8: "flag.checkered"
        case 66, 68, 70: "arrow.triangle.turn.up.right.circle"
        case 99: "arrow.triangle.2.circlepath"
        default: "arrow.up"
        }
    }

    var body: some View {
        if let n = nav {
            HStack(spacing: 14) {
                Image(systemName: Self.symbol(n.picto)).font(.system(size: 44, weight: .bold))
                    .frame(width: 64).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    if n.picto != 99 { Text(Fmt.distance(n.dist, km: n.km)).font(.title.bold().monospacedDigit()) }
                    Text(n.line1).font(.headline)
                    if !n.line2.isEmpty { Text(n.line2).font(.subheadline).foregroundStyle(Theme.gray) }
                    HStack(spacing: 12) {
                        if n.remDist >= 0 { Label(Fmt.distance(n.remDist, km: n.remKm), systemImage: "road.lanes") }
                        if !n.eta.isEmpty { Label(n.eta, systemImage: "clock") }
                    }
                    .font(.footnote).foregroundStyle(Theme.gray)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .card()
        } else {
            Text("Calculando ruta…").frame(maxWidth: .infinity).card().foregroundStyle(.white)
        }
    }
}
