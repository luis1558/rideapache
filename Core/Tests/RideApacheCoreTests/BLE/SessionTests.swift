import Testing
@testable import RideApacheCore

@Suite struct BikeDataTests {
    @Test func speedRpm() {
        var d = BikeData()
        let ev = d.rx(characteristic: "5501", bytes: [65, 80, 0, 0, 0x0B, 0xB8], nowMs: 1000)
        #expect(ev == [.speed(80)] && d.speed == 80 && d.rpm == 3000 && d.maxSpeed == 80)
        #expect(d.isFresh(nowMs: 3999) && !d.isFresh(nowMs: 4000))
        #expect(d.rx(characteristic: "5501", bytes: [65, 251, 0, 0, 0, 0], nowMs: 2000).isEmpty)
        #expect(d.rx(characteristic: "5501", bytes: [65, 10, 0, 0, 0x3E, 0x81], nowMs: 2000).isEmpty) // 16001 rpm
        #expect(d.rx(characteristic: "5501", bytes: [65, 10, 0], nowMs: 2000).isEmpty)
        #expect(d.speed == 80)
        d.reset(); #expect(d.maxSpeed == 0 && d.maxRpm == 0)
    }
    @Test func odometerAndOthers() {
        var d = BikeData()
        #expect(d.rx(characteristic: "5501", bytes: [79, 0x00, 0x30, 0x39], nowMs: 5) == [.odometer(12345)])
        #expect(d.odo3 == 12345 && d.odo2 == 12345 && d.atOdo == 5)
        #expect(d.rx(characteristic: "5501", bytes: [79, 0, 0, 0], nowMs: 5) == [.odometerChanged])
        #expect(d.rx(characteristic: "5501", bytes: [90, 7], nowMs: 5).isEmpty && d.z == 7)
        #expect(d.rx(characteristic: "5501", bytes: [80, 9], nowMs: 5).isEmpty && d.p == 9)
        #expect(d.rx(characteristic: "5502", bytes: [90, 1], nowMs: 5).isEmpty && d.z == 7)
        #expect(d.rx(characteristic: "5501", bytes: [79, 1], nowMs: 5).isEmpty)
    }
}

@Suite struct WriteQueueTests {
    @Test func oneAtATimeWithPause() {
        var q = WriteQueue()
        q.enqueue([1], withResponse: true, pauseAfterMs: 100)
        q.enqueue([2])
        #expect(q.pump(ready: false) == nil)
        #expect(q.pump(ready: true) == WriteItem([1], withResponse: true, pauseAfterMs: 100))
        #expect(q.busy && q.pump(ready: true) == nil)
        #expect(q.didFinishWrite() == 100)
        #expect(q.pump(ready: true)?.bytes == [2] && q.didFinishWrite() == 0)
        #expect(q.pump(ready: true) == nil)
    }
    @Test func refusedWriteKeepsNothingBusy() {
        var q = WriteQueue(); q.enqueue([9]); _ = q.pump(ready: true); q.writeRefused()
        #expect(!q.busy)
        q.reset(); #expect(q.count == 0)
    }
    @Test func backlogAndKind() {
        var q = WriteQueue(); for i in 0..<3 { q.enqueue([UInt8(i)]) }
        #expect(!q.isBacklogged); q.enqueue([3]); #expect(q.isBacklogged)
        #expect(WriteQueue.kind(supportsWrite: true, supportsWriteNoResponse: false, wantsResponse: false) == .withResponse)
        #expect(WriteQueue.kind(supportsWrite: true, supportsWriteNoResponse: true, wantsResponse: true) == .withResponse)
        #expect(WriteQueue.kind(supportsWrite: true, supportsWriteNoResponse: true, wantsResponse: false) == .withoutResponse)
        #expect(WriteQueue.kind(supportsWrite: false, supportsWriteNoResponse: true, wantsResponse: true) == .withoutResponse)
    }
}

@Suite struct DashSessionTests {
    @Test func tftHandshakeAndKeyHunt310() {
        var s = DashSession(proto: .tft310)
        let item = s.tftHandshake(nowMs: 1000, keepFrame: [7])
        #expect(item == WriteItem([7], withResponse: true, pauseAfterMs: 100) && s.keepSwitchAt == 7000)
        #expect(s.huntKey(nowMs: 7000) == .none)
        #expect(s.huntKey(nowMs: 7001) == .toggledKeepXor(false) && s.keepSwitchAt == 13001)
        #expect(s.huntKey(nowMs: 8000) == .none)
        _ = s.didReceive(Frames.keepRaider(clock: ClockFields(hour24: 1, minute: 1, second: 1, day: 1, month: 1, year: 2000), batteryPercent: 50, sigLevel: 1), nowMs: 9000)
        #expect(s.huntKey(nowMs: 99999) == .none) // dash answered
    }
    @Test func keyHunt160AndDetect() {
        var s = DashSession(proto: .tft160)
        _ = s.tftHandshake(nowMs: 0, keepFrame: [])
        #expect(s.huntKey(nowMs: 6001) == .switchedKey(234))
        var f = [UInt8](repeating: 0, count: 20); f[0] = 0x5B; f[19] = 0xFF
        let rx = TFTCrypto.xorK(f, key: 235)
        #expect(s.didReceive(rx, nowMs: 7000) == 235 && s.keyFixed && s.xorKey == 235)
        #expect(s.didReceive(rx, nowMs: 8000) == nil)
        #expect(DashSession(proto: .raider).keyFixed)
    }
    @Test func timersAndClassicTick() {
        var s = DashSession(proto: .tft310)
        #expect(!s.keepDue(nowMs: 2000) && s.keepDue(nowMs: 2001) && !s.keepDue(nowMs: 4001) && s.keepDue(nowMs: 4002))
        #expect(s.navDue(nowMs: 1000) && !s.navDue(nowMs: 1999) && s.navDue(nowMs: 2000))
        var c = DashSession(proto: .apacheClassic)
        #expect(c.classicTick(nowMs: 0, queued: 4, alert: nil, hasNav: true) == .skipBacklog)
        #expect(c.classicTick(nowMs: 100, queued: 0, alert: ("C", "LLAMADA", 500), hasNav: true) == .alert(type: "C", text: "LLAMADA"))
        #expect(c.classicTick(nowMs: 600, queued: 0, alert: ("C", "LLAMADA", 500), hasNav: true) == .nav)
        #expect(c.classicTick(nowMs: 20_000, queued: 0, alert: nil, hasNav: false) == .idle(sendStatus: true))
        #expect(c.classicTick(nowMs: 25_000, queued: 0, alert: nil, hasNav: false) == .idle(sendStatus: false))
        #expect(c.clockDue(nowMs: 0, minute: 5) && !c.clockDue(nowMs: 1000, minute: 5) && c.clockDue(nowMs: 2000, minute: 6) && c.clockDue(nowMs: 62_001, minute: 6))
    }
}
