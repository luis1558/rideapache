import RideApacheCore
import SwiftUI

/// Android `homePage`: header, setup bar, hero card, tiles and the connection card.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [AppRoute]
    @AppStorage(CfgKey.rider) private var rider = SettingsDefaults.rider

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                SetupBar()
                HeroCard()
                tiles
                ConnectCard(path: $path)
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(String(rider.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                .font(.title3.bold()).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text("RIDE Apache").font(.title2.weight(.heavy)).foregroundStyle(.white)
                Text(rider).font(.caption).foregroundStyle(Theme.gray)
            }
            Spacer()
        }
    }

    private var tiles: some View {
        VStack(spacing: 10) {
            NavigationLink(value: AppRoute.navegar) {
                TileLabel(icon: "location.north.line.fill", title: "Navegar", subtitle: "Buscar destino y enviar flechas al tablero")
            }
            HStack(spacing: 10) {
                square(.viaje, "road.lanes", "Viaje")
                square(.moto, "dot.radiowaves.left.and.right", "Mi moto")
            }
            HStack(spacing: 10) {
                square(.avisos, "bell.badge", "Avisos")
                square(.ajustes, "gearshape", "Ajustes")
            }
        }
    }

    private func square(_ route: AppRoute, _ icon: String, _ title: String) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title).foregroundStyle(Color.accentColor)
                Text(title).font(.headline).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .card()
        }
    }
}

/// Big "Conectar" card (Android `onConnectTap`).
struct ConnectCard: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [AppRoute]
    @State private var confirmDisconnect = false

    var body: some View {
        let bike = model.bike
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: bike.isReady ? "link.circle.fill" : "bolt.horizontal.circle.fill")
                    .font(.system(size: 40))
                VStack(alignment: .leading, spacing: 2) {
                    Text(bike.isReady ? "Conectado" : "Conectar").font(.title2.bold())
                    Text(bike.state == .idle ? "Usando Bluetooth" : bike.statusText)
                        .font(.footnote).opacity(0.85).multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .padding(.horizontal, 18)
            .background(bike.isReady ? Theme.green : Color.accentColor, in: RoundedRectangle(cornerRadius: 22))
        }
        .confirmationDialog("¿Desconectar la moto?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) { model.bike.disconnect() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func tap() {
        let bike = model.bike
        if bike.savedID == nil { path.append(.moto) }
        else if bike.isReady { confirmDisconnect = true }
        else { bike.connect() }
    }
}
