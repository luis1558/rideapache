import Foundation
import RideApacheCore

/// UserDefaults access mirroring the Android SharedPreferences (docs/android-analysis.md §4).
/// `cfg` lives in `UserDefaults.standard`; the other Android files are suites with the same name.
enum Prefs {
    nonisolated(unsafe) static let cfg = UserDefaults.standard
    static func suite(_ name: String) -> UserDefaults { UserDefaults(suiteName: name) ?? .standard }

    static var model: Int { cfg.object(forKey: CfgKey.model) as? Int ?? SettingsDefaults.model }
    static var tftVar: Int { cfg.object(forKey: CfgKey.tftVar) as? Int ?? SettingsDefaults.tftVarService }
    static var h24: Bool { cfg.object(forKey: CfgKey.h24) as? Bool ?? SettingsDefaults.h24 }
    static var ch5503: Bool { cfg.object(forKey: CfgKey.ch5503) as? Bool ?? SettingsDefaults.ch5503 }
    static var rider: String { cfg.string(forKey: CfgKey.rider) ?? SettingsDefaults.rider }

    /// Usage counters (`stats` prefs: rutas, avisos, conex).
    static func bump(_ key: String) {
        let s = suite(PrefsSuite.stats)
        s.set(s.integer(forKey: key) + 1, forKey: key)
    }

    static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }
}
