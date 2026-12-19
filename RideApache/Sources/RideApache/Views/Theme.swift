import RideApacheCore
import SwiftUI

/// Dark theme, accent colors and shared building blocks (Android MainActivity ACCENTS / MODELS).
enum Theme {
    static let bg = Color(red: 0.04, green: 0.04, blue: 0.05)
    static let card = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let soft = Color(red: 0.16, green: 0.16, blue: 0.19)
    static let gray = Color(red: 0.62, green: 0.62, blue: 0.66)
    static let green = Color(red: 0, green: 0.63, blue: 0.27)
    static let orange = Color(red: 0.9, green: 0.51, blue: 0)

    /// Android ACCENTS (rgb values from the decompile). Names 1, 3 and 5 were lost by the decompiler.
    static let accents: [(name: String, color: Color)] = [
        ("Rojo", Color(red: 213 / 255, green: 0, blue: 28 / 255)),
        ("Azul", Color(red: 25 / 255, green: 90 / 255, blue: 210 / 255)),
        ("Verde", Color(red: 0, green: 140 / 255, blue: 70 / 255)),
        ("Naranja", Color(red: 225 / 255, green: 95 / 255, blue: 0)),
        ("Morado", Color(red: 115 / 255, green: 45 / 255, blue: 175 / 255)),
        // Android uses rgb(48,48,56), invisible on a dark background: lightened here.
        ("Grafito", Color(red: 0.6, green: 0.6, blue: 0.68)),
        ("Turquesa", Color(red: 0, green: 130 / 255, blue: 140 / 255)),
        ("Rosa", Color(red: 205 / 255, green: 30 / 255, blue: 110 / 255)),
    ]

    static func accent(_ i: Int) -> Color {
        accents[max(0, min(accents.count - 1, i))].color
    }
}

/// A model of the picker (Android MODELS: {short, long, status}). `id` is the value saved in prefs `model`.
struct BikeModel: Identifiable {
    let id: Int
    let name: String
    let label: String
    /// 0 Probada, 1 Compatible, 2 Próximamente (blocked), 3 En prueba.
    let status: Int

    var statusText: String {
        switch status {
        case 0: "Probada"
        case 1: "Compatible"
        case 3: "En prueba"
        default: "Próximamente"
        }
    }
    var blocked: Bool { status == 2 }

    /// Recovered from the decompile: RTR 200 4V (0), RTR 160 (1), Ronin (2), Jupiter (2).
    /// Not recovered: the exact indices of Ronin/Jupiter and the Raider entry (model 6 selects the Raider protocol).
    static let all: [BikeModel] = [
        BikeModel(id: 0, name: "RTR 200 4V", label: "Apache RTR 200 4V", status: 0),
        BikeModel(id: 1, name: "RTR 160", label: "Apache RTR 160 2V (tablero conectado)", status: 1),
        BikeModel(id: 2, name: "RONIN", label: "Ronin", status: 2),
        BikeModel(id: 3, name: "JUPITER", label: "Jupiter 125 / 110", status: 2),
        BikeModel(id: 6, name: "RAIDER", label: "Raider 125", status: 3),
    ]

    static func find(_ id: Int) -> BikeModel { all.first { $0.id == id } ?? all[0] }
}

enum AppRoute: Hashable {
    case navegar, moto, modelo, avisos, ajustes, viaje, sos, tecnico
}

// MARK: Shared formatting

enum Fmt {
    static func duration(ms: Double) -> String {
        let s = Int(ms / 1000)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
    static func one(_ v: Double) -> String { String(format: "%.1f", v) }
    static func date(ms: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_CR")
        f.dateFormat = "d MMM HH:mm"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
    static func distance(_ d: Double, km: Bool) -> String {
        if km { return d == d.rounded() ? "\(Int(d)) km" : "\(one(d)) km" }
        return "\(Int(d.rounded())) m"
    }
}

// MARK: Shared views

extension View {
    func card(_ fill: Color = Theme.card) -> some View {
        padding(16).background(fill, in: RoundedRectangle(cornerRadius: 18))
    }

    /// Dark page with the shared title style.
    func pageStyle(_ title: String) -> some View {
        self.background(Theme.bg.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Large tappable tile (icon + title + optional subtitle), minimum 76 pt for gloves.
struct TileLabel: View {
    let icon: String
    let title: String
    var subtitle: String?
    var tint: Color?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).frame(width: 32)
                .foregroundStyle(tint ?? .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(Theme.gray)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .card()
    }
}

/// Filled accent button with a big hit area.
struct BigButtonStyle: ButtonStyle {
    var tint: Color?
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(.white)
            .background((tint ?? .accentColor).opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: 16))
    }
}

struct StatBox: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit()).foregroundStyle(.white)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(Theme.gray)
        }
        .frame(maxWidth: .infinity)
    }
}
