import SwiftUI

/// Android `moto` page: "Buscar mi moto" scan, discovered list, pair.
struct MotoView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let bike = model.bike
        ScrollView {
            VStack(spacing: 14) {
                saved
                Button(bike.state == .scanning ? "Buscando…" : "Buscar mi moto") { scan() }
                    .buttonStyle(BigButtonStyle())
                    .disabled(bike.state == .scanning)
                StatusChip()
                Text("Enciende la moto y el Bluetooth del tablero. iOS pide emparejar la primera vez.")
                    .font(.footnote).foregroundStyle(Theme.gray)
                if !bike.discovered.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(bike.discovered) { d in
                            Button { bike.pair(d) } label: {
                                HStack {
                                    Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading) {
                                        Text(d.name).font(.headline).foregroundStyle(.white)
                                        Text("Señal \(d.rssi) dBm").font(.caption).foregroundStyle(Theme.gray)
                                    }
                                    Spacer()
                                    Text("Emparejar").font(.subheadline.bold()).foregroundStyle(Color.accentColor)
                                }
                                .frame(minHeight: 56)
                                .card()
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .pageStyle("Mi moto")
    }

    @ViewBuilder
    private var saved: some View {
        if let name = model.bike.savedName {
            HStack {
                VStack(alignment: .leading) {
                    Text("Moto guardada").font(.caption).foregroundStyle(Theme.gray)
                    Text(name).font(.title3.bold()).foregroundStyle(.white)
                }
                Spacer()
                Button("Olvidar", role: .destructive) { model.bike.forget() }
                    .frame(minHeight: 44)
            }
            .card()
        }
    }

    /// BikeBLE has no scan-only entry point: a saved bike is forgotten first so connect() scans.
    private func scan() {
        if model.bike.savedID != nil { model.bike.forget() }
        model.bike.connect()
    }
}
