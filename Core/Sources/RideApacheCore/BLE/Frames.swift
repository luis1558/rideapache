import Foundation

/// Byte-exact frame builders ported from BikeService (Android).
public enum Frames {
    public static func hex(_ s: String) -> [UInt8] {
        let chars = Array(s)
        return stride(from: 0, to: chars.count / 2 * 2, by: 2).map {
            UInt8(String(chars[$0...$0 + 1]), radix: 16) ?? 0
        }
    }

    // MARK: Apache classic

    /// `'N' hi lo kmFlag picto (hasLine2 ? 2 : 1) line1 '$'` (BikeService.navFrame).
    public static func navFrame(dist: Double, km: Bool, picto: Int, hasLine2: Bool, line1: String) -> [UInt8] {
        var d = dist
        var isKm = km
        if isKm && d >= 6000 { d = 6000 }
        if !isKm && d >= 1000 { d /= 1000; isKm = true }
        let v = Int((d * 10 + 0.5).rounded(.down)) // Java Math.round
        let text = DashText.ascii(line1)
        var f = [UInt8](repeating: 0, count: text.count + 7)
        f[0] = 78
        f[1] = UInt8(truncatingIfNeeded: v >> 8)
        f[2] = UInt8(truncatingIfNeeded: v)
        f[3] = isKm ? 1 : 0
        f[4] = UInt8(truncatingIfNeeded: picto)
        f[5] = hasLine2 ? 2 : 1
        for (i, c) in text.enumerated() { f[6 + i] = c }
        f[f.count - 1] = 36
        return f
    }

    /// `'O' line2 '$'`.
    public static func line2Frame(_ line2: String) -> [UInt8] {
        DashText.ascii("O" + line2 + "$")
    }

    /// `<type><TEXT>$` (type 'C' call default, 'I' nav alerts, 'S', 'M').
    public static func alertFrame(type: Character = "C", text: String) -> [UInt8] {
        DashText.ascii(String(type) + text + "$")
    }

    /// `[0x48, hour, minute, ampm]` (BikeService.sendClock).
    public static func clock(hour24: Int, minute: Int, use24h: Bool) -> [UInt8] {
        var hour = hour24
        var ampm = hour24 < 12 ? 0 : 1
        if use24h {
            ampm = 0
        } else {
            hour %= 12
            if hour == 0 { hour = 12 }
        }
        return [0x48, UInt8(hour), UInt8(minute), UInt8(ampm)]
    }

    /// `[0x58, 1, net, 0, 0, sig]`.
    public static func status(net: Int = 2, sig: Int = 3) -> [UInt8] {
        [0x58, 1, UInt8(truncatingIfNeeded: net), 0, 0, UInt8(truncatingIfNeeded: sig)]
    }

    public static let idle: [UInt8] = hex("4c5b")

    /// Rider banner: `M<dash(rider, 15)>$`.
    public static func riderFrame(riderDash: String) -> [UInt8] {
        DashText.ascii("M" + riderDash + "$")
    }

    // MARK: TFT (310 / 160 / Raider)

    static func put24(_ f: inout [UInt8], at i: Int, _ v: Int) {
        let c = max(0, min(16_777_215, v))
        f[i] = UInt8(truncatingIfNeeded: c >> 16)
        f[i + 1] = UInt8(truncatingIfNeeded: c >> 8)
        f[i + 2] = UInt8(truncatingIfNeeded: c)
    }

    static func textFrame(_ b0: UInt8, _ text: String) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = b0; f[1] = 79; f[19] = 0xFF
        let t = DashText.ascii(DashText.clean310(text))
        for i in 0..<min(t.count, 16) { f[2 + i] = t[i] }
        return f
    }

    /// BikeService.send310: returns the `[N]` frame and the `[O]` text frame (variant 1/3 are XORed).
    public static func nav310(variant: Int, dist: Int, param: Int, remaining: Int, picto: Int, text: String, xorKey: Int) -> [[UInt8]] {
        let xored = variant == 1 || variant == 3
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = variant >= 2 ? 0x5B : 0x5A
        f[1] = 78
        let d = max(0, min(65_535, dist))
        f[2] = UInt8(truncatingIfNeeded: d >> 8)
        f[3] = UInt8(truncatingIfNeeded: d)
        f[4] = UInt8(truncatingIfNeeded: param >> 8)
        f[5] = UInt8(truncatingIfNeeded: param)
        put24(&f, at: 6, remaining <= 0 ? d : remaining)
        f[9] = UInt8(truncatingIfNeeded: picto)
        f[10] = 1; f[11] = 1; f[19] = 0xFF
        var t = textFrame(0x5B, text)
        if xored {
            f = TFTCrypto.xor310(f, key: xorKey)
            t = TFTCrypto.xor310(t, key: xorKey)
        }
        return [f, t]
    }

    /// BikeService.send160 (`ZN` + `[O`), both through xorK.
    public static func nav160(dist: Int, remaining: Int, picto: Int, text: String, xorKey: Int) -> [[UInt8]] {
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = 90; f[1] = 78
        let d = max(1, min(65_535, dist))
        f[2] = UInt8(truncatingIfNeeded: d >> 8)
        f[3] = UInt8(truncatingIfNeeded: d)
        put24(&f, at: 6, remaining <= 0 ? d : remaining)
        let arrive = picto == 8 && dist <= 20
        f[9] = UInt8(arrive ? 34 : Pictos.picto160(picto))
        f[10] = 1
        f[11] = arrive ? 0 : 1
        var v7 = 3
        if picto != 7 && dist <= 1000 {
            let notLeft = !(picto == 22 || picto == 0 || picto == 1 || picto == 2)
            if dist >= 65 || notLeft {
                let notRight = !(picto == 24 || picto == 3 || picto == 4 || picto == 5)
                v7 = (dist >= 65 || notRight) ? 1 : 4
            }
        } else {
            v7 = 5
        }
        f[14] = UInt8(v7)
        f[19] = 0xFF
        let t = textFrame(0x5B, text)
        return [TFTCrypto.xorK(f, key: xorKey), TFTCrypto.xorK(t, key: xorKey)]
    }

    /// BikeService.sendRaider: text frame first (pause 400 ms), then `ZN`; no XOR.
    public static func navRaider(dist: Int, remaining: Int, picto: Int, text: String) -> [[UInt8]] {
        let t = textFrame(0x5B, text)
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = 90; f[1] = 78
        let d = max(0, min(65_535, dist))
        f[2] = UInt8(truncatingIfNeeded: d >> 8)
        f[3] = UInt8(truncatingIfNeeded: d)
        put24(&f, at: 6, remaining <= 0 ? d : remaining)
        f[9] = UInt8(Pictos.pictoRaider(picto))
        f[10] = 1; f[11] = 1; f[19] = 0xFF
        return [t, f]
    }

    // MARK: TFT keep-alive

    /// Signal digit shared by keep310/keepRaider: `min(5, sig+2)` or 4 when unknown (-1).
    static func sigDigit(_ sigLevel: Int) -> Int { sigLevel >= 0 ? min(5, sigLevel + 2) : 4 }

    /// 310 / 160 battery digit: clamp(1...5, (percent+19)/20). `nil` (unreadable) -> 5.
    public static func batteryDigit(percent: Int?) -> Int {
        guard let p = percent else { return 5 }
        return max(1, min(5, (p + 19) / 20))
    }

    /// Raider battery digit thresholds. `nil` -> 4.
    public static func raiderBatteryDigit(percent: Int?) -> Int {
        guard let p = percent else { return 4 }
        if p <= 10 { return 0 }
        if p <= 24 { return 1 }
        if p <= 49 { return 2 }
        if p <= 74 { return 3 }
        return 4
    }

    /// BikeService.keep310 (also used for the 160 variant when `is160`).
    public static func keep310(is160: Bool, clock c: ClockFields, batteryPercent: Int?, sigLevel: Int, keepXor: Bool, xorKey: Int) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = 91; f[1] = 74
        f[2] = UInt8(sigDigit(sigLevel) * 16 + batteryDigit(percent: batteryPercent))
        f[3] = is160 ? 0xFF : 0
        f[4] = 0
        f[5] = is160 ? 0 : 2
        f[6] = UInt8(c.hour12); f[7] = UInt8(c.minute); f[8] = UInt8(c.second)
        // 310: 1 if PM. 160: 1 if AM (decompiled branch is partly lost; see odd log).
        f[9] = is160 ? (c.isPM ? 0 : 1) : (c.isPM ? 1 : 0)
        if is160 { f[11] = sigLevel >= 0 ? 2 : 0 }
        f[12] = UInt8(c.day); f[13] = UInt8(c.month); f[14] = UInt8(c.year % 100)
        f[19] = 0xFF
        if is160 { return TFTCrypto.xorK(f, key: xorKey) }
        return keepXor ? TFTCrypto.xor310(f, key: xorKey) : f
    }

    /// BikeService.keepRaider (never XORed).
    public static func keepRaider(clock c: ClockFields, batteryPercent: Int?, sigLevel: Int) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: 20)
        f[0] = 91; f[1] = 74
        f[2] = UInt8(sigDigit(sigLevel) * 16 + raiderBatteryDigit(percent: batteryPercent))
        f[3] = 0xFF; f[4] = 0; f[5] = 2
        f[6] = UInt8(c.hour12); f[7] = UInt8(c.minute); f[8] = UInt8(c.second)
        f[9] = c.isPM ? 1 : 0
        f[10] = 0
        f[11] = sigLevel >= 0 ? 2 : 0
        f[12] = UInt8(c.day); f[13] = UInt8(c.month); f[14] = UInt8(c.year % 100)
        f[19] = 0xFF
        return f
    }
}

/// Picto translation tables (BikeService.picto160 / pictoRaider and the 310 remap done in tick310).
public enum Pictos {
    public static func picto160(_ p: Int) -> Int {
        switch p {
        case 8: return 22
        case 22: return 0
        case 24, 3: return 10
        case 66: return 31
        case 68: return 48
        case 70: return 27
        case 0: return 0
        case 1: return 1
        case 2: return 7
        case 4: return 11
        case 5: return 17
        case 6: return 9
        default: return 57
        }
    }

    public static func pictoRaider(_ p: Int) -> Int {
        switch p {
        case 8: return 22
        case 22: return 0
        case 24, 3: return 10
        case 66: return 28
        case 68: return 48
        case 70: return 32
        case 0: return 0
        case 1: return 1
        case 2: return 2
        case 4: return 11
        case 5: return 12
        case 6: return 9
        default: return 57
        }
    }

    /// 310 remap in tick310: 22 -> 0, 24 -> 3, 99 -> 7, others unchanged.
    public static func picto310(_ p: Int) -> Int {
        switch p {
        case 22: return 0
        case 24: return 3
        case 99: return 7
        default: return p
        }
    }
}
