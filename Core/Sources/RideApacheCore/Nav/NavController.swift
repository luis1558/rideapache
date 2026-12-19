import Foundation

/// What `sendNav` decided to put on the classic dash (BikeService.sendNav).
public enum NavSend: Sendable, Equatable {
    /// No distance and straight picto: nothing is sent (a warning may be logged).
    case skip(logWarning: Bool)
    /// One or two classic frames.
    case frames([WriteItem])
}

/// Route ownership + `sendNav` policy (BikeService.onNav / onNavEnd / closeRoute / sendNav / tick drop rules).
public struct NavController: Sendable {
    public private(set) var nav: Nav?
    public private(set) var navAt: Double = 0
    public private(set) var navGps: Double = 0
    public private(set) var gpsMode = false
    private var counter = 0
    private var mutedSource: String?
    private var mutedLast: Double = 0
    private var zeroLog: Double = 0
    public var testUntil: Double = 0

    public init() {}

    public static let mutedForMs = 60_000.0
    public static let secondSourceMs = 15_000.0
    public static let staleMs = 120_000.0
    public static let mapsHoldMs = 3_600_000.0
    public static let wazeHoldMs = 2_700_000.0

    static func meters(_ d: Double, _ km: Bool) -> Double { km ? d * 1000 : d }

    /// BikeService.onNav. Returns true if the nav became the active route.
    /// `tripDistM` is `TripTracker.distM` at this moment.
    @discardableResult
    public mutating func onNav(_ n: Nav, nowMs: Double, tripDistM: Double) -> Bool {
        if n.source == mutedSource {
            if nowMs - mutedLast >= Self.mutedForMs { mutedSource = nil } else { mutedLast = nowMs; return false }
        }
        if let cur = nav, cur.source != n.source, cur.source != "prueba", nowMs - navAt < Self.secondSourceMs {
            return false
        }
        nav = n; navAt = nowMs; navGps = tripDistM
        return true
    }

    /// Whether `onNav` of a first route should count a new "ruta" in stats.
    public func countsAsNewRoute(_ n: Nav) -> Bool { nav == nil && n.source != "prueba" }

    public mutating func onNavEnd(source: String) {
        if mutedSource == source { mutedSource = nil }
        if nav?.source == source { nav = nil }
    }

    /// Route closed by hand: ignore that source for 60 s.
    public mutating func closeRoute(nowMs: Double) {
        guard let cur = nav else { return }
        mutedSource = cur.source; mutedLast = nowMs; nav = nil
    }

    /// Distance left to the next manoeuvre after subtracting what GPS travelled (BikeService.leftM).
    func leftM(_ n: Nav, tripDistM: Double) -> Double {
        Self.meters(n.dist, n.km) - max(0, tripDistM - navGps)
    }

    /// Start of every 400 ms tick: expire test routes and stale data. Returns the nav to use (nil = none).
    public mutating func activeNav(nowMs: Double, gpsOn: Bool, tripDistM: Double) -> Nav? {
        if let cur = nav, cur.source == "prueba", nowMs > testUntil { nav = nil }
        guard let cur = nav else { gpsMode = false; return nil }
        if nowMs - navAt <= Self.staleMs { gpsMode = false; return cur }
        let age = nowMs - navAt
        let hold: Bool
        if (cur.source == "Maps" || cur.source == "HERE") && age < Self.mapsHoldMs {
            hold = true
        } else {
            hold = cur.source == "Waze" && gpsOn && age < Self.wazeHoldMs && leftM(cur, tripDistM: tripDistM) > 30
        }
        if hold { gpsMode = true; return cur }
        nav = nil
        return nil
    }

    // MARK: sendNav

    /// Port of BikeService.sendNav for the classic dash.
    public mutating func sendNav(_ input: Nav, nowMs: Double, gpsOn: Bool, tripDistM: Double) -> NavSend {
        var n = input
        if NavParser.isJunk(n.line1) { n.line1 = "" }
        if NavParser.isJunk(n.line2) { n.line2 = "" }

        if n.dist <= 0 && n.picto == 7 && n.remDist > 0 {
            n.dist = n.remDist; n.km = n.remKm
        }

        if (n.source == "Waze" || n.source == "Maps"), n.dist > 0, gpsOn, nowMs - navAt > 4000 {
            let travelled = max(0, tripDistM - navGps)
            if travelled > 20 {
                var m = n
                let left = max(0, Self.meters(n.dist, n.km) - travelled)
                m.km = left >= 1000
                m.dist = m.km ? left / 1000 : left
                if n.remDist >= 0 {
                    let rem = max(0, Self.meters(n.remDist, n.remKm) - travelled)
                    m.remKm = rem >= 1000
                    m.remDist = m.remKm ? rem / 1000 : rem
                }
                n = m
            }
        }

        guard n.dist > 0 || n.remDist > 0 || n.picto != 7 else {
            if nowMs - zeroLog > 60_000 { zeroLog = nowMs; return .skip(logWarning: true) }
            return .skip(logWarning: false)
        }

        let far = n.km || n.dist > 300
        counter = far ? counter + 1 : 1
        if counter > 40 { counter = 1 }
        let differs = n.remDist >= 0 && abs(Self.meters(n.remDist, n.remKm) - Self.meters(n.dist, n.km)) > 150

        if counter >= 30 && counter < 35 && differs {
            return .frames([item(Frames.navFrame(dist: n.remDist, km: n.remKm, picto: 8, hasLine2: false, line1: "DIST. REST."))])
        }
        if counter >= 35, !n.eta.isEmpty {
            if !differs {
                return .frames([item(Frames.navFrame(dist: n.dist, km: n.km, picto: n.picto, hasLine2: false, line1: "LLEGA " + n.eta))])
            }
            return .frames([item(Frames.navFrame(dist: n.remDist, km: n.remKm, picto: 8, hasLine2: false, line1: "LLEGA " + n.eta))])
        }
        let hasLine2 = !n.line2.isEmpty
        var frames = [WriteItem(Frames.navFrame(dist: n.dist, km: n.km, picto: n.picto, hasLine2: hasLine2, line1: n.line1),
                                pauseAfterMs: hasLine2 ? 100 : 0)]
        if hasLine2 { frames.append(item(Frames.line2Frame(n.line2))) }
        return .frames(frames)
    }

    private func item(_ b: [UInt8]) -> WriteItem { WriteItem(b) }

    // MARK: TFT nav (tick310)

    /// Frames for a TFT dash from the active nav (every 1 s), including the GPS-mode subtraction.
    public func tftFrames(for n: Nav, proto: DashProtocol, tftVariant: Int, xorKey: Int, tripDistM: Double) -> [WriteItem] {
        var d = n.dist > 0 ? Self.meters(n.dist, n.km) : 0
        if n.source == "Waze" || n.source == "Maps" { d = max(0, d - max(0, tripDistM - navGps)) }
        let rem = n.remDist <= 0 ? Int(d) : Int(Self.meters(n.remDist, n.remKm))
        let text = n.line1 + (n.line2.isEmpty ? "" : " " + n.line2)
        switch proto {
        case .raider:
            let f = Frames.navRaider(dist: Int(d), remaining: rem, picto: n.picto, text: text)
            return [WriteItem(f[0], withResponse: true, pauseAfterMs: 400), WriteItem(f[1], withResponse: true)]
        case .tft160:
            return Frames.nav160(dist: Int(d), remaining: rem, picto: n.picto, text: text, xorKey: xorKey)
                .map { WriteItem($0, withResponse: true) }
        default:
            return Frames.nav310(variant: tftVariant, dist: Int(d), param: 0, remaining: rem,
                                 picto: Pictos.picto310(n.picto), text: text, xorKey: xorKey)
                .map { WriteItem($0, withResponse: true) }
        }
    }
}
