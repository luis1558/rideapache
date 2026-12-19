import Foundation

/// Live data from characteristic 5501 (Apache classic only). Port of BikeData.rx.
public struct BikeData: Sendable, Equatable {
    public var speed = -1
    public var rpm = -1
    public var z = -1
    public var p = -1
    public var odo3 = -1          // 24-bit odometer, unit 0.1 km (-1 = unknown; the decompiler printed -1 as 255)
    public var odo2 = -1
    public var maxSpeed = 0
    public var maxRpm = 0
    /// Millisecond timestamps of the last 'A' frame / last 'O' frame (0 = never).
    public var at = 0.0
    public var atOdo = 0.0

    public init() {}

    /// Events a parsed frame produces for other modules.
    public enum Event: Equatable, Sendable {
        case speed(Int)
        case odometer(Int)   // valid odo3 (0 < odo3 < 9_999_999) -> TripTracker.bikeOdo, Oil.check, Fuel.check
        case odometerChanged // odo parsed but out of range: Oil/Fuel check still run
    }

    public func isFresh(nowMs: Double) -> Bool { nowMs - at < 3000 }

    public mutating func reset() { maxSpeed = 0; maxRpm = 0 }

    /// Parses one notification. `characteristic` is the short UUID ("5501").
    @discardableResult
    public mutating func rx(characteristic: String, bytes b: [UInt8], nowMs: Double) -> [Event] {
        guard characteristic == "5501", b.count >= 2 else { return [] }
        switch b[0] {
        case 65: // 'A'
            guard b.count >= 6 else { return [] }
            let spd = Int(b[1])
            let rpm = Int(b[5]) | (Int(b[4]) << 8)
            guard spd <= 250, rpm <= 16_000 else { return [] }
            speed = spd; self.rpm = rpm; at = nowMs
            maxSpeed = max(maxSpeed, spd); maxRpm = max(maxRpm, rpm)
            return [.speed(spd)]
        case 90: // 'Z'
            z = Int(b[1]); return []
        case 79: // 'O'
            guard b.count >= 4 else { return [] }
            odo3 = (Int(b[1]) << 16) | (Int(b[2]) << 8) | Int(b[3])
            odo2 = (Int(b[2]) << 8) | Int(b[3])
            atOdo = nowMs
            return (odo3 > 0 && odo3 < 9_999_999) ? [.odometer(odo3)] : [.odometerChanged]
        case 80: // 'P'
            p = Int(b[1]); return []
        default:
            return []
        }
    }
}
