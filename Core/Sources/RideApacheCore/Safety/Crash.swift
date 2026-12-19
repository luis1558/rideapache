import Foundation

public enum CrashEvent: Sendable, Equatable {
    /// Impact seen while moving; watching for the bike to stop.
    case impactDetected(g: Float)
    /// Impact but the bike never stopped within 15 s.
    case falseAlarm
    /// Countdown started (notify the user, schedule `countdownTick` now, then every 1 s).
    case countdownStarted
    /// One countdown second. `dashText` goes to the dash as alert "caida" for `alertMs`.
    case countdown(left: Int, dashText: String, alertMs: Int, vibrateMs: Int, notify: Bool)
    /// Countdown reached 0: fire `Sos.fire(fall: true)`.
    case fireSos
    /// User tapped "Estoy bien" (`wasActive`: a countdown was running).
    case cancelled(wasActive: Bool)
}

/// Port of Crash.java + Crash$1 (watch) + Crash$2 (countdown). Pure; the caller injects time and sensor data.
public final class CrashDetector {
    public static let impactG: Float = 4.0
    /// Java divides by the float 9.81 (decompiled 1092416963), not 9.80665.
    public static let gravityDivisor: Float = 9.81
    public static let minSpeedKmh: Float = 25
    public static let movingWindowMs: Double = 5000
    public static let stillMaxKmh: Float = 3
    public static let stillNeededMs: Double = 3000
    public static let falseAlarmMs: Double = 15000
    public static let countdownSeconds = 30
    public static let watchIntervalMs = 500
    public static let tickIntervalMs = 1000
    public static let alertMs = 2000

    /// Seconds left in the countdown; -1 when inactive (Crash.left).
    public private(set) var left = -1
    public private(set) var impactAt: Double?
    public private(set) var stillSince: Double?
    public private(set) var movingAt: Double = -.infinity   // "never"
    public private(set) var peak: Float = 0
    public init() {}

    /// Android: sqrt(x²+y²+z²)/9.81 with x,y,z in m/s² (float arithmetic like Java).
    public static func g(metersPerSecond2 x: Float, _ y: Float, _ z: Float) -> Float {
        Float(Double(x * x + y * y + z * z).squareRoot()) / gravityDivisor
    }
    /// iOS CoreMotion: acceleration is already in g.
    public static func g(g x: Float, _ y: Float, _ z: Float) -> Float {
        Float(Double(x * x + y * y + z * z).squareRoot())
    }

    /// Crash.speed(): bike speed when fresh, else GPS speed (negative = unknown).
    public static func speed(bikeFresh: Bool, bikeSpeedKmh: Float, gpsKmh: Float) -> Float {
        bikeFresh ? bikeSpeedKmh : gpsKmh
    }

    /// onSensorChanged with the magnitude already in g.
    public func onImpact(g: Float, nowMs: Double, enabled: Bool, contactCount: Int) -> [CrashEvent] {
        guard g >= Self.impactG, left < 0, impactAt == nil else { return [] }
        guard nowMs - movingAt <= Self.movingWindowMs else { return [] }
        guard enabled, contactCount != 0 else { return [] }
        impactAt = nowMs
        peak = g
        stillSince = nil
        return [.impactDetected(g: g)]
    }

    /// Crash$1.run, every 500 ms.
    public func watchTick(nowMs: Double, speedKmh: Float) -> [CrashEvent] {
        var events: [CrashEvent] = []
        if speedKmh >= Self.minSpeedKmh { movingAt = nowMs }
        if let impact = impactAt, left < 0 {
            if speedKmh < 0 || speedKmh > Self.stillMaxKmh {
                stillSince = nil
            } else if stillSince == nil {
                stillSince = nowMs
            }
            if let still = stillSince, nowMs - still >= Self.stillNeededMs {
                impactAt = nil
                events += begin()
            } else if nowMs - impact > Self.falseAlarmMs {
                impactAt = nil
                events.append(.falseAlarm)
            }
        }
        return events
    }

    /// Crash.begin(): start the 30 s countdown (also used by the test button).
    public func begin() -> [CrashEvent] {
        left = Self.countdownSeconds
        return [.countdownStarted]
    }

    /// Crash$2.run: call right after `countdownStarted`, then every 1000 ms while `isCounting`.
    public func countdownTick() -> [CrashEvent] {
        guard left >= 0 else { return [] }
        if left == 0 {
            left = -1
            return [.fireSos]
        }
        let ev = CrashEvent.countdown(left: left, dashText: "CAIDA? SOS EN \(left) S",
                                      alertMs: Self.alertMs, vibrateMs: left > 10 ? 200 : 400,
                                      notify: left % 5 == 0)
        left -= 1
        return [ev]
    }

    /// True while a countdown is running (tick must be rescheduled).
    public var isCounting: Bool { left >= 0 }

    /// Crash.cancel(): "Estoy bien". The caller also clears dash alert "caida".
    public func cancel() -> [CrashEvent] {
        let was = left >= 0
        left = -1
        return [.cancelled(wasActive: was)]
    }
}
