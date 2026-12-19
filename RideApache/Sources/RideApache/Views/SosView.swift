import Contacts
import ContactsUI
import RideApacheCore
import SwiftUI

/// Android `sos` page: 3 contacts, call-first switch, crash detection, tests.
struct SosView: View {
    @Environment(AppModel.self) private var model
    @State private var picking: Slot?
    @State private var callFirst = true
    @State private var crashOn = true

    struct Slot: Identifiable { let id: Int }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("Si te caes o pulsas SOS, se prepara un mensaje con tu ubicación para estos contactos. Tú confirmas el envío.")
                    .font(.footnote).foregroundStyle(Theme.gray)
                ForEach(0..<SosContacts.max, id: \.self) { i in contactRow(i) }
                Toggle("Llamar al primer contacto", isOn: $callFirst)
                    .frame(minHeight: 56).card()
                    .onChange(of: callFirst) { _, v in model.safety.callFirst = v }
                Toggle(isOn: $crashOn) {
                    VStack(alignment: .leading) {
                        Text("Detección de caídas").font(.headline)
                        Text("Avisa a tus contactos si sufres un golpe fuerte y no respondes en 30 s")
                            .font(.footnote).foregroundStyle(Theme.gray)
                    }
                }
                .frame(minHeight: 56).card()
                .onChange(of: crashOn) { _, v in model.safety.crashEnabled = v }
                Button("Probar SOS") { model.safety.fireSos(fall: false) }
                    .buttonStyle(BigButtonStyle(tint: .red))
                    .disabled(model.safety.contacts.count == 0)
                Button("Probar detección de caída") { model.safety.beginCrashCountdown() }
                    .buttonStyle(BigButtonStyle(tint: Theme.soft))
                    .disabled(model.safety.contacts.count == 0)
                if !model.safety.statusText.isEmpty {
                    Text(model.safety.statusText).font(.footnote).foregroundStyle(Theme.gray)
                }
            }
            .padding(16)
        }
        .pageStyle("Contactos de emergencia")
        .onAppear {
            callFirst = model.safety.callFirst
            crashOn = model.safety.crashEnabled
        }
        .sheet(item: $picking) { slot in
            ContactPicker { name, phone in
                model.safety.setContact(slot.id, name: name, phone: phone)
                picking = nil
            } onCancel: { picking = nil }
            .ignoresSafeArea()
        }
    }

    private func contactRow(_ i: Int) -> some View {
        let c = model.safety.contacts.slots[i]
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Contacto \(i + 1)").font(.caption).foregroundStyle(Theme.gray)
                Text(c.map { $0.name ?? $0.phone } ?? "Sin elegir").font(.headline).foregroundStyle(.white)
                if let c, c.name != nil { Text(c.phone).font(.footnote).foregroundStyle(Theme.gray) }
            }
            Spacer()
            if c != nil {
                Button { model.safety.clearContact(i) } label: {
                    Image(systemName: "trash").frame(width: 48, height: 48)
                }
            }
            Button(c == nil ? "Elegir" : "Cambiar") { picking = Slot(id: i) }
                .frame(minHeight: 48)
        }
        .card()
    }
}

/// `CNContactPickerViewController` limited to phone numbers: tapping a number selects it.
struct ContactPicker: UIViewControllerRepresentable {
    let onPick: (String?, String) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        vc.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    @MainActor final class Coordinator: NSObject, @preconcurrency CNContactPickerDelegate {
        let onPick: (String?, String) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (String?, String) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick; self.onCancel = onCancel
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            guard let phone = (property.value as? CNPhoneNumber)?.stringValue else { onCancel(); return }
            let name = CNContactFormatter.string(from: property.contact, style: .fullName)
            onPick(name, phone)
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { onCancel() }
    }
}
