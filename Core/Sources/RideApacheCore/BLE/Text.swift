import Foundation

/// Text sanitizers ported from BikeService.clean / clean310 / ascii.
public enum DashText {
    /// Java `getBytes(US_ASCII)`: unmappable characters become '?'.
    public static func ascii(_ s: String) -> [UInt8] {
        s.unicodeScalars.map { $0.value < 128 ? UInt8($0.value) : 0x3F }
    }

    /// NFD + drop combining marks (`\p{M}`).
    static func stripMarks(_ s: String) -> String {
        let nfd = s.decomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(nfd.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: return false
            default: return true
            }
        }))
    }

    /// BikeService.clean: alert text. NFD-stripped, only 0x20...0x7E, `$` removed,
    /// trimmed, whitespace runs collapsed, max 18 characters (not uppercased here).
    public static func clean(_ s: String?) -> String {
        guard let s else { return "" }
        let ascii = String(String.UnicodeScalarView(stripMarks(s).unicodeScalars.filter {
            $0.value >= 0x20 && $0.value <= 0x7E && $0 != "$"
        }))
        let trimmed = ascii.trimmingCharacters(in: .whitespaces)
        var out = ""
        var lastSpace = false
        for ch in trimmed {
            if ch == " " { if !lastSpace { out.append(ch) }; lastSpace = true }
            else { out.append(ch); lastSpace = false }
        }
        return String(out.prefix(18))
    }

    /// Alert text as sent to the classic dash: clean + uppercase (empty means "no alert").
    public static func alertText(_ s: String?) -> String {
        clean(s).uppercased()
    }

    /// BikeService.clean310: A-Z 0-9 and "+-<>^" only; other runs become one space; max 16.
    public static func clean310(_ s: String?) -> String {
        guard let s else { return "" }
        let up = stripMarks(s).uppercased()
        var out = ""
        for u in up.unicodeScalars {
            let v = u.value
            let ok = (v >= 65 && v <= 90) || (v >= 48 && v <= 57) || "+-<>^".unicodeScalars.contains(u)
            if ok {
                out.unicodeScalars.append(u)
            } else if !out.isEmpty && out.last != " " {
                out.append(" ")
            }
        }
        var t = out.trimmingCharacters(in: .whitespaces)
        if t.count > 16 {
            t = String(t.prefix(16)).trimmingCharacters(in: .whitespaces)
        }
        return t
    }
}
