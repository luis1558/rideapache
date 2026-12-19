import Foundation

/// Pure formatter/state for DataRecorder.java lines:
/// `ms | HH:mm:ss.SSS | source | hex | text | gps_kmh | repeats`.
public enum RecorderFormat {
    public static let maxBytes = 8_388_608
    public static let beatIntervalMs: Double = 2000
    public static let columnsHeader = "# columnas: ms_desde_inicio | hora | origen | hex | texto | gps_kmh | veces_repetida_antes\n"
    public static let fileFullMessage = "Archivo lleno (8 MB), paro la grabación"

    /// DataRecorder.hex: `%02x ` per byte, trimmed.
    public static func hex(_ b: [UInt8]) -> String {
        b.map { String(format: "%02x", Int($0)) }.joined(separator: " ")
    }
    /// DataRecorder.txt: printable ASCII (32..126) else ".".
    public static func txt(_ b: [UInt8]) -> String {
        String(String.UnicodeScalarView(b.map { $0 >= 32 && $0 < 127 ? Unicode.Scalar($0) : "." }))
    }
    /// DataRecorder.gps: "%.1f" or "-" when speed is negative/unknown.
    public static func gps(_ kmh: Float?) -> String {
        guard let kmh, kmh >= 0 else { return "-" }
        return String(format: "%.1f", locale: nil, Double(kmh))
    }
    /// HH:mm:ss.SSS in the device time zone (`utcOffsetSeconds` injected).
    public static func clock(epochMs: Double, utcOffsetSeconds: Int) -> String {
        let total = Int64((epochMs).rounded(.down)) + Int64(utcOffsetSeconds) * 1000
        let day: Int64 = 86_400_000
        let m = ((total % day) + day) % day
        return String(format: "%02d:%02d:%02d.%03d", Int(m / 3_600_000), Int(m / 60_000 % 60), Int(m / 1000 % 60), Int(m % 1000))
    }
    /// DataRecorder.line without the cap check.
    public static func line(epochMs: Double, startMs: Double, utcOffsetSeconds: Int, source: String, body: String) -> String {
        let ms = Int64((epochMs - startMs).rounded(.towardZero))
        return "\(ms) | \(clock(epochMs: epochMs, utcOffsetSeconds: utcOffsetSeconds)) | \(source) | \(body)\n"
    }
    /// `# fin. tramas recibidas T, cambios C`.
    public static func footer(total: Int, changes: Int) -> String { "# fin. tramas recibidas \(total), cambios \(changes)\n" }
    /// DataRecorder.start file name: moto_yyyyMMdd_HHmmss.txt
    public static func fileName(epochMs: Double, utcOffsetSeconds: Int) -> String {
        let t = Int64((epochMs / 1000).rounded(.down)) + Int64(utcOffsetSeconds)
        let days = Int((t >= 0 ? t : t - 86399) / 86400)
        let sec = Int(((t % 86400) + 86400) % 86400)
        // civil from days (Howard Hinnant)
        let z = days + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let mo = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (mo <= 2 ? 1 : 0)
        return String(format: "moto_%04d%02d%02d_%02d%02d%02d.txt", y, mo, d, sec / 3600, sec / 60 % 60, sec % 60)
    }
}

/// Recording session: dedupes RX frames per source, 2 s GPS beat, 8 MB cap.
/// Each call returns the text to append to the file (empty when nothing is written).
public final class RecorderSession {
    public private(set) var on = true
    public private(set) var capReached = false
    public private(set) var total = 0
    public private(set) var changes = 0
    public private(set) var marks = 0
    public private(set) var bytesWritten: Int
    public let startMs: Double
    public let utcOffsetSeconds: Int
    private var lastBeat: Double
    private var last: [String: [UInt8]] = [:]
    private var repeats: [String: Int] = [:]

    /// `headerBytes`: size already in the file (the `# ...` header lines).
    public init(startMs: Double, utcOffsetSeconds: Int, headerBytes: Int = 0) {
        self.startMs = startMs; self.utcOffsetSeconds = utcOffsetSeconds
        self.lastBeat = startMs; self.bytesWritten = headerBytes
    }

    /// Cap check is on the size BEFORE writing (`length() > 8 MB` stops), like Java.
    private func emit(_ nowMs: Double, _ source: String, _ body: String) -> String {
        if bytesWritten > RecorderFormat.maxBytes {
            on = false; capReached = true
            return ""
        }
        let l = RecorderFormat.line(epochMs: nowMs, startMs: startMs, utcOffsetSeconds: utcOffsetSeconds, source: source, body: body)
        bytesWritten += l.utf8.count
        return l
    }

    /// DataRecorder.rx(source, bytes): logs only changes, counting repeats; then the GPS beat.
    public func rx(source: String, bytes: [UInt8], gpsKmh: Float?, nowMs: Double) -> String {
        guard on else { return "" }
        total += 1
        var out = ""
        if last[source] == bytes {
            repeats[source, default: 0] += 1
        } else {
            let rep = repeats[source] ?? 0
            last[source] = bytes
            repeats[source] = 0
            changes += 1
            out += emit(nowMs, "moto \(source)",
                        "\(RecorderFormat.hex(bytes)) | \(RecorderFormat.txt(bytes)) | gps \(RecorderFormat.gps(gpsKmh)) | \(rep)")
        }
        return out + beat(nowMs: nowMs, gpsKmh: gpsKmh)
    }

    /// DataRecorder.tx: `4c5b` keepalive (bytes 4C 5B) is not recorded.
    public func tx(bytes: [UInt8], gpsKmh: Float?, nowMs: Double) -> String {
        guard on, bytes != [0x4C, 0x5B] else { return "" }
        return emit(nowMs, "app->moto", "\(RecorderFormat.hex(bytes)) | \(RecorderFormat.txt(bytes)) | gps \(RecorderFormat.gps(gpsKmh)) | -")
    }

    /// DataRecorder.beat: every >= 2 s.
    public func beat(nowMs: Double, gpsKmh: Float?) -> String {
        guard on, nowMs - lastBeat >= RecorderFormat.beatIntervalMs else { return "" }
        lastBeat = nowMs
        return emit(nowMs, "gps", "- | - | gps \(RecorderFormat.gps(gpsKmh)) | tramas \(total)")
    }

    /// DataRecorder.mark: source "MARCA n".
    public func mark(_ text: String, gpsKmh: Float?, nowMs: Double) -> String {
        guard on else { return "" }
        marks += 1
        return emit(nowMs, "MARCA \(marks)", "\(text) | - | gps \(RecorderFormat.gps(gpsKmh)) | -")
    }

    /// DataRecorder.note: `|` in the text becomes `/`.
    public func note(_ text: String, gpsKmh: Float?, nowMs: Double) -> String {
        guard on else { return "" }
        return emit(nowMs, "registro", "\(text.replacingOccurrences(of: "|", with: "/")) | - | gps \(RecorderFormat.gps(gpsKmh)) | -")
    }
}
