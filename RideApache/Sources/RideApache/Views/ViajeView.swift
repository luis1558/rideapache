import MapKit
import RideApacheCore
import SwiftUI

/// Android `viajePage`: live stats, previous trips, limit, oil, fuel, parking, auto trips.
struct ViajeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var limit = 0
    @State private var auto = true
    @State private var showOil = false
    @State private var showFuel = false
    @State private var message = ""
    @State private var refresh = 0

    private var tracker: TripTracker { model.location.tracker }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in liveStats }
                Button("Viaje nuevo") {
                    if tracker.newTrip(nowMs: Prefs.nowMs()) == nil { message = "Viaje muy corto, no se guardó" }
                    else { message = "Viaje guardado" }
                    refresh += 1
                }
                .buttonStyle(BigButtonStyle())
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(Theme.gray) }
                tiles
                trips
            }
            .padding(16)
        }
        .pageStyle("Viaje")
        .onAppear {
            limit = tracker.limit
            auto = tracker.auto
        }
        .sheet(isPresented: $showOil) { OilEditor() }
        .sheet(isPresented: $showFuel) { FuelEditor() }
    }

    // MARK: Live

    private var liveStats: some View {
        let bikeFresh = model.bike.data.isFresh(nowMs: Prefs.nowMs())
        let speed = bikeFresh ? Double(model.bike.data.speed) : max(0, tracker.speedNow)
        let store = model.location.store
        return VStack(spacing: 14) {
            HStack {
                StatBox(value: "\(Int(speed))", label: "km/h")
                StatBox(value: Fmt.one(tracker.distM / 1000), label: "km")
                StatBox(value: "\(Int(tracker.maxSpeed))", label: "Máx km/h")
            }
            HStack {
                StatBox(value: Fmt.duration(ms: tracker.movingMs), label: "En movimiento")
                StatBox(value: Fmt.one(tracker.avgKmh), label: "Promedio km/h")
                StatBox(value: store.best060 > 0 ? Fmt.one(store.best060) + " s" : "–", label: "Mejor 0–60")
            }
            HStack {
                StatBox(value: tracker.last060 > 0 ? Fmt.one(tracker.last060) + " s" : "–", label: "Último 0–60")
                StatBox(value: "\(Int(store.record))", label: "Récord km/h")
                StatBox(value: model.bike.data.rpm >= 0 ? "\(model.bike.data.rpm)" : "–", label: "RPM")
            }
            if model.bike.data.odo3 >= 0 {
                Text("Odómetro de la moto: \(Fmt.one(Double(model.bike.data.odo3) / 10)) km")
                    .font(.footnote).foregroundStyle(Theme.gray)
            }
        }
        .card()
    }

    // MARK: Tiles

    private var tiles: some View {
        VStack(spacing: 10) {
            Button {
                limit = tracker.nextLimit()
                Prefs.suite(PrefsSuite.trips).set(limit, forKey: TripsKey.limit)
            } label: {
                TileLabel(icon: "speedometer", title: "Alerta de velocidad",
                          subtitle: limit == 0 ? "Apagada (toca para cambiar)" : "\(limit) km/h (toca para cambiar)")
            }
            Button { showOil = true } label: {
                TileLabel(icon: "drop.fill", title: "Cambio de aceite", subtitle: oilSubtitle)
            }
            Button { showFuel = true } label: {
                TileLabel(icon: "fuelpump.fill", title: "Gasolina", subtitle: fuelSubtitle)
            }
            Button(action: openParking) {
                TileLabel(icon: "parkingsign.circle.fill", title: "Moto estacionada",
                          subtitle: parkingSpot == nil ? "Sin ubicación guardada" : "Abrir en Mapas")
            }
            Button { openURL(URL(string: "http://maps.apple.com/?q=gasolinera")!) } label: {
                TileLabel(icon: "mappin.and.ellipse", title: "Gasolineras cerca", subtitle: "Buscar en Mapas")
            }
            Toggle(isOn: $auto) {
                VStack(alignment: .leading) {
                    Text("Viajes automáticos").font(.headline)
                    Text("Empieza y guarda solo").font(.footnote).foregroundStyle(Theme.gray)
                }
            }
            .frame(minHeight: 56).card()
            .onChange(of: auto) { _, v in
                tracker.auto = v
                Prefs.suite(PrefsSuite.trips).set(v, forKey: TripsKey.auto)
            }
        }
    }

    private var oilSubtitle: String {
        _ = refresh
        guard let left = model.safety.oil.left(odo3: Int64(model.bike.data.odo3)) else { return "Configurar" }
        return left > 0 ? "Faltan \(left) km" : "Toca cambio de aceite"
    }

    private var fuelSubtitle: String {
        let f = model.safety.fuel
        let r = f.rangeKm(odo3: Int64(model.bike.data.odo3))
        return r >= 0 ? "Autonomía ~\(r) km" : "Registrar llenada"
    }

    private var parkingSpot: CLLocationCoordinate2D? {
        let p = Prefs.suite(PrefsSuite.parking)
        guard let lat = p.object(forKey: ParkingKey.lat) as? Double,
              let lon = p.object(forKey: ParkingKey.lon) as? Double else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func openParking() {
        guard let c = parkingSpot else { message = "Todavía no hay una ubicación guardada"; return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: c))
        item.name = "Moto estacionada"
        item.openInMaps()
    }

    // MARK: Trips

    private var trips: some View {
        _ = refresh
        let list = model.location.store.list
        return VStack(alignment: .leading, spacing: 8) {
            Text("Viajes anteriores").font(.headline).padding(.top, 6)
            if list.isEmpty {
                Text("Aún no hay viajes guardados").font(.footnote).foregroundStyle(Theme.gray)
            }
            ForEach(Array(list.enumerated()), id: \.offset) { _, t in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.date(ms: t.start)).font(.headline)
                        Text("\(Fmt.one(t.km)) km · máx \(Int(t.max)) km/h · \(Fmt.duration(ms: Double(t.moving)))")
                            .font(.footnote).foregroundStyle(Theme.gray)
                    }
                    Spacer()
                    ShareLink(item: Self.text(t)) {
                        Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 48, height: 48)
                    }
                }
                .foregroundStyle(.white)
                .card()
            }
        }
    }

    static func text(_ t: TripRecord) -> String {
        var s = "Viaje Ride Apache \(Fmt.date(ms: t.start))\n\(Fmt.one(t.km)) km · máx \(Int(t.max)) km/h · en movimiento \(Fmt.duration(ms: Double(t.moving)))"
        if let l = t.litros { s += " · ~\(String(format: "%.2f", l)) L" }
        return s
    }
}
