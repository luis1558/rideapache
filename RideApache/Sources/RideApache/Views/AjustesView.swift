import RideApacheCore
import SwiftUI

/// Android `ajustes`: rider, dash clock, accent, contacts, share; footer opens técnico.
struct AjustesView: View {
    @Binding var path: [AppRoute]
    @AppStorage(CfgKey.rider) private var rider = SettingsDefaults.rider
    @AppStorage(CfgKey.h24) private var h24 = SettingsDefaults.h24
    @AppStorage(CfgKey.accent) private var accent = SettingsDefaults.accent
    @AppStorage(CfgKey.model) private var modelId = SettingsDefaults.model

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                NavigationLink(value: AppRoute.modelo) {
                    TileLabel(icon: "bicycle", title: BikeModel.find(modelId).label, subtitle: "Tu moto")
                }
                riderCard
                Toggle(isOn: $h24) {
                    VStack(alignment: .leading) {
                        Text("Hora del tablero").font(.headline)
                        Text(h24 ? "24 horas" : "12 horas").font(.footnote).foregroundStyle(Theme.gray)
                    }
                }
                .frame(minHeight: 56).card()
                accentCard
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    TileLabel(icon: "lock.shield", title: "Bluetooth y ubicación", subtitle: "Permisos de la app en Ajustes de iOS")
                }
                NavigationLink(value: AppRoute.sos) {
                    TileLabel(icon: "person.2.fill", title: "Contactos de emergencia", subtitle: "SOS y detección de caídas")
                }
                ShareLink(item: "Ride Apache: navegación y avisos en el tablero de tu Apache.") {
                    TileLabel(icon: "square.and.arrow.up", title: "Compartir Ride Apache")
                }
                Text("Ride Apache 3.1.7 · iOS")
                    .font(.footnote).foregroundStyle(Theme.gray)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
                    .onTapGesture { path.append(.tecnico) }
            }
            .padding(16)
        }
        .pageStyle("Ajustes")
    }

    private var riderCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tu nombre").font(.headline)
            TextField("RIDER", text: $rider)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(12).frame(minHeight: 48)
                .background(Theme.soft, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: rider) { _, v in
                    if v.count > 16 { rider = String(v.prefix(16)) }
                }
            Text("Máximo 16 letras. Se muestra en la app y en el SOS.").font(.caption).foregroundStyle(Theme.gray)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private var accentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Color de la app").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                ForEach(Array(Theme.accents.enumerated()), id: \.offset) { i, a in
                    Button { accent = i } label: {
                        VStack(spacing: 4) {
                            Circle().fill(a.color).frame(width: 44, height: 44)
                                .overlay(Circle().stroke(.white, lineWidth: i == accent ? 3 : 0))
                            Text(a.name).font(.caption2).foregroundStyle(Theme.gray)
                        }
                        .frame(minHeight: 64)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
}
