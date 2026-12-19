import Foundation

/// A saved trip (JSON in prefs `trips.list`, newest first, max 50).
public struct TripRecord: Codable, Sendable, Equatable {
    public var start: Int      // epoch ms
    public var end: Int
    public var max: Double     // km/h, 1 decimal
    public var km: Double      // 1 decimal
    public var moving: Int     // ms
    public var litros: Double? // 2 decimals
    public var rpm: Int?
    public var vmax: Int?
    public init(start: Int, end: Int, max: Double, km: Double, moving: Int, litros: Double? = nil, rpm: Int? = nil, vmax: Int? = nil) {
        self.start = start; self.end = end; self.max = max; self.km = km; self.moving = moving
        self.litros = litros; self.rpm = rpm; self.vmax = vmax
    }
}

/// Persistence boundary (the app implements it with files / UserDefaults).
public protocol TripStore: AnyObject {
    var list: [TripRecord] { get set }
    var current: TripRecord? { get set }   // `cur` snapshot
    var best060: Double { get set }
    var record: Double { get set }
}

public final class InMemoryTripStore: TripStore, @unchecked Sendable {
    public var list: [TripRecord] = []
    public var current: TripRecord?
    public var best060: Double = 0
    public var record: Double = 0
    public init() {}
}

public struct LocationFix: Sendable, Equatable {
    public var lat: Double, lon: Double
    public var timeMs: Double
    public var accuracy: Double?     // metres; nil = unknown
    public var speed: Double?        // m/s; nil = unknown (iOS: negative means unknown)
    public init(lat: Double, lon: Double, timeMs: Double, accuracy: Double? = nil, speed: Double? = nil) {
        self.lat = lat; self.lon = lon; self.timeMs = timeMs; self.accuracy = accuracy; self.speed = speed
    }
    var coordinate: Coordinate { Coordinate(lat: lat, lon: lon) }
}

public enum TripEvent: Sendable, Equatable {
    case tripStarted
    case tripSaved(TripRecord)
    case speedAlert(String, durationMs: Int)   // dash alert "VELOCIDAD n" + beep
    case zeroToSixty(Double)
}

/// Port of TripTracker: pure state machine (GPS fixes + bike speed/odometer in, events out).
public final class TripTracker: @unchecked Sendable {
    public static let limits = [0, 80, 90, 100, 110, 120]

    // Exposed state (TripTracker statics).
    public private(set) var distM = 0.0
    public private(set) var maxSpeed = 0.0
    public private(set) var movingMs = 0.0
    public private(set) var startAt = 0.0
    public private(set) var riding = false
    public private(set) var speedNow = -1.0
    public private(set) var last060 = 0.0
    public private(set) var lastFix: LocationFix?
    public private(set) var lastFixAt = 0.0

    // Prefs.
    public var auto = true { didSet { if !auto { riding = true } } }
    public var limit = 0
    /// Fuel.kml, used for `litros` (Fuel.tripL = km / kml) when saving.
    public var kmPerLiter = 25.0

    public let store: TripStore

    private var fastSince = 0.0, stillSince = 0.0, lastSnap = -Double.infinity, lastBikeT = 0.0
    private var overSince = 0.0, lastBeep = -Double.infinity, from0 = 0.0
    // -infinity = "never" (Android compares against epoch ms, so 0 meant long ago).
    private var lastOdo = -1, odoAt = -Double.infinity
    /// Max rpm / speed seen from the bike this trip (BikeData.maxRpm / maxSpeed).
    public var bikeMaxRpm = 0
    public var bikeMaxSpeed = 0

    public init(store: TripStore) { self.store = store }

    // MARK: lifecycle

    /// TripTracker.start: recover a crashed trip, then init state.
    public func start(nowMs: Double) {
        recover()
        if startAt == 0 { reset(nowMs: nowMs) }
        if !auto { riding = true }
    }

    public func reset(nowMs: Double) {
        maxSpeed = 0; distM = 0; movingMs = 0; startAt = nowMs; speedNow = -1
        bikeMaxRpm = 0; bikeMaxSpeed = 0
        lastFix = nil
    }

    /// TripTracker.recover: a `cur` snapshot with km >= 0.3 becomes the newest saved trip.
    public func recover() {
        guard let cur = store.current, !riding else { return }
        store.current = nil
        if cur.km >= 0.3 { store.list = Array(([cur] + store.list).prefix(50)) }
    }

    /// TripTracker.save (also the 10-min auto save). Returns the saved trip, if any.
    @discardableResult
    public func save(nowMs: Double) -> TripRecord? {
        riding = !auto
        store.current = nil
        guard startAt != 0, distM >= 300 else {
            distM = 0; maxSpeed = 0; movingMs = 0; startAt = nowMs
            return nil
        }
        let km = (distM / 100).rounded() / 10
        let r = TripRecord(
            start: Int(startAt), end: Int(nowMs),
            max: (maxSpeed * 10).rounded() / 10, km: km, moving: Int(movingMs),
            litros: ((distM / 1000 / kmPerLiter) * 100).rounded() / 100,
            rpm: bikeMaxRpm > 0 ? bikeMaxRpm : nil, vmax: bikeMaxRpm > 0 ? bikeMaxSpeed : nil)
        store.list = Array(([r] + store.list).prefix(50))
        distM = 0; maxSpeed = 0; movingMs = 0; startAt = nowMs
        return r
    }

    /// "Viaje nuevo".
    @discardableResult
    public func newTrip(nowMs: Double) -> TripRecord? {
        let r = save(nowMs: nowMs)
        reset(nowMs: nowMs)
        return r
    }

    func snapshot(nowMs: Double) {
        store.current = TripRecord(start: Int(startAt), end: Int(nowMs), max: (maxSpeed * 10).rounded() / 10,
                                   km: (distM / 100).rounded() / 10, moving: Int(movingMs))
    }

    public var avgKmh: Double { movingMs >= 5000 ? (distM / 1000) / (movingMs / 3_600_000) : 0 }

    /// Cycles the speed limit 0/80/90/100/110/120 (TripTracker.nextLimit).
    public func nextLimit() -> Int {
        let i = Self.limits.firstIndex(of: limit) ?? 0
        limit = Self.limits[(i + 1) % Self.limits.count]
        return limit
    }

    // MARK: inputs

    /// Bike odometer (BikeData 'O', unit 0.1 km). Adds delta*100 m to the distance when 0 < delta <= 50.
    public func bikeOdo(_ odo: Int, nowMs: Double) {
        if lastOdo >= 0 && riding {
            let d = odo - lastOdo
            if d > 0 && d <= 50 { distM += Double(d) * 100 }
        }
        if lastOdo < 0 || odo >= lastOdo { lastOdo = odo }
        odoAt = nowMs
    }

    /// Bike speed in km/h (BikeData 'A').
    public func onBike(speed: Int, nowMs: Double) -> [TripEvent] {
        guard speed >= 0, speed <= 250 else { return [] }
        if riding, lastBikeT > 0 {
            let dt = nowMs - lastBikeT
            if speed > 3 && dt > 0 && dt < 10_000 { movingMs += dt }
            if Double(speed) > maxSpeed { maxSpeed = Double(speed) }
        }
        lastBikeT = nowMs
        return tick(Double(speed), nowMs)
    }

    /// One GPS fix. `bikeFresh` is BikeData.fresh().
    public func onLocation(_ loc: LocationFix, bikeFresh: Bool, nowMs: Double) -> [TripEvent] {
        if let acc = loc.accuracy, acc > 25 {
            if !bikeFresh { speedNow = -1 }
            return []
        }
        var speed = -1.0
        if let s = loc.speed, s >= 0 { speed = s * 3.6 }
        if speed > 200 { speed = -1 }
        let odoFresh = nowMs - odoAt < 120_000
        if let prev = lastFix {
            let jump = prev.coordinate.distance(to: loc.coordinate)
            let dt = loc.timeMs - prev.timeMs
            if speed < 0 && dt > 0 { speed = jump / (dt / 1000) * 3.6 }
            let computed = dt > 0 ? jump / (dt / 1000) * 3.6 : speed
            let maxJump = Swift.max(150, dt / 1000 * 70)
            if riding && !odoFresh && speed > 3 && speed < 200 && jump < maxJump { distM += jump }
            if riding && !bikeFresh && speed > 3 && dt > 0 && dt < 10_000 { movingMs += dt }
            if riding && !bikeFresh && speed > maxSpeed && speed < 200 && abs(speed - computed) < 25 { maxSpeed = speed }
        }
        lastFix = loc
        lastFixAt = nowMs
        return bikeFresh ? [] : tick(speed, nowMs)
    }

    // MARK: tick

    func tick(_ speed: Double, _ now: Double) -> [TripEvent] {
        var events: [TripEvent] = []
        if !auto { riding = true }
        if riding {
            if auto {
                if speed < 0 || speed >= 3 {
                    stillSince = 0
                } else if stillSince == 0 {
                    stillSince = now
                } else if now - stillSince > 600_000 {
                    if let r = save(nowMs: now) { events.append(.tripSaved(r)) }
                }
            }
            if now - lastSnap > 60_000 { lastSnap = now; snapshot(nowMs: now) }
            speedNow = speed >= 0 ? speed : -1
            if let e = checkLimit(speed, now) { events.append(e) }
            if let e = check060(speed, now) { events.append(e) }
            if maxSpeed > store.record { store.record = maxSpeed }
        } else {
            if speed <= 10 {
                fastSince = 0
            } else if fastSince == 0 {
                fastSince = now
            } else if now - fastSince > 4000 {
                reset(nowMs: now)
                startAt = fastSince
                riding = true
                stillSince = 0
                events.append(.tripStarted)
            }
            speedNow = speed < 0 ? -1 : speed
        }
        return events
    }

    func checkLimit(_ speed: Double, _ now: Double) -> TripEvent? {
        guard limit > 0, speed >= 0 else { overSince = 0; return nil }
        if speed <= Double(limit + 2) { overSince = 0; return nil }
        if overSince == 0 { overSince = now }
        if now - overSince > 3000 && now - lastBeep > 20_000 {
            lastBeep = now
            return .speedAlert("VELOCIDAD \(Int(speed.rounded()))", durationMs: 4000)
        }
        return nil
    }

    func check060(_ speed: Double, _ now: Double) -> TripEvent? {
        guard speed >= 0 else { return nil }
        if speed < 3 { from0 = now; return nil }
        guard from0 > 0, speed >= 60 else { return nil }
        let secs = Double(Float((now - from0) / 1000))
        from0 = 0
        guard secs > 2.5 && secs < 30 else { return nil }
        last060 = secs
        if store.best060 == 0 || secs < store.best060 { store.best060 = secs }
        return .zeroToSixty(secs)
    }
}

/// Parking.save selection + refine rules (pure).
public enum ParkingLogic {
    public struct Spot: Sendable, Equatable {
        public var lat: Double, lon: Double
        public var accuracy: Double?
        public var timeMs: Double
        public init(lat: Double, lon: Double, accuracy: Double?, timeMs: Double) {
            self.lat = lat; self.lon = lon; self.accuracy = accuracy; self.timeMs = timeMs
        }
    }

    /// Last GPS fix of the tracker if <= 2 min old, otherwise the newest of the last-known fixes.
    public static func choose(trackerFix: Spot?, trackerFixAgeMs: Double, lastKnown: [Spot]) -> Spot? {
        if let t = trackerFix, trackerFixAgeMs <= 120_000 { return t }
        var best: Spot?
        for s in lastKnown where best == nil || s.timeMs > best!.timeMs { best = s }
        return best
    }

    /// After the one-shot GPS refine: replace the stored spot when there was none, when it has no
    /// accuracy, when the new fix is at most 5 m worse (decompiled constant 5.0), or when it is older than 2 min.
    /// (The decompiler lost the exact boolean shape of the Java; see the odd log.)
    public static func shouldReplace(first: Spot?, new: Spot, nowMs: Double) -> Bool {
        guard let first else { return true }
        guard let fa = first.accuracy else { return true }
        if let na = new.accuracy, na <= fa + 5 { return true }
        return nowMs - first.timeMs > 120_000
    }
}
