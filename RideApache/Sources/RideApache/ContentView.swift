import MessageUI
import RideApacheCore
import SwiftUI

/// Root: navigation stack of pages, crash cover and SOS compose sheet.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(CfgKey.accent) private var accent = 0
    @State private var path: [AppRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(path: $path)
                .navigationDestination(for: AppRoute.self) { route in
                    destination(route)
                }
        }
        .tint(Theme.accent(accent))
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: .constant(model.safety.countdownLeft >= 0)) {
            CrashView()
        }
        .sheet(isPresented: sosBinding) {
            SosComposeSheet()
        }
    }

    private var sosBinding: Binding<Bool> {
        Binding(
            get: { model.safety.pendingSos != nil },
            set: { if !$0 { model.safety.completeSos() } })
    }

    @ViewBuilder
    private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .navegar: NavegarView()
        case .moto: MotoView()
        case .modelo: ModelPickerView()
        case .avisos: AvisosView()
        case .ajustes: AjustesView(path: $path)
        case .viaje: ViajeView()
        case .sos: SosView()
        case .tecnico: TecnicoView()
        }
    }
}

/// Presents `MessageComposeView` for `safety.pendingSos`; completeSos() runs when it closes.
struct SosComposeSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let plan = model.safety.pendingSos {
            if MFMessageComposeViewController.canSendText() {
                MessageComposeView(recipients: plan.recipients.map(\.phone), body: plan.message) { _ in
                    model.safety.completeSos()
                }
                .ignoresSafeArea()
            } else {
                VStack(spacing: 16) {
                    Text("Este iPhone no puede enviar SMS").font(.headline)
                    Text(plan.message).font(.footnote).foregroundStyle(Theme.gray)
                    ShareLink(item: plan.message) { Text("Compartir mensaje") }
                        .buttonStyle(BigButtonStyle())
                    Button("Continuar") { model.safety.completeSos() }
                        .buttonStyle(BigButtonStyle(tint: Theme.soft))
                }
                .padding()
            }
        }
    }
}
