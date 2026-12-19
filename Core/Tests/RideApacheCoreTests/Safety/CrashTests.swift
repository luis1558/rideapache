import Foundation
import Testing
@testable import RideApacheCore

/// Detector that already saw the bike at speed (movingAt = 1000).
private func moving() -> CrashDetector {
    let c = CrashDetector()
    _ = c.watchTick(nowMs: 1000, speedKmh: 25)
    return c
}

@Suite struct CrashImpactTests {
    @Test func gMath() {
        #expect(CrashDetector.g(g: 3, 0, 4) == 5)
        let one = CrashDetector.g(metersPerSecond2: 0, 0, 9.81)
        #expect(abs(one - 1) < 1e-6)
        #expect(CrashDetector.gravityDivisor == 9.81)
        #expect(CrashDetector.impactG == 4.0)
    }

    @Test func thresholdIsFourG() {
        let c = moving()
        #expect(c.onImpact(g: 3.99, nowMs: 2000, enabled: true, contactCount: 1).isEmpty)
        #expect(c.impactAt == nil)
        let ev = c.onImpact(g: 4.0, nowMs: 2000, enabled: true, contactCount: 1)
        #expect(ev == [.impactDetected(g: 4.0)])
        #expect(c.impactAt == 2000 && c.peak == 4.0)
        // already watching: second impact ignored
        #expect(c.onImpact(g: 8, nowMs: 2100, enabled: true, contactCount: 1).isEmpty)
        #expect(c.peak == 4.0)
    }

    @Test func mustHaveBeenMovingWithinFiveSeconds() {
        let c = moving()   // moving at 1000
        #expect(c.onImpact(g: 5, nowMs: 6001, enabled: true, contactCount: 1).isEmpty)
        #expect(c.onImpact(g: 5, nowMs: 6000, enabled: true, contactCount: 1) == [.impactDetected(g: 5)])
        // never moving
        let n = CrashDetector()
        #expect(n.onImpact(g: 9, nowMs: 100, enabled: true, contactCount: 1).isEmpty)
        // 24.9 km/h does not count as moving
        let s = CrashDetector()
        _ = s.watchTick(nowMs: 1000, speedKmh: 24.9)
        #expect(s.movingAt == -.infinity)
    }

    @Test func requiresEnabledAndContact() {
        let c = moving()
        #expect(c.onImpact(g: 5, nowMs: 2000, enabled: false, contactCount: 1).isEmpty)
        #expect(c.onImpact(g: 5, nowMs: 2000, enabled: true, contactCount: 0).isEmpty)
        #expect(c.impactAt == nil)
    }

    @Test func speedSource() {
        #expect(CrashDetector.speed(bikeFresh: true, bikeSpeedKmh: 40, gpsKmh: 10) == 40)
        #expect(CrashDetector.speed(bikeFresh: false, bikeSpeedKmh: 40, gpsKmh: 10) == 10)
    }
}

@Suite struct CrashWatchTests {
    private func hit(_ at: Double = 2000) -> CrashDetector {
        let c = moving()
        _ = c.onImpact(g: 6, nowMs: at, enabled: true, contactCount: 1)
        return c
    }

    @Test func stoppedThreeSecondsStartsCountdown() {
        let c = hit()
        #expect(c.watchTick(nowMs: 2500, speedKmh: 3.0).isEmpty && c.stillSince == 2500)
        #expect(c.watchTick(nowMs: 5499, speedKmh: 0).isEmpty)
        let ev = c.watchTick(nowMs: 5500, speedKmh: 0)
        #expect(ev == [.countdownStarted])
        #expect(c.left == 30 && c.impactAt == nil && c.isCounting)
    }

    @Test func movingAgainResetsStillTimer() {
        let c = hit()
        _ = c.watchTick(nowMs: 2500, speedKmh: 1)
        #expect(c.watchTick(nowMs: 3000, speedKmh: 3.1).isEmpty && c.stillSince == nil)
        _ = c.watchTick(nowMs: 3500, speedKmh: 1)
        #expect(c.watchTick(nowMs: 6499, speedKmh: 1).isEmpty)
        #expect(c.watchTick(nowMs: 6500, speedKmh: 1) == [.countdownStarted])
        // unknown (negative) GPS speed is not "still"
        let u = hit()
        _ = u.watchTick(nowMs: 2500, speedKmh: 1)
        _ = u.watchTick(nowMs: 3000, speedKmh: -1)
        #expect(u.stillSince == nil)
    }

    @Test func fifteenSecondsWithoutStoppingIsFalseAlarm() {
        let c = moving()
        _ = c.watchTick(nowMs: 9_500, speedKmh: 30)
        _ = c.onImpact(g: 6, nowMs: 10_000, enabled: true, contactCount: 1)
        #expect(c.watchTick(nowMs: 25_000, speedKmh: 10).isEmpty && c.impactAt == 10_000)
        #expect(c.watchTick(nowMs: 25_001, speedKmh: 10) == [.falseAlarm])
        #expect(c.impactAt == nil && c.left == -1)
        // nothing to watch afterwards
        #expect(c.watchTick(nowMs: 40_000, speedKmh: 0).isEmpty)
    }

    @Test func fullCountdownThenFire() {
        let c = CrashDetector()
        #expect(c.begin() == [.countdownStarted])
        var events: [CrashEvent] = []
        for _ in 0..<30 { events += c.countdownTick() }
        #expect(events.count == 30)
        #expect(events[0] == .countdown(left: 30, dashText: "CAIDA? SOS EN 30 S", alertMs: 2000, vibrateMs: 200, notify: true))
        #expect(events[1] == .countdown(left: 29, dashText: "CAIDA? SOS EN 29 S", alertMs: 2000, vibrateMs: 200, notify: false))
        #expect(events[19] == .countdown(left: 11, dashText: "CAIDA? SOS EN 11 S", alertMs: 2000, vibrateMs: 200, notify: false))
        #expect(events[20] == .countdown(left: 10, dashText: "CAIDA? SOS EN 10 S", alertMs: 2000, vibrateMs: 400, notify: true))
        #expect(events[25] == .countdown(left: 5, dashText: "CAIDA? SOS EN 5 S", alertMs: 2000, vibrateMs: 400, notify: true))
        #expect(events[29] == .countdown(left: 1, dashText: "CAIDA? SOS EN 1 S", alertMs: 2000, vibrateMs: 400, notify: false))
        #expect(c.left == 0 && c.isCounting)
        #expect(c.countdownTick() == [.fireSos])
        #expect(c.left == -1 && !c.isCounting)
        #expect(c.countdownTick().isEmpty)
    }

    @Test func cancelStopsCountdown() {
        let c = CrashDetector()
        _ = c.begin()
        _ = c.countdownTick()
        #expect(c.cancel() == [.cancelled(wasActive: true)])
        #expect(c.countdownTick().isEmpty && c.left == -1)
        #expect(c.cancel() == [.cancelled(wasActive: false)])
    }

    @Test func noNewImpactWhileCounting() {
        let c = moving()
        _ = c.begin()
        #expect(c.onImpact(g: 9, nowMs: 2000, enabled: true, contactCount: 1).isEmpty)
        #expect(CrashDetector.countdownSeconds == 30 && CrashDetector.watchIntervalMs == 500)
    }
}
