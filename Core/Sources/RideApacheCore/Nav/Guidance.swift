import Foundation

public struct Coordinate: Sendable, Equatable {
    public var lat: Double, lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }

    /// Haversine distance in metres.
    public func distance(to o: Coordinate) -> Double {
        let r = 6_371_000.0
        let p1 = lat * .pi / 180, p2 = o.lat * .pi / 180
        let dp = (o.lat - lat) * .pi / 180, dl = (o.lon - lon) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// Initial bearing in degrees (0 = north, clockwise).
    public func bearing(to o: Coordinate) -> Double {
        let p1 = lat * .pi / 180, p2 = o.lat * .pi / 180, dl = (o.lon - lon) * .pi / 180
        let y = sin(dl) * cos(p2), x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}

/// One MapKit-style step: `instructions` describe the manoeuvre at the START of the step,
/// `polyline` is the geometry of the step, `distance` its length in metres.
public struct RouteStep: Sendable, Equatable {
    public var instructions: String
    public var distance: Double
    public var polyline: [Coordinate]
    public init(instructions: String, distance: Double, polyline: [Coordinate]) {
        self.instructions = instructions; self.distance = distance; self.polyline = polyline
    }
}

public struct GuidanceOutput: Sendable, Equatable {
    public var nav: Nav
    public var offRoute: Bool          // reroute needed (>= 3 consecutive far fixes)
    public var arrived: Bool
    public var metresAlongRoute: Double
}

/// MapKit-independent turn-by-turn engine (S5). Feed it a route and location fixes.
public struct GuidanceEngine: Sendable {
    public static let offRouteMetres = 50.0
    public static let offRouteFixes = 3
    public static let arriveMetres = 15.0

    private let steps: [RouteStep]
    private var points: [Coordinate] = []
    private var cum: [Double] = []            // cumulative metres at each point
    private var stepEndIdx: [Int] = []        // index in `points` where each step ends
    private let expectedTravelTime: Double
    private var lastSeg = 0
    private var farFixes = 0
    public let source: String
    public var calendar: Calendar

    public init(steps: [RouteStep], expectedTravelTime: Double, source: String = "Maps", calendar: Calendar = .current) {
        self.steps = steps
        self.expectedTravelTime = expectedTravelTime
        self.source = source
        self.calendar = calendar
        for s in steps {
            for c in s.polyline where points.last != c {
                if let last = points.last { cum.append((cum.last ?? 0) + last.distance(to: c)) } else { cum.append(0) }
                points.append(c)
            }
            stepEndIdx.append(max(0, points.count - 1))
        }
    }

    public var totalMetres: Double { cum.last ?? 0 }

    /// Projects `p` on segment a-b using a local flat approximation. Returns (t in 0...1, lateral metres).
    static func project(_ p: Coordinate, _ a: Coordinate, _ b: Coordinate) -> (t: Double, lateral: Double) {
        let k = cos(a.lat * .pi / 180)
        let mx = 6_371_000.0 * .pi / 180
        let bx = (b.lon - a.lon) * mx * k, by = (b.lat - a.lat) * mx
        let px = (p.lon - a.lon) * mx * k, py = (p.lat - a.lat) * mx
        let len2 = bx * bx + by * by
        let t = len2 == 0 ? 0 : max(0, min(1, (px * bx + py * by) / len2))
        let dx = px - t * bx, dy = py - t * by
        return (t, (dx * dx + dy * dy).squareRoot())
    }

    /// Signed turn angle in degrees (positive = right) between two bearings.
    static func turnAngle(from b1: Double, to b2: Double) -> Double {
        var d = b2 - b1
        while d > 180 { d -= 360 }
        while d < -180 { d += 360 }
        return d
    }

    /// Picto from a polyline turn angle (used when the instruction text carries no direction).
    static func pictoForAngle(_ a: Double) -> Int? {
        let m = abs(a), right = a > 0
        if m >= 165 { return 6 }
        if m >= 120 { return right ? 4 : 1 }
        if m >= 30 { return right ? 24 : 22 }
        if m >= 15 { return right ? 5 : 2 }
        return nil
    }

    func formatETA(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    public static func recalculating(source: String = "Maps") -> Nav {
        var n = NavParser.parse(title: "Recalculando", text: nil, bigText: nil, subText: nil, infoText: nil) ?? Nav()
        n.source = source
        return n
    }

    /// Updates progress for one fix. Returns nil if the route is empty.
    public mutating func update(_ loc: Coordinate, now: Date) -> GuidanceOutput? {
        guard points.count >= 2 else { return nil }
        // Snap: nearest segment starting a little behind the last one.
        var best = (seg: lastSeg, t: 0.0, lateral: Double.infinity)
        for i in max(0, lastSeg - 1)..<(points.count - 1) {
            let pr = Self.project(loc, points[i], points[i + 1])
            if pr.lateral < best.lateral { best = (i, pr.t, pr.lateral) }
        }
        lastSeg = best.seg
        let along = cum[best.seg] + best.t * (cum[best.seg + 1] - cum[best.seg])
        farFixes = best.lateral > Self.offRouteMetres ? farFixes + 1 : 0
        let off = farFixes >= Self.offRouteFixes

        let total = totalMetres
        let remaining = max(0, total - along)
        let stepIdx = stepEndIdx.firstIndex(where: { cum[$0] >= along - 0.001 }) ?? steps.count - 1
        let arrived = remaining <= Self.arriveMetres

        var nav: Nav
        if stepIdx + 1 < steps.count && !arrived {
            let next = steps[stepIdx + 1]
            let toManoeuvre = max(0, cum[stepEndIdx[stepIdx]] - along)
            nav = NavParser.parse(title: Self.distText(toManoeuvre), text: next.instructions, bigText: nil, subText: nil, infoText: nil) ?? Nav()
            if nav.picto == 7 || nav.picto == 0, let ang = angle(atStepEnd: stepIdx), let p = Self.pictoForAngle(ang) {
                // text had no direction: use geometry
                var geo = Nav()
                geo.picto = p
                let side = ang > 0 ? "DERECHA" : "IZQUIERDA"
                geo.line1 = p == 6 ? "RETORNO" : "GIRE"
                geo.line2 = p == 6 ? "EN U" : side
                nav.picto = geo.picto; nav.line1 = geo.line1; nav.line2 = geo.line2
            }
            nav.dist = toManoeuvre; nav.km = false
            if toManoeuvre >= 1000 { nav.dist = toManoeuvre / 1000; nav.km = true }
        } else {
            nav = Nav()
            nav.picto = 8; nav.line1 = "DESTINO"; nav.line2 = ""
            nav.dist = remaining; nav.km = false
        }
        nav.remKm = remaining >= 1000
        nav.remDist = nav.remKm ? remaining / 1000 : remaining
        if total > 0, expectedTravelTime > 0 {
            nav.eta = formatETA(now.addingTimeInterval(expectedTravelTime * remaining / total))
        }
        nav.source = source
        return GuidanceOutput(nav: nav, offRoute: off, arrived: arrived, metresAlongRoute: along)
    }

    static func distText(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m / 1000) : String(format: "%d m", Int(m.rounded()))
    }

    /// Turn angle between the last segment of step `i` and the first segment of step `i+1`.
    func angle(atStepEnd i: Int) -> Double? {
        let e = stepEndIdx[i]
        guard e >= 1, e + 1 < points.count else { return nil }
        let b1 = points[e - 1].bearing(to: points[e])
        let b2 = points[e].bearing(to: points[e + 1])
        return Self.turnAngle(from: b1, to: b2)
    }
}
