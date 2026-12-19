import CoreBluetooth
import CoreLocation
import SwiftUI
import UserNotifications

/// Orange "Arreglar ›" bar shown when Bluetooth, location or notification permissions are missing.
struct SetupBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var btMissing = false
    @State private var notifMissing = false

    private var locMissing: Bool {
        let a = model.location.authorization
        return a != .authorizedAlways && a != .authorizedWhenInUse
    }

    private var missing: [String] {
        var m: [String] = []
        if btMissing { m.append("Bluetooth") }
        if locMissing { m.append("ubicación") }
        if notifMissing { m.append("notificaciones") }
        return m
    }

    var body: some View {
        Group {
            if !missing.isEmpty {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("Falta permiso: \(missing.joined(separator: ", "))")
                            .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Spacer()
                        Text("Arreglar ›").font(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(minHeight: 48)
                    .padding(.horizontal, 14)
                    .background(Theme.orange, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .task(id: scenePhase) { await refresh() }
    }

    private func refresh() async {
        btMissing = CBCentralManager.authorization != .allowedAlways
        let s = await UNUserNotificationCenter.current().notificationSettings()
        notifMissing = s.authorizationStatus == .denied
    }
}
