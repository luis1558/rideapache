import Foundation

/// A turn instruction destined for the dash (NavParser$Nav).
public struct Nav: Sendable, Equatable, CustomStringConvertible {
    public var picto = 0
    public var line1 = ""
    public var line2 = ""
    public var dist: Double = 0
    public var km = false
    public var remDist: Double = -1
    public var remKm = false
    public var eta = ""
    public var source = ""
    public init() {}

    public var description: String {
        let l2 = line2.isEmpty ? "" : " / \(line2)"
        return "\(line1)\(l2) · \(NavParser.fmt(dist))\(km ? " km" : " m") (picto \(picto))"
    }
}

/// Port of NavParser: free text (notification-style) to a `Nav`.
public enum NavParser {
    private static let distRe = try! NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)\s*(km|m|mi|ft|pies)\b"#)
    private static let etaRe = try! NSRegularExpression(pattern: #"\b([01]?\d|2[0-3]):([0-5]\d)\s*(a\.?\s*m\.?|p\.?\s*m\.?)?"#)
    private static let exitRe = try! NSRegularExpression(pattern: #"(\d)\s*(?:a|ª|º|°|\.ª|st|nd|rd|th)?\s*(?:salida|exit)|(?:salida|exit)\s*(?:n(?:o|umero|º)?\.?\s*)?(\d)"#)

    private static func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
        let r = m.range(at: i)
        guard r.location != NSNotFound, let rr = Range(r, in: s) else { return nil }
        return String(s[rr])
    }

    public static func norm(_ s: String?) -> String {
        guard let s else { return "" }
        return DashText.stripMarks(s).lowercased()
    }

    /// Uppercase, accents removed, `[A-Z0-9 .:\-/]` only, whitespace collapsed, cut to `max`.
    public static func dash(_ s: String?, _ max: Int) -> String {
        let up = DashText.stripMarks(s ?? "").uppercased()
        var mapped = ""
        for u in up.unicodeScalars {
            let v = u.value
            let ok = (v >= 65 && v <= 90) || (v >= 48 && v <= 57) || " .:-/".unicodeScalars.contains(u)
            mapped.unicodeScalars.append(ok ? u : " ")
        }
        var out = mapped.split(whereSeparator: { $0 == " " }).joined(separator: " ")
        if out.count > max { out = String(out.prefix(max)).trimmingCharacters(in: .whitespaces) }
        return out
    }

    static func fmt(_ d: Double) -> String {
        d != d.rounded(.down) ? String(format: "%.1f", d) : String(Int(d))
    }

    static func has(_ s: String, _ words: [String]) -> Bool { words.contains { s.contains($0) } }

    static func idx(_ s: String, _ w: String) -> Int {
        guard let r = s.range(of: w) else { return Int.max }
        return s.distance(from: s.startIndex, to: r.lowerBound)
    }

    static func join(_ parts: [String?]) -> String {
        var out = ""
        for p in parts { if let p, !p.isEmpty { out += " " + p } }
        return out + " "
    }

    /// First "<n> <unit>" found. `km` is true for km and miles (converted to km).
    static func findDist(_ s: String?) -> (value: Double, km: Bool)? {
        guard let s else { return nil }
        let n = norm(s)
        guard let m = distRe.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)),
              let num = group(m, 1, in: n), let unit = group(m, 2, in: n),
              let v = Double(num.replacingOccurrences(of: ",", with: ".")) else { return nil }
        switch unit {
        case "ft", "pies": return (v * 0.3048, false)
        case "km": return (v, true)
        case "mi": return (v * 1.609, true)
        default: return (v, false)
        }
    }

    static func findEta(_ s: String?) -> String {
        guard let s else { return "" }
        let n = norm(s)
        guard let m = etaRe.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)),
              let h = group(m, 1, in: n), let hh = Int(h), let mm = group(m, 2, in: n) else { return "" }
        var suffix = ""
        if let ap = group(m, 3, in: n) { suffix = ap.hasPrefix("p") ? "PM" : "AM" }
        return "\(hh):\(mm)\(suffix)"
    }

    /// Roundabout exit number, 0 when unknown.
    static func exitNumber(_ s: String) -> Int {
        if let m = exitRe.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) {
            let g = group(m, 1, in: s) ?? group(m, 2, in: s)
            return Int(g ?? "") ?? 0
        }
        let ordinals = [("primera", "first", 1), ("segunda", "second", 2), ("tercera", "third", 3),
                        ("cuarta", "fourth", 4), ("quinta", "fifth", 5), ("sexta", "sixth", 6)]
        for (es, en, n) in ordinals where s.contains(es + " salida") || s.contains(en + " exit") { return n }
        return 0
    }

    private static func stripDistances(_ s: String) -> String {
        let re = try! NSRegularExpression(pattern: #"\d+([.,]\d+)?\s*(km|m|mi|ft|pies)\b"#, options: .caseInsensitive)
        let r = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        let sep = try! NSRegularExpression(pattern: #"[\s·-]+"#)
        return sep.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..., in: r), withTemplate: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// title, text, bigText, subText (remaining distance/time), infoText.
    /// Returns nil when there is nothing usable (empty text, or no direction/straight words and no distance).
    ///
    /// Reconstruction notes (the decompiler lost parts of the Java): the free-text haystack is
    /// title + text + bigText + infoText, and the keyword lists for "slight/keep/exit" and
    /// "straight" include the words declared next to them in the Java constants.
    public static func parse(title: String?, text: String?, bigText: String?, subText: String?, infoText: String?) -> Nav? {
        let hay = norm(join([title, text, bigText, infoText]))
        if hay.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        var nav = Nav()
        let d = findDist(title) ?? findDist(text) ?? findDist(bigText)
        if let d { nav.dist = d.value; nav.km = d.km }
        if let r = findDist(subText) ?? findDist(infoText) { nav.remDist = r.value; nav.remKm = r.km }
        nav.eta = findEta(join([subText, infoText]))
        if nav.km && nav.dist < 1 { nav.dist *= 1000; nav.km = false }

        var left = has(hay, ["izquierda", "izq.", " left"])
        var right = has(hay, ["derecha", "der.", " right"])
        if left && right {
            if min(idx(hay, "izquierda"), idx(hay, " left")) >= min(idx(hay, "derecha"), idx(hay, " right")) {
                left = false
            } else {
                right = false
            }
        }

        func finish(_ p: Int, _ l1: String, _ l2: String) -> Nav {
            nav.picto = p; nav.line1 = dash(l1, 13); nav.line2 = dash(l2, 16); return nav
        }
        let side = left ? "IZQUIERDA" : "DERECHA"

        if has(hay, ["recalcul", "rerout", "nueva ruta", "buscando ruta"]) {
            nav.dist = 0; nav.km = false
            return finish(99, "RECALCULANDO", "")
        }
        if has(hay, ["rotonda", "glorieta", "redondel", "roundabout", "traffic circle"]) {
            let n = exitNumber(hay)
            let picto: Int
            switch n { case 1: picto = 70; case 2: picto = 68; case 3: picto = 66; default: picto = 6 }
            return finish(picto, "ROTONDA", n > 0 ? "SALIDA \(n)" : "TOME LA SALIDA")
        }
        if has(hay, ["has llegado", "you will arrive", "tu destino", "destino", "you have arrived"]),
           !has(hay, ["gira", "gire", "doble", "turn "]) {
            return finish(8, "DESTINO", left ? "A LA IZQUIERDA" : (right ? "A LA DERECHA" : ""))
        }
        if has(hay, ["vuelta en u", "de la vuelta", "media vuelta", "u-turn", "da la vuelta"]) {
            return finish(6, "RETORNO", "EN U")
        }
        if left || right {
            if has(hay, ["cerrada", "pronunciad", "fuerte", "sharp"]) {
                return finish(left ? 1 : 4, "GIRO FUERTE", side)
            }
            if has(hay, ["ligera", "suave", "slight", "keep", "mantente", "mantenerse", "incorpor", "bifurca", "salida", "exit", "ramp"]) {
                let l1 = has(hay, ["salida", "exit", "ramp"]) ? "SALIDA" : "MANTENGASE"
                return finish(left ? 2 : 5, l1, side)
            }
            return finish(left ? 22 : 24, "GIRE", side)
        }
        if has(hay, ["recto", "por ", "sigue", "continue", "dirigete", "head "]) {
            return finish(7, "SIGA RECTO", "")
        }
        guard d != nil else { return nil }
        var street = stripDistances(title ?? "")
        if street.isEmpty, let t = text { street = stripDistances(t) }
        return finish(7, "SIGA RECTO", street)
    }

    /// WazeReader.junk: header / id-like strings that must never reach the dash.
    public static func isJunk(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.contains("HEADER") { return true }
        func fullMatch(_ p: String) -> Bool {
            t.range(of: "^(?:\(p))$", options: .regularExpression) != nil
        }
        return fullMatch("WAZE[ _A-Z]*") || fullMatch("[A-Z]+(_[A-Z]+)+")
    }
}
