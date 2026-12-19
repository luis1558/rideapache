import SwiftUI

/// Android `avisos`, reduced to what iOS allows (S7).
struct AvisosView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Llamadas", systemImage: "phone.fill").font(.headline)
                    Text("iOS solo informa el estado de la llamada (entrante o en curso), sin el nombre del contacto. El aviso en el tablero depende de que el servicio de llamadas esté activo.")
                        .font(.footnote).foregroundStyle(Theme.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                VStack(alignment: .leading, spacing: 8) {
                    Label("Mensajes", systemImage: "message.fill").font(.headline)
                    Text("iOS no permite leer los mensajes ni sus notificaciones: no hay avisos de mensajes en el tablero.")
                        .font(.footnote).foregroundStyle(Theme.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                Button("Probar aviso") {
                    model.bike.alert(text: "AVISO DE PRUEBA", durationMs: 6000, key: "prueba")
                }
                .buttonStyle(BigButtonStyle())
                Text("Envía un aviso de prueba al tablero (la moto debe estar conectada).")
                    .font(.footnote).foregroundStyle(Theme.gray)
            }
            .padding(16)
        }
        .pageStyle("Avisos")
    }
}
