import Foundation
import Testing
@testable import RideApacheCore

private let origin = Coordinate(lat: 9.9281, lon: -84.0907)
private let mPerDegLat = 6_371_000.0 * .pi / 180
private func north(_ m: Double, from c: Coordinate = origin) -> Coordinate { Coordinate(lat: c.lat + m / mPerDegLat, lon: c.lon) }
private func east(_ m: Double, from c: Coordinate = origin) -> Coordinate { Coordinate(lat: c.lat, lon: c.lon + m / (mPerDegLat * cos(c.lat * .pi / 180))) }

private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
private enum GuidanceTestError: Error { case empty }
private func upd(_ g: inout GuidanceEngine, _ c: Coordinate) throws -> GuidanceOutput {
    guard let o = g.update(c, now: t0) else { throw GuidanceTestError.empty }
    return o
}
private let t0 = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00:00 UTC

/// 400 m north, then turn right (east) 600 m.
private func engine(_ instr: String = "Gira a la derecha en Calle 5") -> (GuidanceEngine, Coordinate) {
    let corner = north(400)
    let s1 = RouteStep(instructions: "", distance: 400, polyline: [origin, north(200), corner])
    let s2 = RouteStep(instructions: instr, distance: 600, polyline: [corner, east(300, from: corner), east(600, from: corner)])
    let s3 = RouteStep(instructions: "Has llegado a tu destino", distance: 0, polyline: [east(600, from: corner)])
    return (GuidanceEngine(steps: [s1, s2, s3], expectedTravelTime: 600, calendar: utc), corner)
}

@Suite struct GuidanceTests {
    @Test func geometryHelpers() {
        #expect(abs(origin.distance(to: north(1000)) - 1000) < 1)
        #expect(abs(origin.bearing(to: east(100))  - 90) < 0.1)
        #expect(abs(origin.bearing(to: north(100))) < 0.1)
        #expect(GuidanceEngine.turnAngle(from: 350, to: 10) == 20)
        #expect(GuidanceEngine.turnAngle(from: 10, to: 350) == -20)
        #expect([5, 20, 45, 100, 130, 170, -20, -45, -130, -170].map { GuidanceEngine.pictoForAngle($0) } == [nil, 5, 24, 24, 4, 6, 2, 22, 1, 6])
    }
    @Test func approachingATurn() throws {
        var (g, _) = engine()
        let o = try upd(&g, north(100))
        #expect(!o.offRoute && !o.arrived)
        #expect(o.nav.picto == 24 && o.nav.line1 == "GIRE" && o.nav.line2 == "DERECHA")
        #expect(abs(o.nav.dist - 300) < 2 && !o.nav.km && o.nav.source == "Maps")
        // remaining ~ 900 m, ETA = now + 600 s * 900/1000 = 540 s -> 08:09
        #expect(abs(o.nav.remDist - 900) < 3 && !o.nav.remKm && o.nav.eta == "8:09")
    }
    @Test func kmFormattingAndRemaining() throws {
        let corner = origin
        let g1 = RouteStep(instructions: "", distance: 2500, polyline: [corner, north(2500)])
        let g2 = RouteStep(instructions: "Turn left", distance: 100, polyline: [north(2500), north(2600)])
        var g = GuidanceEngine(steps: [g1, g2], expectedTravelTime: 300, calendar: utc)
        let o = try upd(&g, origin)
        #expect(o.nav.km && abs(o.nav.dist - 2.5) < 0.01 && o.nav.picto == 22 && o.nav.remKm)
    }
    @Test func geometryFallbackWhenTextHasNoDirection() throws {
        var (g, _) = engine("Continúa por Calle 5")
        let o = try upd(&g, north(300))
        #expect(o.nav.picto == 24 && o.nav.line1 == "GIRE" && o.nav.line2 == "DERECHA") // 90° right in the polyline
    }
    @Test func roundaboutTextWins() throws {
        var (g, _) = engine("En la rotonda toma la 2.ª salida")
        let o = try upd(&g, north(300))
        #expect(o.nav.picto == 68 && o.nav.line2 == "SALIDA 2")
    }
    @Test func progressMovesToNextStepThenArrives() throws {
        var (g, corner) = engine()
        _ = g.update(north(350), now: t0)
        let after = try upd(&g, east(100, from: corner))
        #expect(after.nav.picto == 8 && after.nav.line1 == "DESTINO") // next step is the destination
        #expect(abs(after.nav.dist - 500) < 3)
        let end = try upd(&g, east(595, from: corner))
        #expect(end.arrived && end.nav.picto == 8 && end.nav.dist < 15)
        #expect(abs(end.metresAlongRoute - 995) < 3)
    }
    @Test func offRouteNeedsThreeFarFixes() throws {
        var (g, _) = engine()
        let far = east(200)
        let a = try upd(&g, far), b = try upd(&g, far), c = try upd(&g, far)
        #expect(!a.offRoute && !b.offRoute && c.offRoute)
        let back = try upd(&g, north(100))
        #expect(!back.offRoute) // back on route resets the count
        let near = Coordinate(lat: east(49).lat + 0.0003, lon: east(49).lon)
        var flags: [Bool] = []
        for _ in 0..<5 { flags.append(try upd(&g, near).offRoute) }
        #expect(flags.allSatisfy { !$0 })
    }
    @Test func recalculatingNavAndEmptyRoute() {
        let r = GuidanceEngine.recalculating()
        #expect(r.picto == 99 && r.line1 == "RECALCULANDO" && r.source == "Maps")
        var empty = GuidanceEngine(steps: [], expectedTravelTime: 0)
        #expect(empty.update(origin, now: t0) == nil)
    }
    @Test func neverSnapsBackwards() throws {
        var (g, _) = engine()
        _ = g.update(north(300), now: t0)
        let o = try upd(&g, north(280))
        #expect(abs(o.metresAlongRoute - 280) < 3) // moving back a little is allowed (window of one segment)
    }
}
