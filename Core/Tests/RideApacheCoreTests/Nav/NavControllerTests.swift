import Testing
@testable import RideApacheCore

private func nav(_ src: String, dist: Double = 500, km: Bool = false, picto: Int = 24, l1: String = "GIRE", l2: String = "DERECHA",
                 rem: Double = -1, remKm: Bool = false, eta: String = "") -> Nav {
    var n = Nav(); n.source = src; n.dist = dist; n.km = km; n.picto = picto; n.line1 = l1; n.line2 = l2
    n.remDist = rem; n.remKm = remKm; n.eta = eta; return n
}
private func bytes(_ s: NavSend) -> [[UInt8]] { if case .frames(let f) = s { return f.map(\.bytes) } else { return [] } }

@Suite struct NavOwnershipTests {
    @Test func secondSourceIgnoredFor15s() {
        var c = NavController()
        let r13 = c.onNav(nav("Waze"), nowMs: 0, tripDistM: 0)
        #expect(r13)
        let r15 = c.onNav(nav("Maps"), nowMs: 14_999, tripDistM: 0)
        #expect(!r15)
        let r17 = c.onNav(nav("Maps"), nowMs: 15_000, tripDistM: 0)
        #expect(r17 && c.nav?.source == "Maps")
        let r19 = c.onNav(nav("prueba"), nowMs: 30_000, tripDistM: 0)
        #expect(r19)
        let r21 = c.onNav(nav("Waze"), nowMs: 30_001, tripDistM: 0)
        #expect(r21) // test route yields
    }
    @Test func closeRouteMutesSource() {
        var c = NavController()
        c.onNav(nav("Maps"), nowMs: 0, tripDistM: 0)
        c.closeRoute(nowMs: 1000)
        let muted = c.onNav(nav("Maps"), nowMs: 30_000, tripDistM: 0)
        #expect(c.nav == nil && !muted)
        let r28 = c.onNav(nav("Maps"), nowMs: 90_001, tripDistM: 0)
        #expect(r28)
        c.onNavEnd(source: "Maps"); #expect(c.nav == nil)
    }
    @Test func staleDropRules() {
        var c = NavController()
        c.onNav(nav("Waze"), nowMs: 0, tripDistM: 0)
        #expect(c.activeNav(nowMs: 120_000, gpsOn: false, tripDistM: 0) != nil && !c.gpsMode)
        #expect(c.activeNav(nowMs: 120_001, gpsOn: false, tripDistM: 0) == nil)
        c.onNav(nav("Waze"), nowMs: 0, tripDistM: 0)
        #expect(c.activeNav(nowMs: 200_000, gpsOn: true, tripDistM: 0) != nil && c.gpsMode)
        #expect(c.activeNav(nowMs: 2_700_000, gpsOn: true, tripDistM: 0) == nil)
        c.onNav(nav("Waze", dist: 40), nowMs: 0, tripDistM: 0)
        #expect(c.activeNav(nowMs: 200_000, gpsOn: true, tripDistM: 20) == nil) // 20 m left <= 30
        c.onNav(nav("Maps"), nowMs: 0, tripDistM: 0)
        #expect(c.activeNav(nowMs: 3_599_999, gpsOn: false, tripDistM: 0) != nil)
        #expect(c.activeNav(nowMs: 3_600_000, gpsOn: false, tripDistM: 0) == nil)
        c.onNav(nav("prueba"), nowMs: 0, tripDistM: 0); c.testUntil = 15_000
        #expect(c.activeNav(nowMs: 15_001, gpsOn: false, tripDistM: 0) == nil)
    }
}

@Suite struct SendNavTests {
    @Test func plainFrameAndLine2() {
        var c = NavController(); let n = nav("Maps")
        c.onNav(n, nowMs: 0, tripDistM: 0)
        let s = c.sendNav(n, nowMs: 100, gpsOn: false, tripDistM: 0)
        #expect(bytes(s) == [Frames.navFrame(dist: 500, km: false, picto: 24, hasLine2: true, line1: "GIRE"), Array("ODERECHA$".utf8)])
        if case .frames(let f) = s { #expect(f[0].pauseAfterMs == 100 && f[1].pauseAfterMs == 0) }
        var one = nav("Maps"); one.line2 = ""
        if case .frames(let f) = c.sendNav(one, nowMs: 100, gpsOn: false, tripDistM: 0) { #expect(f.count == 1 && f[0].pauseAfterMs == 0) }
    }
    @Test func zeroDistanceStraightIsSkippedAndLoggedOncePerMinute() {
        var c = NavController(); var n = nav("Maps", dist: 0, picto: 7); n.remDist = -1
        #expect(c.sendNav(n, nowMs: 100_000, gpsOn: false, tripDistM: 0) == .skip(logWarning: true))
        #expect(c.sendNav(n, nowMs: 130_000, gpsOn: false, tripDistM: 0) == .skip(logWarning: false))
        #expect(c.sendNav(n, nowMs: 160_001, gpsOn: false, tripDistM: 0) == .skip(logWarning: true))
    }
    @Test func straightUsesRemainingWhenNoDistance() {
        var c = NavController()
        let n = nav("Maps", dist: 0, km: false, picto: 7, l1: "SIGA RECTO", l2: "", rem: 12, remKm: true)
        #expect(bytes(c.sendNav(n, nowMs: 0, gpsOn: false, tripDistM: 0)) == [Frames.navFrame(dist: 12, km: true, picto: 7, hasLine2: false, line1: "SIGA RECTO")])
    }
    @Test func gpsModeSubtractsTravelledDistance() {
        var c = NavController()
        let n = nav("Waze", dist: 500, rem: 5, remKm: true)
        c.onNav(n, nowMs: 0, tripDistM: 1000)
        // 150 m travelled since the route update, > 4 s later
        let s = c.sendNav(n, nowMs: 5000, gpsOn: true, tripDistM: 1150)
        #expect(bytes(s)[0] == Frames.navFrame(dist: 350, km: false, picto: 24, hasLine2: true, line1: "GIRE"))
        // <= 20 m travelled: unchanged
        var c2 = NavController(); c2.onNav(n, nowMs: 0, tripDistM: 0)
        #expect(bytes(c2.sendNav(n, nowMs: 5000, gpsOn: true, tripDistM: 20))[0] == Frames.navFrame(dist: 500, km: false, picto: 24, hasLine2: true, line1: "GIRE"))
        // within 4 s: unchanged
        var c3 = NavController(); c3.onNav(n, nowMs: 0, tripDistM: 0)
        #expect(bytes(c3.sendNav(n, nowMs: 4000, gpsOn: true, tripDistM: 100))[0] == Frames.navFrame(dist: 500, km: false, picto: 24, hasLine2: true, line1: "GIRE"))
        // crossing 1000 m flips to km
        var c4 = NavController(); let far = nav("Maps", dist: 1.2, km: true); c4.onNav(far, nowMs: 0, tripDistM: 0)
        #expect(bytes(c4.sendNav(far, nowMs: 5000, gpsOn: true, tripDistM: 300))[0][3] == 0)
    }
    @Test func counterCycleDistRestAndEta() {
        var c = NavController()
        let n = nav("Maps", dist: 2, km: true, l2: "", rem: 20, remKm: true, eta: "7:45PM")
        var firstKinds: [Int: [UInt8]] = [:]
        for i in 1...40 {
            let f = bytes(c.sendNav(n, nowMs: Double(i), gpsOn: false, tripDistM: 0))[0]
            firstKinds[i] = f
        }
        #expect(firstKinds[29] == Frames.navFrame(dist: 2, km: true, picto: 24, hasLine2: false, line1: "GIRE"))
        #expect(firstKinds[30] == Frames.navFrame(dist: 20, km: true, picto: 8, hasLine2: false, line1: "DIST. REST."))
        #expect(firstKinds[34] == firstKinds[30])
        #expect(firstKinds[35] == Frames.navFrame(dist: 20, km: true, picto: 8, hasLine2: false, line1: "LLEGA 7:45PM"))
        #expect(firstKinds[40] == firstKinds[35])
        // wraps to 1 after 40
        #expect(bytes(c.sendNav(n, nowMs: 41, gpsOn: false, tripDistM: 0))[0] == firstKinds[1])
        // remaining within 150 m of distance: LLEGA keeps the manoeuvre
        var d = NavController(); var near = nav("Maps", dist: 2, km: true, l2: "", rem: 2.1, remKm: true, eta: "8:00")
        near.line1 = "GIRE"
        for i in 1...34 { _ = d.sendNav(near, nowMs: Double(i), gpsOn: false, tripDistM: 0) }
        #expect(bytes(d.sendNav(near, nowMs: 35, gpsOn: false, tripDistM: 0))[0] == Frames.navFrame(dist: 2, km: true, picto: 24, hasLine2: false, line1: "LLEGA 8:00"))
    }
    @Test func closeDistanceResetsCounter() {
        var c = NavController(); let far = nav("Maps", dist: 2, km: true, l2: "")
        for i in 1...10 { _ = c.sendNav(far, nowMs: Double(i), gpsOn: false, tripDistM: 0) }
        // a 300 m manoeuvre resets to 1; then 29 far calls stay below 30 again
        _ = c.sendNav(nav("Maps", dist: 300, l2: ""), nowMs: 11, gpsOn: false, tripDistM: 0)
        let withRem = nav("Maps", dist: 2, km: true, l2: "", rem: 20, remKm: true)
        var last: [UInt8] = []
        for i in 1...28 { last = bytes(c.sendNav(withRem, nowMs: Double(20 + i), gpsOn: false, tripDistM: 0))[0] }
        #expect(last == Frames.navFrame(dist: 2, km: true, picto: 24, hasLine2: false, line1: "GIRE")) // counter 29, not yet DIST. REST.
    }
    @Test func junkIsBlanked() {
        var c = NavController(); var n = nav("Maps"); n.line2 = "WAZE_HEADER"
        #expect(bytes(c.sendNav(n, nowMs: 0, gpsOn: false, tripDistM: 0)).count == 1)
    }
    @Test func tftFramesPerProtocol() {
        let c = NavController(); var n = nav("Prueba", dist: 300, picto: 24)
        n.line2 = "AV 2"
        let r = c.tftFrames(for: n, proto: .raider, tftVariant: 3, xorKey: 0, tripDistM: 0)
        #expect(r.count == 2 && r[0].pauseAfterMs == 400 && r[0].bytes[1] == 0x4F && r[1].bytes[9] == 10 && r.allSatisfy(\.withResponse))
        let t310 = c.tftFrames(for: n, proto: .tft310, tftVariant: 0, xorKey: 234, tripDistM: 0)
        #expect(t310[0].bytes[9] == 3 && t310[0].bytes[0] == 0x5A) // picto 24 -> 3
        let t160 = c.tftFrames(for: n, proto: .tft160, tftVariant: 0, xorKey: 235, tripDistM: 0)
        #expect(TFTCrypto.sumOk(TFTCrypto.unxor(t160[0].bytes, key: 235)))
        // remaining falls back to distance in metres
        #expect(Array(TFTCrypto.unxor(t160[0].bytes, key: 235)[6...8]) == [0, 1, 0x2C])
        var w = nav("Maps", dist: 500); w.source = "Maps"
        var cc = NavController(); cc.onNav(w, nowMs: 0, tripDistM: 100)
        let g = cc.tftFrames(for: w, proto: .tft310, tftVariant: 0, xorKey: 234, tripDistM: 250)
        #expect(Array(g[0].bytes[2...3]) == [0x01, 0x5E]) // 500 - 150 = 350
    }
}
