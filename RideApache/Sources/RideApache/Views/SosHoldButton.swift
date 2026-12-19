import SwiftUI
import UIKit

/// SOS button: hold 3 s with a 1 s countdown and haptics (Android `sosTouch`).
/// With no contacts it sends the user to the SOS page instead of firing.
struct SosHoldButton: View {
    @Environment(AppModel.self) private var model
    @State private var left = 0
    @State private var held = false
    @State private var task: Task<Void, Never>?
    @State private var needContacts = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(Color.red.opacity(left > 0 ? 1 : 0.85))
                Circle().stroke(.white.opacity(0.4), lineWidth: 3).padding(4)
                Text(left > 0 ? "\(left)" : "SOS").font(.title.weight(.heavy)).foregroundStyle(.white)
            }
            .frame(width: 88, height: 88)
            .scaleEffect(left > 0 ? 1.08 : 1)
            .animation(.easeOut(duration: 0.2), value: left)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in begin() }
                    .onEnded { _ in end() })
            Text(left > 0 ? "Sigue presionando" : "Mantén 3 s").font(.caption2).foregroundStyle(Theme.gray)
        }
        .alert("Sin contactos de emergencia", isPresented: $needContacts) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text("Agrega al menos un contacto en Ajustes › Contactos de emergencia.")
        }
    }

    private func begin() {
        guard !held else { return }
        held = true
        task = Task { @MainActor in
            let tick = UIImpactFeedbackGenerator(style: .rigid)
            for n in stride(from: 3, to: 0, by: -1) {
                left = n
                tick.impactOccurred()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            left = 0
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            if model.safety.contacts.count == 0 { needContacts = true } else { model.safety.fireSos(fall: false) }
        }
    }

    private func end() {
        held = false
        task?.cancel()
        task = nil
        left = 0
    }
}
