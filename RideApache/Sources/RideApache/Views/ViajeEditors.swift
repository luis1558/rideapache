import RideApacheCore
import SwiftUI

/// Android `editOil`: last change, interval, "Lo cambié hoy".
struct OilEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var last = ""
    @State private var every = ""
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Último cambio") {
                    TextField("Km del último cambio", text: $last).keyboardType(.numberPad)
                    TextField("Cada cuántos km (mín. 100)", text: $every).keyboardType(.numberPad)
                }
                Section {
                    if let left = model.safety.oil.left(odo3: Int64(model.bike.data.odo3)) {
                        Text(left > 0 ? "Faltan \(left) km para el cambio" : "Toca cambio de aceite")
                    } else {
                        Text("Conecta la moto para leer el odómetro").foregroundStyle(Theme.gray)
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(Theme.gray) }
                }
                Section {
                    Button("Lo cambié hoy") { changedToday() }.frame(minHeight: 44)
                    Button("Guardar") { save() }.frame(minHeight: 44)
                }
            }
            .navigationTitle("Cambio de aceite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .onAppear {
                let s = model.safety.oil.state
                last = s.last >= 0 ? "\(s.last)" : ""
                every = "\(s.every)"
            }
        }
    }

    private func changedToday() {
        let interval = Int(every)
        if let m = model.safety.oil.markChanged(odo3: Int64(model.bike.data.odo3), every: interval) {
            model.safety.persistOil()
            message = m
            let s = model.safety.oil.state
            last = "\(s.last)"; every = "\(s.every)"
        } else {
            message = "Conecta la moto para leer el odómetro"
        }
    }

    private func save() {
        let oil = model.safety.oil
        oil.set(last: Int64(last) ?? -1, every: Int(every) ?? oil.state.every)
        model.safety.persistOil()
        dismiss()
    }
}

/// Android `editFuel`: record a fill (liters, price, full) and the tank size.
struct FuelEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var liters = ""
    @State private var price = ""
    @State private var full = true
    @State private var tank = ""
    @State private var message = ""

    private func num(_ s: String) -> Float { Float(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section("Llenada") {
                    TextField("Litros", text: $liters).keyboardType(.decimalPad)
                    TextField("Total pagado (opcional)", text: $price).keyboardType(.decimalPad)
                    Toggle("Tanque lleno", isOn: $full)
                    Button("Guardar llenada") { fill() }.frame(minHeight: 44)
                }
                Section("Tanque") {
                    TextField("Capacidad en litros", text: $tank).keyboardType(.decimalPad)
                    Button("Guardar capacidad") { saveTank() }.frame(minHeight: 44)
                }
                Section {
                    let odo = Int64(model.bike.data.odo3)
                    let r = model.safety.fuel.rangeKm(odo3: odo)
                    Text(r >= 0 ? "Autonomía estimada ~\(r) km" : "Sin llenada registrada")
                    Text("Rendimiento: \(String(format: "%.1f", Double(model.safety.fuel.kml))) km/L\(model.safety.fuel.real ? "" : " (estimado)")")
                        .foregroundStyle(Theme.gray)
                    if !message.isEmpty { Text(message).foregroundStyle(Theme.orange) }
                }
            }
            .navigationTitle("Gasolina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .onAppear { tank = String(format: "%g", Double(model.safety.fuel.tank)) }
        }
    }

    private func fill() {
        let msg = model.safety.fuel.fill(liters: num(liters), price: num(price), full: full,
                                         odo3: Int64(model.bike.data.odo3))
        model.safety.persistFuel()
        message = msg
        if msg != Fuel.notConnected { liters = ""; price = "" }
    }

    private func saveTank() {
        if model.safety.fuel.setTank(num(tank)) {
            model.safety.persistFuel()
            message = "Capacidad guardada"
        } else {
            message = "La capacidad debe estar entre 3 y 40 litros"
        }
    }
}
