import Foundation

public struct OilState: Sendable, Equatable {
    public var last: Int64 = -1      // km of last change, -1 unset
    public var every: Int = Oil.defaultEvery
    public init() {}
}

public struct OilAlert: Sendable, Equatable {
    public var dashText: String
    public var alertMs: Int          // 10000
}

/// Port of Oil.java. `odo3` is BikeData.odo3 (0.1 km units, -1 unknown).
public final class Oil {
    public static let defaultEvery = 2500
    public static let minEvery = 100
    public static let alertWithinKm: Int64 = 100
    public static let alertEveryMs: Double = 7_200_000

    public var state: OilState
    /// "-inf" = never alerted (Java compared against epoch 0).
    public private(set) var lastAlertMs: Double = -.infinity
    public init(state: OilState = OilState()) { self.state = state }

    /// Oil.odoKm.
    public static func odoKm(_ odo3: Int64) -> Int64 { odo3 >= 0 ? odo3 / 10 : -1 }

    /// Oil.set: `every` is clamped to >= 100.
    public func set(last: Int64, every: Int) {
        state.last = last
        state.every = Swift.max(Self.minEvery, every)
    }

    /// Oil.left: km to next change; nil when odometer or last change unknown.
    public func left(odo3: Int64) -> Int64? {
        let odo = Self.odoKm(odo3)
        guard odo >= 0, state.last >= 0 else { return nil }
        return state.last + Int64(state.every) - odo
    }

    /// Oil.check: alert at <=100 km left, at most once per 2 h.
    public func check(odo3: Int64, nowMs: Double) -> OilAlert? {
        guard let l = left(odo3: odo3), l <= Self.alertWithinKm else { return nil }
        guard nowMs - lastAlertMs >= Self.alertEveryMs else { return nil }
        lastAlertMs = nowMs
        return OilAlert(dashText: l > 0 ? "ACEITE EN \(l) KM" : "TOCA CAMBIO ACEITE", alertMs: 10000)
    }

    /// "Lo cambié hoy": last = current odometer km, optional new interval (else kept).
    /// Returns the toast "Listo: próximo cambio a los N km", nil when the odometer is unknown.
    @discardableResult
    public func markChanged(odo3: Int64, every: Int? = nil) -> String? {
        let odo = Self.odoKm(odo3)
        guard odo >= 0 else { return nil }
        let interval = every ?? state.every
        set(last: odo, every: interval)
        // Java adds the unclamped interval in the toast.
        return "Listo: próximo cambio a los \(odo + Int64(interval)) km"
    }
}
