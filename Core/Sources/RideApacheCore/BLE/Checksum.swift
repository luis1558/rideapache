import Foundation

/// 20-byte TFT frame checksum and XOR obfuscation (BikeService xor310/xorK/unxor/sumOk/detectKey).
public enum TFTCrypto {
    static func checksum(_ b: [UInt8]) -> UInt8 {
        var sum = 0
        for i in 0..<18 { sum += Int(b[i]) }
        return UInt8(truncatingIfNeeded: 255 - (sum % 256))
    }

    /// `buf[18] == 255 - (sum(buf[0..<18]) % 256)`.
    public static func sumOk(_ b: [UInt8]) -> Bool {
        guard b.count >= 19 else { return false }
        return Int(b[18]) == 255 - (b[0..<18].reduce(0) { $0 + Int($1) } % 256)
    }

    /// Sets the checksum and XORs bytes 2...18 with `key` (234 when key is 0).
    public static func xor310(_ buf: [UInt8], key: Int) -> [UInt8] {
        var b = buf
        b[18] = checksum(b)
        let k = UInt8(truncatingIfNeeded: key != 0 ? key : 234)
        for i in 2...18 { b[i] ^= k }
        return b
    }

    /// Sets the checksum and XORs bytes 2...18 only when `key != 0`.
    public static func xorK(_ buf: [UInt8], key: Int) -> [UInt8] {
        var b = buf
        b[18] = checksum(b)
        if key != 0 {
            let k = UInt8(truncatingIfNeeded: key)
            for i in 2...18 { b[i] ^= k }
        }
        return b
    }

    /// XORs bytes 2...18 (limited to the array length) without recomputing the checksum.
    public static func unxor(_ buf: [UInt8], key: Int) -> [UInt8] {
        guard buf.count >= 19 else { return buf }
        var b = buf
        let k = UInt8(truncatingIfNeeded: key != 0 ? key : 234)
        var i = 2
        while i <= 18 && i < b.count { b[i] ^= k; i += 1 }
        return b
    }

    /// Tries `key`, the other of 234/235, then 0 against a received frame (`rx[19] == 0xFF`).
    /// Returns the first key whose un-XORed frame passes `sumOk`.
    public static func detectKey(_ rx: [UInt8], currentKey: Int) -> Int? {
        guard rx.count >= 20, rx[19] == 0xFF else { return nil }
        let candidates = [currentKey, currentKey == 234 ? 235 : 234, 0]
        for key in candidates {
            var c = rx
            let k = UInt8(truncatingIfNeeded: key)
            for i in 2...18 { c[i] ^= k }
            if sumOk(c) { return key }
        }
        return nil
    }
}
