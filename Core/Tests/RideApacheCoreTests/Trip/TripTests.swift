import Foundation
import Testing
@testable import RideApacheCore

private let lat0 = 9.9281, lon0 = -84.0907
private let mPerDeg = 6_371_000.0 * .pi / 180
private func fix(_ t: Double, north m: Double = 0, speed: Double? = nil, acc: Double? = 5) -> LocationFix {
    LocationFix(lat: lat0 + m / mPerDeg, lon: lon0, timeMs: t, accuracy: acc, speed: speed)
}
private func tracker(auto: Bool = true) -> (TripTracker, InMemoryTripStore) {
    let s = InMemoryTripStore(); let t = TripTracker(store: s); t.auto = auto; t.start(nowMs: 500); return (t, s)
}

@Suite struct TripGPSTests {
    @Test func autoStartNeedsMoreThan4sAbove10() {
        let (t, _) = tracker()
        #expect(t.onLocation(fix(1000, speed: 2), bikeFresh: false, nowMs: 1000).isEmpty && !t.riding)
        #expect(t.onLocation(fix(2000, north: 3, speed: 4), bikeFresh: false, nowMs: 2000).isEmpty) // 14.4 km/h starts the timer
        #expect(t.onLocation(fix(6000, north: 60, speed: 4), bikeFresh: false, nowMs: 6000).isEmpty) // exactly 4 s: not yet
        let ev = t.onLocation(fix(6001, north: 64, speed: 4), bikeFresh: false, nowMs: 6001)
        #expect(ev == [.tripStarted] && t.riding && t.startAt == 2000)
        // slowing under 10 km/h before 4 s resets the timer
        let (u, _) = tracker()
        _ = u.onLocation(fix(1000, speed: 4), bikeFresh: false, nowMs: 1000)
        _ = u.onLocation(fix(3000, speed: 1), bikeFresh: false, nowMs: 3000)
        _ = u.onLocation(fix(5000, speed: 4), bikeFresh: false, nowMs: 5000)
        #expect(!u.riding)
    }
    @Test func accuracyAndSpeedFilters() {
        let (t, _) = tracker(auto: false)
        _ = t.onLocation(fix(1000, speed: 10), bikeFresh: false, nowMs: 1000)
        #expect(t.onLocation(fix(2000, north: 10, speed: 10, acc: 26), bikeFresh: false, nowMs: 2000).isEmpty)
        #expect(t.speedNow == -1 && t.distM == 0)
        // 60 m/s = 216 km/h -> discarded; speed recomputed from the jump since the last accepted fix (10 m / 2 s = 18 km/h)
        _ = t.onLocation(fix(3000, north: 10, speed: 60), bikeFresh: false, nowMs: 3000)
        #expect(abs(t.speedNow - 18) < 0.5 && abs(t.distM - 10) < 0.1)
    }
    @Test func distanceRules() {
        let (t, _) = tracker(auto: false)
        _ = t.onLocation(fix(0, speed: 10), bikeFresh: false, nowMs: 0)
        _ = t.onLocation(fix(1000, north: 10, speed: 10), bikeFresh: false, nowMs: 1000)
        #expect(abs(t.distM - 10) < 0.1 && t.movingMs == 1000 && abs(t.maxSpeed - 36) < 1e-6)
        // under 3 km/h: nothing accumulates
        _ = t.onLocation(fix(2000, north: 10.2, speed: 0.5), bikeFresh: false, nowMs: 2000)
        #expect(abs(t.distM - 10) < 0.1)
        // teleport: jump of 500 m in 1 s exceeds max(150, 70) -> ignored
        _ = t.onLocation(fix(3000, north: 510, speed: 10), bikeFresh: false, nowMs: 3000)
        #expect(abs(t.distM - 10) < 0.1)
        // dt >= 10 s adds no moving time
        let before = t.movingMs
        _ = t.onLocation(fix(20_000, north: 530, speed: 10), bikeFresh: false, nowMs: 20_000)
        #expect(t.movingMs == before)
    }
    @Test func bikeDataTakesOver() {
        let (t, _) = tracker(auto: false)
        _ = t.onLocation(fix(0, speed: 10), bikeFresh: true, nowMs: 0)
        _ = t.onLocation(fix(1000, north: 10, speed: 10), bikeFresh: true, nowMs: 1000)
        #expect(t.movingMs == 0 && t.maxSpeed == 0) // GPS ignored while the bike data is fresh
        _ = t.onBike(speed: 50, nowMs: 2000)
        _ = t.onBike(speed: 60, nowMs: 3000)
        #expect(t.movingMs == 1000 && t.maxSpeed == 60 && t.speedNow == 60)
        #expect(t.onBike(speed: 251, nowMs: 4000).isEmpty && t.speedNow == 60)
    }
    @Test func bikeOdometer() {
        let (t, _) = tracker(auto: false)
        t.bikeOdo(1000, nowMs: 0)
        t.bikeOdo(1003, nowMs: 1) // +0.3 km -> 300 m
        #expect(t.distM == 300)
        t.bikeOdo(1100, nowMs: 2) // jump of 97 > 50: ignored but lastOdo advances
        #expect(t.distM == 300)
        t.bikeOdo(1090, nowMs: 3) // going backwards: ignored, lastOdo stays 1100
        t.bikeOdo(1101, nowMs: 4)
        #expect(t.distM == 400)
        // fresh odometer disables GPS distance
        _ = t.onLocation(fix(10_000, speed: 10), bikeFresh: false, nowMs: 10_000)
        _ = t.onLocation(fix(11_000, north: 10, speed: 10), bikeFresh: false, nowMs: 11_000)
        #expect(t.distM == 400)
    }
}

@Suite struct TripLifecycleTests {
    @Test func saveAndRecordFormat() throws {
        let (t, s) = tracker(auto: false)
        t.kmPerLiter = 25
        t.bikeMaxRpm = 5000; t.bikeMaxSpeed = 80
        t.bikeOdo(0, nowMs: 0)
        for i in 1...12 { t.bikeOdo(i * 10, nowMs: Double(i)) } // 12 km... 120*0.1 = 12 km
        _ = t.onBike(speed: 55, nowMs: 1000)
        _ = t.onBike(speed: 55, nowMs: 3000)
        let r = try #require(t.save(nowMs: 100_000))
        #expect(r == TripRecord(start: 500, end: 100_000, max: 55, km: 12, moving: 2000, litros: 0.48, rpm: 5000, vmax: 80))
        #expect(s.list == [r] && t.distM == 0 && t.riding) // !auto: stays riding
        let json = String(decoding: try JSONEncoder().encode(r), as: UTF8.self)
        #expect(try JSONDecoder().decode(TripRecord.self, from: Data(json.utf8)) == r)
    }
    @Test func shortTripIsDiscarded() {
        let (t, s) = tracker(auto: false)
        t.bikeOdo(0, nowMs: 0); t.bikeOdo(2, nowMs: 1) // 200 m < 300 m
        #expect(t.save(nowMs: 5000) == nil && s.list.isEmpty && t.distM == 0 && t.startAt == 5000)
    }
    @Test func historyKeeps50AndRecovery() throws {
        let (t, s) = tracker(auto: false)
        s.list = (0..<50).map { TripRecord(start: $0, end: $0, max: 1, km: 1, moving: 1) }
        t.bikeOdo(0, nowMs: 0); t.bikeOdo(5, nowMs: 1)
        _ = t.save(nowMs: 10)
        #expect(s.list.count == 50 && s.list[0].end == 10 && s.list[49].start == 48)
        // recovery needs !riding and km >= 0.3
        let (u, us) = tracker(auto: true)
        us.current = TripRecord(start: 1, end: 2, max: 9, km: 0.3, moving: 5)
        u.recover()
        #expect(us.list.count == 1 && us.current == nil)
        us.current = TripRecord(start: 1, end: 2, max: 9, km: 0.2, moving: 5)
        u.recover()
        #expect(us.list.count == 1 && us.current == nil)
        // riding: untouched
        let (w, ws) = tracker(auto: false)
        ws.current = TripRecord(start: 1, end: 2, max: 9, km: 5, moving: 5)
        w.recover(); #expect(ws.current != nil && ws.list.isEmpty)
    }
    @Test func snapshotEvery60sAndAutoSaveAfter10MinStill() {
        let (t, s) = tracker(auto: true)
        t.bikeOdo(0, nowMs: 0); t.bikeOdo(5, nowMs: 1)
        _ = t.onBike(speed: 30, nowMs: 100)        // not riding yet (auto) -> arms fast timer
        _ = t.onBike(speed: 30, nowMs: 2000)
        let ev = t.onBike(speed: 30, nowMs: 4500)
        #expect(ev == [.tripStarted])
        t.bikeOdo(10, nowMs: 4600); t.bikeOdo(15, nowMs: 4700)
        _ = t.onBike(speed: 30, nowMs: 70_000)
        #expect(s.current != nil)
        _ = t.onBike(speed: 0, nowMs: 80_000)       // starts the still timer
        #expect(t.onBike(speed: 0, nowMs: 680_000).isEmpty)  // exactly 10 min
        let saved = t.onBike(speed: 0, nowMs: 680_001)
        #expect(saved.count == 1 && s.list.count == 1 && !t.riding && s.current == nil)
    }
    @Test func newTripAndLimitCycle() {
        let (t, _) = tracker(auto: false)
        #expect((0..<7).map { _ in t.nextLimit() } == [80, 90, 100, 110, 120, 0, 80])
        _ = t.newTrip(nowMs: 7)
        #expect(t.startAt == 7 && t.speedNow == -1)
        #expect(t.avgKmh == 0)
    }
}

@Suite struct TripAlertsTests {
    @Test func overLimitAfter3sAndOncePer20s() {
        let (t, _) = tracker(auto: false)
        t.limit = 90
        #expect(t.onBike(speed: 92, nowMs: 1000).isEmpty)     // 92 = limit+2: not over
        #expect(t.onBike(speed: 93, nowMs: 2000).isEmpty)     // timer starts
        #expect(t.onBike(speed: 93, nowMs: 5000).isEmpty)     // exactly 3 s
        #expect(t.onBike(speed: 94, nowMs: 5001) == [.speedAlert("VELOCIDAD 94", durationMs: 4000)])
        #expect(t.onBike(speed: 94, nowMs: 20_000).isEmpty)   // < 20 s since the beep
        #expect(t.onBike(speed: 95, nowMs: 25_002) == [.speedAlert("VELOCIDAD 95", durationMs: 4000)])
        #expect(t.onBike(speed: 80, nowMs: 26_000).isEmpty)   // back under: timer cleared
        t.limit = 0
        #expect(t.onBike(speed: 200, nowMs: 60_000).isEmpty)
    }
    @Test func zeroToSixty() {
        let (t, s) = tracker(auto: false)
        _ = t.onBike(speed: 0, nowMs: 1000)
        _ = t.onBike(speed: 30, nowMs: 3000)
        #expect(t.onBike(speed: 61, nowMs: 7500) == [.zeroToSixty(6.5)])
        #expect(t.last060 == 6.5 && s.best060 == 6.5)
        _ = t.onBike(speed: 2, nowMs: 10_000)
        #expect(t.onBike(speed: 60, nowMs: 12_000).isEmpty)   // 2 s < 2.5 s: kept out
        _ = t.onBike(speed: 0, nowMs: 20_000)
        #expect(t.onBike(speed: 60, nowMs: 55_000).isEmpty)   // 35 s > 30 s
        _ = t.onBike(speed: 0, nowMs: 60_000)
        #expect(t.onBike(speed: 60, nowMs: 65_000) == [.zeroToSixty(5)] && s.best060 == 5)
        #expect(s.record == 61)
    }
}

@Suite struct ParkingTests {
    typealias S = ParkingLogic.Spot
    @Test func choose() {
        let fresh = S(lat: 1, lon: 1, accuracy: 5, timeMs: 100)
        let old1 = S(lat: 2, lon: 2, accuracy: 5, timeMs: 10), old2 = S(lat: 3, lon: 3, accuracy: 50, timeMs: 20)
        #expect(ParkingLogic.choose(trackerFix: fresh, trackerFixAgeMs: 120_000, lastKnown: [old1]) == fresh)
        #expect(ParkingLogic.choose(trackerFix: fresh, trackerFixAgeMs: 120_001, lastKnown: [old1, old2]) == old2)
        #expect(ParkingLogic.choose(trackerFix: nil, trackerFixAgeMs: 0, lastKnown: []) == nil)
    }
    @Test func refine() {
        let first = S(lat: 1, lon: 1, accuracy: 20, timeMs: 1000)
        #expect(ParkingLogic.shouldReplace(first: nil, new: first, nowMs: 0))
        #expect(ParkingLogic.shouldReplace(first: S(lat: 1, lon: 1, accuracy: nil, timeMs: 1000), new: first, nowMs: 2000))
        #expect(ParkingLogic.shouldReplace(first: first, new: S(lat: 1, lon: 1, accuracy: 25, timeMs: 2000), nowMs: 2000))
        #expect(!ParkingLogic.shouldReplace(first: first, new: S(lat: 1, lon: 1, accuracy: 26, timeMs: 2000), nowMs: 2000))
        #expect(ParkingLogic.shouldReplace(first: first, new: S(lat: 1, lon: 1, accuracy: 90, timeMs: 2000), nowMs: 121_001))
    }
}
