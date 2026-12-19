import RideApacheCore
import SwiftUI

/// Android `tecnico`: live log, TFT format, alternate channel and test frames.
/// The data recorder is not exposed by the services yet, so it has no controls here.
struct TecnicoView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(CfgKey.tftVar) private var tftVar = SettingsDefaults.tftVarService
    @AppStorage(CfgKey.ch5503) private var ch5503 = SettingsDefaults.ch5503

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                StatusChip()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Formato 310").font(.headline)
                    Picker("Formato", selection: $tftVar) {
                        ForEach(0..<4, id: \.self) { Text(String(UnicodeScalar(UInt8(65 + $0)))).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("A–D (tftVar 0–3), para el tablero TFT.").font(.caption).foregroundStyle(Theme.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                Toggle(isOn: $ch5503) {
                    VStack(alignment: .leading) {
                        Text("Canal alterno 5503").font(.headline)
                        Text("Reconecta para aplicar").font(.footnote).foregroundStyle(Theme.gray)
                    }
                }
                .frame(minHeight: 56).card()
                Button("Flecha de prueba") { testArrow() }
                    .buttonStyle(BigButtonStyle())
                Button("Aviso de prueba") {
                    model.bike.alert(text: "PRUEBA", durationMs: 5000, key: "prueba")
                }
                .buttonStyle(BigButtonStyle(tint: Theme.soft))
                ShareLink(item: model.bike.logLines.joined(separator: "\n")) {
                    Label("Compartir registro", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                logView
            }
            .padding(16)
        }
        .pageStyle("Técnico")
    }

    private func testArrow() {
        var n = Nav()
        n.picto = 24; n.line1 = "PRUEBA"; n.line2 = "DERECHA"
        n.dist = 200; n.km = false; n.source = "prueba"
        model.bike.pushNav(n)
    }

    private var logView: some View {
        let lines = Array(model.bike.logLines.suffix(BikeBLE.logLimit).reversed().enumerated())
        return VStack(alignment: .leading, spacing: 2) {
            Text("Registro (últimas \(BikeBLE.logLimit) líneas)").font(.headline).padding(.bottom, 4)
            if lines.isEmpty { Text("Sin eventos todavía").font(.footnote).foregroundStyle(Theme.gray) }
            ForEach(lines, id: \.offset) { _, l in
                Text(l).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card()
    }
}
