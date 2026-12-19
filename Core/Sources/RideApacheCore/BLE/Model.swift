import Foundation

/// Which dash protocol a saved `model` selects (BikeService.is160 / isRaider; prefs `cfg.model`).
public enum DashProtocol: Sendable, Equatable {
    case apacheClassic   // Android `!tft` service 00005500
    case tft310          // TVSM service, default TFT
    case tft160          // model == 1
    case raider          // model == 6

    /// Classic vs TFT is decided by the discovered GATT service; `model` only picks the TFT flavour.
    public static func tft(forModel model: Int) -> DashProtocol {
        switch model {
        case 1: return .tft160
        case 6: return .raider
        default: return .tft310
        }
    }

    /// Initial XOR key after discovering the TVSM service (160: 235, Raider: 0, else 234).
    public var initialXorKey: Int {
        switch self {
        case .tft160: return 235
        case .raider: return 0
        default: return 234
        }
    }

    /// Raider's key is fixed from the start (`keyFixed`).
    public var keyFixedAtStart: Bool { self == .raider }
}

/// Calendar fields the keep-alive frames need (injected so tests are deterministic).
public struct ClockFields: Sendable, Equatable {
    public var hour24: Int, minute: Int, second: Int
    public var day: Int, month: Int, year: Int
    public init(hour24: Int, minute: Int, second: Int, day: Int, month: Int, year: Int) {
        self.hour24 = hour24; self.minute = minute; self.second = second
        self.day = day; self.month = month; self.year = year
    }
    /// Java `Calendar.HOUR` (0-11) with 0 mapped to 12.
    var hour12: Int { let h = hour24 % 12; return h == 0 ? 12 : h }
    var isPM: Bool { hour24 >= 12 }
}
