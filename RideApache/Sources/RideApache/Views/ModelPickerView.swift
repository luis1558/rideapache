import RideApacheCore
import SwiftUI

/// Android `pickModel`: saves prefs `model`; status 2 entries are blocked.
struct ModelPickerView: View {
    @AppStorage(CfgKey.model) private var modelId = SettingsDefaults.model
    @State private var message = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if !message.isEmpty {
                    Text(message).font(.subheadline).foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity, alignment: .leading).card()
                }
                ForEach(BikeModel.all) { m in
                    Button { choose(m) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.label).font(.headline)
                                    .foregroundStyle(m.blocked ? Theme.gray : .white)
                                Text(m.statusText).font(.caption).foregroundStyle(Theme.gray)
                            }
                            Spacer()
                            if m.id == modelId { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                            if m.blocked { Image(systemName: "lock.fill").foregroundStyle(Theme.gray) }
                        }
                        .frame(minHeight: 60)
                        .card(m.id == modelId ? Theme.soft : Theme.card)
                    }
                }
            }
            .padding(16)
        }
        .pageStyle("Tu moto")
    }

    private func choose(_ m: BikeModel) {
        if m.blocked {
            message = "\(m.label) todavía no es compatible. Próximamente."
            return
        }
        modelId = m.id
        dismiss()
    }
}
