import RideApacheCore
import SwiftUI

/// Hero card: model name (tap -> picker), stats, route chip, status chip and the SOS hold button.
struct HeroCard: View {
    @Environment(AppModel.self) private var model
    @AppStorage(CfgKey.model) private var modelId = SettingsDefaults.model
    @State private var routeMenu = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: AppRoute.modelo) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BikeModel.find(modelId).name).font(.title.weight(.heavy)).foregroundStyle(.white)
                        Text("Toca para cambiar de moto").font(.caption).foregroundStyle(Theme.gray)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.gray)
                }
                .frame(minHeight: 48)
            }
            stats
            HStack(alignment: .center) {
                SosHoldButton()
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    StatusChip()
                    routeChip
                }
            }
        }
        .card()
        .confirmationDialog("Ruta", isPresented: $routeMenu, titleVisibility: .visible) {
            if model.nav.isNavigating {
                Button("Cerrar ruta", role: .destructive) { model.nav.stopNavigation() }
            }
            Button("Reiniciar contadores", role: .destructive) { resetCounters() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var stats: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let s = Prefs.suite(PrefsSuite.stats)
            let maxKmh = Int(max(Double(model.bike.data.maxSpeed), model.location.tracker.maxSpeed))
            HStack {
                StatBox(value: "\(s.integer(forKey: StatsKey.rutas))", label: "Rutas al tablero")
                StatBox(value: "\(s.integer(forKey: StatsKey.avisos))", label: "Avisos")
                StatBox(value: "\(maxKmh)", label: "Máx km/h")
            }
        }
    }

    private var routeChip: some View {
        let nav = model.nav
        return Button { routeMenu = true } label: {
            HStack(spacing: 6) {
                Image(systemName: nav.isNavigating ? "arrow.triangle.turn.up.right.diamond.fill" : "line.3.horizontal")
                Text(nav.isNavigating ? (nav.destination?.name ?? "Ruta activa") : "Ruta")
                    .lineLimit(1)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Theme.soft, in: Capsule())
        }
    }

    private func resetCounters() {
        let s = Prefs.suite(PrefsSuite.stats)
        for k in [StatsKey.rutas, StatsKey.avisos, StatsKey.conex] { s.set(0, forKey: k) }
    }
}

struct StatusChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let bike = model.bike
        let color: Color = bike.isReady ? Theme.green
            : (bike.state == .idle || bike.state == .off) ? Theme.gray : Theme.orange
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(bike.statusText).lineLimit(1)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12).frame(minHeight: 36)
        .background(Theme.soft, in: Capsule())
    }
}
