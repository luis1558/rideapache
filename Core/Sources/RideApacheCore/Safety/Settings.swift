import Foundation

/// SharedPreferences names and keys of the Android app (docs/android-analysis.md §4).
/// Plain constants and typed defaults only; persistence (UserDefaults suites) lives in the app.
public enum PrefsSuite {
    public static let cfg = "cfg", sos = "sos", fuel = "fuel", oil = "oil"
    public static let stats = "stats", parking = "parking", trips = "trips", usage = "uso"
}

public enum CfgKey {
    public static let mac = "mac", name = "name", model = "model", rider = "rider", h24 = "h24"
    public static let tftVar = "tftVar", ch5503 = "ch5503", calls = "calls", msgs = "msgs"
    public static let accent = "accent", betaKey = "betaKey", updCheck = "updCheck"
    public static let askedBattery = "askedBattery", askedPhone = "askedPhone"
}
public enum SosKey {
    public static let call = "call", crash = "crash"
    public static func name(_ i: Int) -> String { "n\(i)" }
    public static func phone(_ i: Int) -> String { "p\(i)" }
}
public enum FuelKey {
    public static let odo = "odo", left = "left", price = "price", tank = "tank", kml = "kml", prevFull = "prevFull"
}
public enum OilKey { public static let last = "last", every = "every" }
public enum StatsKey { public static let rutas = "rutas", avisos = "avisos", conex = "conex" }
public enum ParkingKey { public static let lat = "lat", lon = "lon", acc = "acc", at = "at" }
public enum TripsKey {
    public static let list = "list", cur = "cur", auto = "auto", limit = "limit", best060 = "best060", record = "record"
}

/// Typed defaults, as read by the Java code (`getX(key, default)`).
public enum SettingsDefaults {
    // cfg
    public static let rider = "RIDER"
    public static let model = 0
    public static let h24 = false
    /// UI reads default 1, BikeService.var310() reads default 3 (Android inconsistency, kept).
    public static let tftVarUI = 1
    public static let tftVarService = 3
    public static let ch5503 = false
    public static let calls = true
    public static let msgs = true
    public static let accent = 0
    public static let betaKey = ""
    public static let updCheck: Int64 = 0
    public static let askedBattery = false
    public static let askedPhone = false
    // sos
    public static let sosCall = true
    public static let sosCrash = true
    // fuel
    public static let fuelOdo: Int64 = -1
    public static let fuelPrice: Float = 0
    public static let fuelTank: Float = Fuel.defaultTank
    public static let fuelKml: Float = 0          // unset; Fuel.kml falls back to 35
    public static let fuelPrevFull = false
    // oil
    public static let oilLast: Int64 = -1
    public static let oilEvery = Oil.defaultEvery
    public static let oilMinEvery = Oil.minEvery
    // stats
    public static let counter = 0
    // parking
    public static let parkingAcc: Float = 0
    public static let parkingAt: Int64 = 0
    // trips
    public static let tripsList = "[]"
    public static let tripsAuto = true
    public static let tripsLimit = 0
    public static let best060: Float = 0
    public static let record: Float = 0
}
