import Foundation

public struct FuelAlert: Sendable, Equatable {
    public var level: Int          // 1 (<=40 km) or 2 (<=15 km)
    public var rangeKm: Int
    public var dashText: String    // "GASOLINA ~n KM"
    public var alertMs: Int        // 10000
}

/// Persisted fuel prefs (`fuel`). Floats mirror Java `float` arithmetic.
public struct FuelState: Sendable, Equatable {
    public var odo: Int64 = -1          // `odo`: bike odometer (0.1 km units) at last fill, -1 none
    public var left: Float?             // `left`: litres at last fill; nil = unset (defaults to tank)
    public var price: Float = 0
    public var tank: Float?             // nil = default 12 L
    public var kml: Float = 0           // 0 = unset (default 35)
    public var prevFull = false
    public init() {}
}

/// Port of Fuel.java. `odo3` is BikeData.odo3 (0.1 km units, -1 unknown).
public final class Fuel {
    public static let defaultTank: Float = 12      // bits 1094713344 / field 16704
    public static let defaultKml: Float = 35       // bits 1108082688 / field 16908
    public static let oldBlend: Float = 0.4        // bits 1053609165
    public static let newBlend: Float = 0.6        // bits 1058642330
    /// Java accepts a measured km/L only when 8 < v < 90 (bits 1090519040 / 1119092736).
    public static let kmlMin: Float = 8
    public static let kmlMax: Float = 90
    public static let minFillLiters: Float = 0.5   // bits 1056964608
    public static let tankMin: Float = 3, tankMax: Float = 40
    public static let notConnected = "Conectá la moto para leer el odómetro"

    public var state: FuelState
    /// Highest alert level already shown since the last fill (Fuel.warned).
    public private(set) var warned = 0
    public init(state: FuelState = FuelState()) { self.state = state }

    public var tank: Float { state.tank ?? Self.defaultTank }
    public var kml: Float { state.kml > 0 ? state.kml : Self.defaultKml }
    public var configured: Bool { state.odo >= 0 }
    /// Fuel.real: km/L measured at least once.
    public var real: Bool { state.kml > 0 }

    /// Fuel.setTank: accepted only for 3 < litres < 40. Returns whether stored.
    @discardableResult
    public func setTank(_ liters: Float) -> Bool {
        guard liters > Self.tankMin, liters < Self.tankMax else { return false }
        state.tank = liters
        return true
    }

    /// Fuel.tripL: litres used for `km`.
    public func tripL(km: Double) -> Float { Float(km / Double(kml)) }

    /// Fuel.leftL: litres now, or -1 when never filled.
    public func leftL(odo3: Int64) -> Float {
        guard state.odo >= 0 else { return -1 }
        let base = state.left ?? tank
        if odo3 >= state.odo {
            return Swift.max(0, base - (Float(odo3 - state.odo) / 10) / kml)
        }
        return base
    }

    /// Fuel.rangeKm: Math.round(left * kml), -1 when not configured.
    public func rangeKm(odo3: Int64) -> Int {
        let l = leftL(odo3: odo3)
        guard l >= 0 else { return -1 }
        return Int((l * kml + 0.5).rounded(.down))
    }

    /// Fuel.fill. `price` is the total paid (0 = unknown); returns the toast message.
    public func fill(liters: Float, price total: Float, full: Bool, odo3: Int64) -> String {
        let v0 = odo3
        guard v0 >= 0 else { return Self.notConnected }
        var liters = liters
        if liters > 0 && total > 0 {
            state.price = total / liters
        } else if liters <= 0 && total > 0 && state.price > 0 {
            liters = total / state.price
        }
        let prev = state.odo
        var msg: String
        if !full || prev < 0 || !(liters > Self.minFillLiters) || !(v0 > prev) || !state.prevFull {
            msg = full ? "Llenada guardada. Con la próxima calculo tu km/L real" : "Guardado"
        } else {
            let measured = (Float(v0 - prev) / 10) / liters
            if measured <= Self.kmlMin || measured >= Self.kmlMax {
                msg = "Llenada guardada"
            } else {
                let old = state.kml
                state.kml = old > 0 ? (old * Self.oldBlend + Self.newBlend * measured) : measured
                msg = "Rendimiento: " + String(format: "%.1f", locale: nil, Double(measured)) + " km/L"
            }
        }
        if !full {
            let newLeft = Swift.min(tank, leftL(odo3: odo3) + Swift.max(0, liters))
            state.odo = v0; state.left = newLeft; state.prevFull = false
        } else {
            state.odo = v0; state.left = tank; state.prevFull = true
        }
        warned = 0
        return msg
    }

    /// Fuel.check (called on every odometer frame). Returns the alert to show once per level.
    public func check(odo3: Int64) -> FuelAlert? {
        guard configured else { return nil }
        let range = rangeKm(odo3: odo3)
        guard range >= 0 else { return nil }
        let level = range > 15 ? (range > 40 ? 0 : 1) : 2
        if level == 0 { warned = 0; return nil }
        guard level > warned else { return nil }
        warned = level
        return FuelAlert(level: level, rangeKm: range, dashText: "GASOLINA ~\(range) KM", alertMs: 10000)
    }
}
