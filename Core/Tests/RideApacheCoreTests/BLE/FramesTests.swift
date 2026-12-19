import Testing
@testable import RideApacheCore

private func h(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

@Suite struct ClassicFrameTests {
    @Test func navFrameMetres() {
        let f = Frames.navFrame(dist: 200, km: false, picto: 24, hasLine2: false, line1: "GIRE")
        #expect(f == [78, 0x07, 0xD0, 0, 24, 1] + Array("GIRE".utf8) + [36])
    }
    @Test func navFrameConvertsToKmAndCaps() {
        #expect(Frames.navFrame(dist: 1500, km: false, picto: 7, hasLine2: true, line1: "A") == [78, 0, 15, 1, 7, 2, 65, 36])
        #expect(Frames.navFrame(dist: 7000, km: true, picto: 7, hasLine2: false, line1: "") == [78, 0xEA, 0x60, 1, 7, 1, 36])
        // 12.34 km -> round(123.4) = 123
        #expect(Frames.navFrame(dist: 12.34, km: true, picto: 0, hasLine2: false, line1: "")[1...2] == [0, 123])
    }
    @Test func line2AlertClockStatusIdle() {
        #expect(Frames.line2Frame("AV 2") == Array("OAV 2$".utf8))
        #expect(Frames.alertFrame(text: "HOLA") == Array("CHOLA$".utf8))
        #expect(Frames.alertFrame(type: "I", text: "X") == Array("IX$".utf8))
        #expect(Frames.clock(hour24: 0, minute: 5, use24h: false) == [0x48, 12, 5, 0])
        #expect(Frames.clock(hour24: 15, minute: 30, use24h: false) == [0x48, 3, 30, 1])
        #expect(Frames.clock(hour24: 15, minute: 30, use24h: true) == [0x48, 15, 30, 0])
        #expect(Frames.status() == [0x58, 1, 2, 0, 0, 3])
        #expect(Frames.idle == [0x4c, 0x5b])
        #expect(Frames.hex("5711") == [0x57, 0x11])
    }
    @Test func handshakeSequence() {
        let hs = DashSession.classicHandshake(status: Frames.status(), clock: [0x48, 1, 2, 0], riderDash: "LUIS")
        #expect(hs.count == 8)
        #expect(hs[0] == WriteItem([0x01, 0x00], withResponse: true, pauseAfterMs: 1000))
        #expect(hs[1] == WriteItem(Array("VApache RTR$".utf8), pauseAfterMs: 50))
        #expect(hs[3] == WriteItem([0x57, 0x11], pauseAfterMs: 50))
        #expect(hs[5].bytes == Array("MLUIS$".utf8) && hs[7] == hs[5])
        #expect(hs[4].bytes == hs[6].bytes)
    }
}

@Suite struct TextTests {
    @Test func cleanAlert() {
        #expect(DashText.clean("Mamá  llamó $hoy") == "Mama llamo hoy")
        #expect(DashText.clean("ABCDEFGHIJKLMNOPQRSTUVWXYZ") == "ABCDEFGHIJKLMNOPQR")
        #expect(DashText.alertText("llamada") == "LLAMADA")
        #expect(DashText.alertText("$$$") == "")
        #expect(DashText.clean(nil) == "")
    }
    @Test func clean310() {
        #expect(DashText.clean310("Gire a la derecha, Av. 2") == "GIRE A LA DERECH")
        #expect(DashText.clean310("Rotonda salida 3") == "ROTONDA SALIDA 3")
        #expect(DashText.clean310("+-<>^ ñandú") == "+-<>^ NANDU")
        #expect(DashText.clean310("ABCDEFGHIJKLMNO PQRS") == "ABCDEFGHIJKLMNO")
        #expect(DashText.clean310(nil) == "")
    }
    @Test func asciiReplacesUnmappable() {
        #expect(DashText.ascii("aé") == [97, 0x3F])
    }
}

@Suite struct CryptoTests {
    private func frame() -> [UInt8] {
        var f = [UInt8](repeating: 0, count: 20); f[0] = 0x5B; f[1] = 0x4A; f[2] = 0x45; f[19] = 0xFF; return f
    }
    @Test func checksumAndXor() {
        // sum(0x5B+0x4A+0x45)=0xEA(234) -> 255-234 = 21
        let x = TFTCrypto.xor310(frame(), key: 234)
        #expect(x[0] == 0x5B && x[1] == 0x4A && x[19] == 0xFF)
        #expect(x[2] == 0x45 ^ 234 && x[3] == 234 && x[18] == 21 ^ 234)
        #expect(TFTCrypto.xor310(frame(), key: 0) == TFTCrypto.xor310(frame(), key: 234))
        let k = TFTCrypto.xorK(frame(), key: 0)
        #expect(k[18] == 21 && k[2] == 0x45 && k[3] == 0)
        #expect(TFTCrypto.sumOk(k))
        #expect(!TFTCrypto.sumOk(frame()))
    }
    @Test func unxorRoundTrip() {
        let x = TFTCrypto.xor310(frame(), key: 235)
        let u = TFTCrypto.unxor(x, key: 235)
        #expect(TFTCrypto.sumOk(u))
        #expect(u[2] == 0x45)
    }
    @Test func detectKeyOrderAndNone() {
        let rx235 = TFTCrypto.xorK(frame(), key: 235)
        #expect(TFTCrypto.detectKey(rx235, currentKey: 234) == 235)
        #expect(TFTCrypto.detectKey(rx235, currentKey: 235) == 235)
        #expect(TFTCrypto.detectKey(TFTCrypto.xorK(frame(), key: 0), currentKey: 234) == 0)
        var bad = rx235; bad[19] = 0
        #expect(TFTCrypto.detectKey(bad, currentKey: 234) == nil)
        var corrupt = rx235; corrupt[5] ^= 1
        #expect(TFTCrypto.detectKey(corrupt, currentKey: 234) == nil)
        #expect(TFTCrypto.detectKey([1, 2, 3], currentKey: 234) == nil)
    }
}

@Suite struct TFTFrameTests {
    @Test func pictos() {
        #expect([8, 22, 24, 3, 66, 68, 70, 0, 1, 2, 4, 5, 6, 7, 99].map(Pictos.picto160) == [22, 0, 10, 10, 31, 48, 27, 0, 1, 7, 11, 17, 9, 57, 57])
        #expect([8, 22, 24, 3, 66, 68, 70, 0, 1, 2, 4, 5, 6, 7, 99].map(Pictos.pictoRaider) == [22, 0, 10, 10, 28, 48, 32, 0, 1, 2, 11, 12, 9, 57, 57])
        #expect([22, 24, 99, 5].map(Pictos.picto310) == [0, 3, 7, 5])
    }
    @Test func nav310Variants() {
        let v0 = Frames.nav310(variant: 0, dist: 300, param: 0, remaining: 5000, picto: 3, text: "Gire", xorKey: 234)
        #expect(v0[0][0] == 0x5A && v0[0][1] == 0x4E)
        #expect(Array(v0[0][2...9]) == [1, 0x2C, 0, 0, 0, 0x13, 0x88, 3])
        #expect(v0[0][10] == 1 && v0[0][11] == 1 && v0[0][19] == 0xFF && v0[0][18] == 0)
        #expect(v0[1][0] == 0x5B && v0[1][1] == 0x4F && Array(v0[1][2...5]) == Array("GIRE".utf8) && v0[1][19] == 0xFF)
        let v3 = Frames.nav310(variant: 3, dist: 300, param: 5, remaining: 0, picto: 0, text: "A", xorKey: 234)
        #expect(v3[0][0] == 0x5B ^ 0 )  // byte 0 is not XORed
        #expect(TFTCrypto.sumOk(TFTCrypto.unxor(v3[0], key: 234)))
        #expect(TFTCrypto.unxor(v3[0], key: 234)[8] == 0x2C) // remaining falls back to distance
        #expect(Frames.nav310(variant: 2, dist: 1, param: 0, remaining: 0, picto: 0, text: "", xorKey: 234)[0][0] == 0x5B)
        #expect(Frames.nav310(variant: 2, dist: 70000, param: 0, remaining: 0, picto: 0, text: "", xorKey: 234)[0][2...3] == [0xFF, 0xFF])
    }
    @Test func nav160() {
        let f = Frames.nav160(dist: 500, remaining: 0, picto: 22, text: "gire", xorKey: 0)
        #expect(f[0][0] == 90 && f[0][1] == 78 && f[0][9] == 0 && f[0][10] == 1 && f[0][11] == 1 && f[0][14] == 1)
        #expect(Array(f[0][6...8]) == [0, 0x01, 0xF4])
        #expect(f[1][0] == 0x5B && f[1][1] == 0x4F && TFTCrypto.sumOk(f[1]))
        #expect(Frames.nav160(dist: 30, remaining: 0, picto: 22, text: "", xorKey: 0)[0][14] == 3)
        #expect(Frames.nav160(dist: 30, remaining: 0, picto: 24, text: "", xorKey: 0)[0][14] == 4)
        #expect(Frames.nav160(dist: 30, remaining: 0, picto: 6, text: "", xorKey: 0)[0][14] == 1)
        #expect(Frames.nav160(dist: 500, remaining: 0, picto: 7, text: "", xorKey: 0)[0][14] == 5)
        #expect(Frames.nav160(dist: 1200, remaining: 0, picto: 22, text: "", xorKey: 0)[0][14] == 5)
        let arrive = Frames.nav160(dist: 20, remaining: 0, picto: 8, text: "", xorKey: 0)[0]
        #expect(arrive[9] == 34 && arrive[11] == 0)
        #expect(Frames.nav160(dist: 21, remaining: 0, picto: 8, text: "", xorKey: 0)[0][9] == 22)
        #expect(Frames.nav160(dist: 0, remaining: 0, picto: 7, text: "", xorKey: 0)[0][3] == 1) // min distance 1
        let enc = Frames.nav160(dist: 500, remaining: 0, picto: 22, text: "", xorKey: 235)[0]
        #expect(TFTCrypto.sumOk(TFTCrypto.unxor(enc, key: 235)))
    }
    @Test func navRaiderTextFirstNoXor() {
        let f = Frames.navRaider(dist: 100, remaining: 900, picto: 24, text: "Gire")
        #expect(f.count == 2 && f[0][0] == 0x5B && f[0][1] == 0x4F)
        #expect(f[1][0] == 90 && f[1][3] == 100 && Array(f[1][6...8]) == [0, 3, 0x84] && f[1][9] == 10 && f[1][18] == 0)
    }
    private let clock = ClockFields(hour24: 15, minute: 7, second: 9, day: 19, month: 12, year: 2026)
    @Test func keep310() {
        let f = Frames.keep310(is160: false, clock: clock, batteryPercent: 81, sigLevel: 3, keepXor: false, xorKey: 234)
        // sig = min(5, 3+2)=5, bat = (81+19)/20 = 5 -> 0x55
        #expect(Array(f[0...14]) == [0x5B, 0x4A, 0x55, 0, 0, 2, 3, 7, 9, 1, 0, 0, 19, 12, 26] && f[19] == 0xFF)
        let x = Frames.keep310(is160: false, clock: clock, batteryPercent: nil, sigLevel: -1, keepXor: true, xorKey: 234)
        let u = TFTCrypto.unxor(x, key: 234)
        #expect(u[2] == 0x45 && TFTCrypto.sumOk(u))
        let k = Frames.keep310(is160: true, clock: clock, batteryPercent: 0, sigLevel: -1, keepXor: true, xorKey: 235)
        let uk = TFTCrypto.unxor(k, key: 235)
        #expect(uk[2] == 0x41 && uk[3] == 0xFF && uk[5] == 0 && uk[9] == 0 && uk[11] == 0 && TFTCrypto.sumOk(uk))
        #expect(Frames.batteryDigit(percent: 100) == 5 && Frames.batteryDigit(percent: 1) == 1 && Frames.batteryDigit(percent: 20) == 1 && Frames.batteryDigit(percent: 21) == 2)
    }
    @Test func keepRaider() {
        let f = Frames.keepRaider(clock: ClockFields(hour24: 0, minute: 0, second: 1, day: 1, month: 1, year: 2030), batteryPercent: 80, sigLevel: 0)
        #expect(Array(f[0...14]) == [0x5B, 0x4A, 0x24 + 0x0, 0xFF, 0, 2, 12, 0, 1, 0, 0, 2, 1, 1, 30] && f[18] == 0 && f[19] == 0xFF)
        #expect([5, 10, 11, 24, 25, 49, 50, 74, 75, 100].map { Frames.raiderBatteryDigit(percent: $0) } == [0, 0, 1, 1, 2, 2, 3, 3, 4, 4])
        #expect(Frames.raiderBatteryDigit(percent: nil) == 4)
    }
    @Test func protocolMapping() {
        #expect(DashProtocol.tft(forModel: 1) == .tft160 && DashProtocol.tft(forModel: 6) == .raider && DashProtocol.tft(forModel: 0) == .tft310)
        #expect(DashProtocol.tft160.initialXorKey == 235 && DashProtocol.raider.initialXorKey == 0 && DashProtocol.tft310.initialXorKey == 234)
        #expect(DashProtocol.raider.keyFixedAtStart && !DashProtocol.tft160.keyFixedAtStart)
    }
}
