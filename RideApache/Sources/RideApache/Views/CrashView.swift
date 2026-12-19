import SwiftUI

/// Full-screen "¿Estás bien?" countdown while the crash countdown is active.
struct CrashView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 72)).foregroundStyle(.yellow)
            Text("¿Estás bien?").font(.system(size: 40, weight: .heavy))
            Text("\(max(0, model.safety.countdownLeft))")
                .font(.system(size: 120, weight: .heavy).monospacedDigit())
            Text("Enviando SOS a tus contactos si no respondes")
                .font(.headline).multilineTextAlignment(.center).opacity(0.9)
            Spacer()
            Button("Estoy bien") { model.safety.cancelCrash() }
                .font(.title.bold())
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(.white, in: RoundedRectangle(cornerRadius: 24))
                .foregroundStyle(.red)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.red.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
