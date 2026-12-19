import Foundation
import Testing
@testable import RideApacheCore

private let loc = SosLocation(lat: 9.9281, lon: -84.0907, timeMs: 1_000_000)

@Suite struct SosTests {
    @Test func contactsMaxThreeAndCountOnlyPhones() {
        var c = SosContacts()
        #expect(c.count == 0 && c.first == nil)
        c.set(0, name: "Ana", phone: "+50688881234")
        c.set(2, name: nil, phone: "911")
        c.set(3, name: "Extra", phone: "000")   // out of range: rejected
        c.set(-1, name: "Neg", phone: "000")
        #expect(c.count == 2)
        #expect(c.active.map(\.phone) == ["+50688881234", "911"])
        #expect(c.first == SosContact(name: "Ana", phone: "+50688881234"))
        c.clear(0)
        c.clear(7)
        #expect(c.count == 1 && c.first?.phone == "911")
        #expect(SosContacts.max == 3)
    }

    @Test func normalMessageWithoutLocation() {
        #expect(Sos.message(rider: "RIDER", location: nil, fall: false, nowMs: 0)
                == "SOS: Necesito ayuda (enviado desde Ride Apache, en moto). No pude obtener la ubicacion.")
        #expect(Sos.message(rider: "  ", location: nil, fall: false, nowMs: 0)
                == "SOS: Necesito ayuda (enviado desde Ride Apache, en moto). No pude obtener la ubicacion.")
    }

    @Test func normalMessageWithNameAndMinutes() {
        // < 2 minutes: no "hace"
        #expect(Sos.message(rider: " Luis ", location: loc, fall: false, nowMs: 1_000_000 + 119_999)
                == "SOS: Luis necesita ayuda (enviado desde Ride Apache, en moto). Ubicacion: https://maps.google.com/?q=9.928100,-84.090700")
        #expect(Sos.message(rider: "Luis", location: loc, fall: false, nowMs: 1_000_000 + 120_000)
                == "SOS: Luis necesita ayuda (enviado desde Ride Apache, en moto). Ubicacion: https://maps.google.com/?q=9.928100,-84.090700 (hace 2 min)")
        #expect(Sos.message(rider: "Luis", location: loc, fall: false, nowMs: 1_000_000 + 600_000)
                .hasSuffix(" (hace 10 min)"))
        // fix in the future: minutes clamp to 0
        #expect(Sos.message(rider: "Luis", location: loc, fall: false, nowMs: 0).hasSuffix("-84.090700"))
    }

    @Test func fallMessage() {
        #expect(Sos.message(rider: "RIDER", location: nil, fall: true, nowMs: 0)
                == "SOS: posible caida en moto. No cancelo la alerta en 30 s (Ride Apache). No pude obtener la ubicacion.")
        #expect(Sos.message(rider: "Luis", location: loc, fall: true, nowMs: 1_000_000 + 180_000)
                == "SOS: posible caida en moto de Luis. No cancelo la alerta en 30 s (Ride Apache). Ubicacion: https://maps.google.com/?q=9.928100,-84.090700 (hace 3 min)")
    }

    @Test func planCallsFirstContactOnlyWhenEnabled() {
        var c = SosContacts()
        c.set(1, name: "B", phone: "+506 7000")
        c.set(2, name: "C", phone: "112")
        let on = Sos.plan(contacts: c, callFirst: true, rider: "RIDER", location: nil, fall: false, nowMs: 0)
        #expect(on.callPhone == "+506 7000")
        #expect(on.recipients.map(\.name) == ["B", "C"])
        #expect(on.dashAlertText == "SOS ENVIADO" && on.dashAlertMs == 8000)
        let off = Sos.plan(contacts: c, callFirst: false, rider: "RIDER", location: nil, fall: false, nowMs: 0)
        #expect(off.callPhone == nil)
        let none = Sos.plan(contacts: SosContacts(), callFirst: true, rider: "RIDER", location: nil, fall: true, nowMs: 0)
        #expect(none.callPhone == nil && none.recipients.isEmpty)
        #expect(none.message.hasPrefix("SOS: posible caida"))
    }

    @Test func telURLEncodesLikeUriEncode() {
        #expect(Sos.telURL("+506 8888-1234") == "tel:%2B506%208888-1234")
        #expect(Sos.telURL("911") == "tel:911")
    }
}
