import Foundation

/// One emergency contact (prefs `sos`: `n<i>` name, `p<i>` phone).
public struct SosContact: Sendable, Equatable {
    public var name: String?
    public var phone: String
    public init(name: String?, phone: String) { self.name = name; self.phone = phone }
}

/// Up to 3 contact slots (Sos.MAX = 3). A slot counts only when it has a phone.
public struct SosContacts: Sendable, Equatable {
    public static let max = 3
    public private(set) var slots: [SosContact?] = Array(repeating: nil, count: SosContacts.max)
    public init() {}

    /// Sos.set: ignored when `index` is out of 0..<3.
    public mutating func set(_ index: Int, name: String?, phone: String) {
        guard slots.indices.contains(index) else { return }
        slots[index] = SosContact(name: name, phone: phone)
    }
    /// Sos.clear.
    public mutating func clear(_ index: Int) {
        guard slots.indices.contains(index) else { return }
        slots[index] = nil
    }
    /// Sos.count: slots with a phone.
    public var count: Int { slots.compactMap { $0 }.count }
    /// Contacts in slot order (the SMS loop order).
    public var active: [SosContact] { slots.compactMap { $0 } }
    /// First contact with a phone (the one `call first` dials).
    public var first: SosContact? { active.first }
}

/// Last known position used in the SOS text (Sos.where).
public struct SosLocation: Sendable, Equatable {
    public var lat: Double, lon: Double
    public var timeMs: Double
    public init(lat: Double, lon: Double, timeMs: Double) { self.lat = lat; self.lon = lon; self.timeMs = timeMs }
}

/// What the app must do when SOS fires (SMS via compose sheet and `tel:` on iOS).
public struct SosPlan: Sendable, Equatable {
    public var message: String
    public var recipients: [SosContact]
    /// Phone to dial after the messages (nil when "call first contact" is off or no contacts).
    public var callPhone: String?
    public var dashAlertText: String
    public var dashAlertMs: Int
}

public enum Sos {
    /// Dash alert shown after firing: `BikeService.alert("sos", "SOS ENVIADO", 8000)`.
    public static let dashAlertText = "SOS ENVIADO"
    public static let dashAlertMs = 8000
    /// Default rider name; it is never written in the SMS.
    public static let defaultRider = "RIDER"

    /// Sos.message(ctx, fall). `rider` is prefs cfg `rider` (trimmed here).
    public static func message(rider: String, location: SosLocation?, fall: Bool, nowMs: Double) -> String {
        let name = rider.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = !name.isEmpty && name != defaultRider
        var text: String
        if !fall {
            let who = named ? "\(name) necesita ayuda" : "Necesito ayuda"
            text = "SOS: \(who) (enviado desde Ride Apache, en moto)."
        } else {
            let de = named ? " de \(name)" : ""
            text = "SOS: posible caida en moto\(de). No cancelo la alerta en 30 s (Ride Apache)."
        }
        guard let loc = location else { return text + " No pude obtener la ubicacion." }
        // Java: Math.max(0, (now - time) / 60000) with long division (truncates toward zero).
        let diff = Int64((nowMs - loc.timeMs).rounded(.towardZero))
        let mins = Swift.max(0, diff / 60000)
        let coords = String(format: "%.6f,%.6f", locale: nil, loc.lat, loc.lon)
        let ago = mins > 1 ? " (hace \(mins) min)" : ""
        return text + " Ubicacion: https://maps.google.com/?q=\(coords)\(ago)"
    }

    /// Sos.fire without side effects: who gets the message, whether to dial.
    public static func plan(contacts: SosContacts, callFirst: Bool, rider: String,
                            location: SosLocation?, fall: Bool, nowMs: Double) -> SosPlan {
        let msg = message(rider: rider, location: location, fall: fall, nowMs: nowMs)
        let first = contacts.first
        return SosPlan(message: msg, recipients: contacts.active,
                       callPhone: callFirst ? first?.phone : nil,
                       dashAlertText: dashAlertText, dashAlertMs: dashAlertMs)
    }

    /// `tel:` URL string with Android `Uri.encode` escaping (unreserved: A-Za-z0-9 -_.!~*'()).
    public static func telURL(_ phone: String) -> String {
        let keep = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()".utf8)
        var out = "tel:"
        for b in phone.utf8 {
            if keep.contains(b) { out.unicodeScalars.append(Unicode.Scalar(b)) }
            else { out += String(format: "%%%02X", Int(b)) }
        }
        return out
    }
}
