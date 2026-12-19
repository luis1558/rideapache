import Testing
@testable import RideApacheCore

private func p(_ t: String?, _ x: String? = nil, _ b: String? = nil, _ s: String? = nil, _ i: String? = nil) -> Nav? {
    NavParser.parse(title: t, text: x, bigText: b, subText: s, infoText: i)
}

@Suite struct NavParserTests {
    @Test func androidSelfTestRoute() {
        // BikeService.test(): "200 m" / "Gira a la derecha hacia Av 2" / "12 km · 18 min"
        let n = p("200 m", "Gira a la derecha hacia Av 2", nil, "12 km · 18 min", nil)!
        #expect(n.picto == 24 && n.line1 == "GIRE" && n.line2 == "DERECHA")
        #expect(n.dist == 200 && !n.km && n.remDist == 12 && n.remKm)
    }
    @Test func distanceUnits() {
        #expect(p("0,5 km", "Gira a la izquierda")!.dist == 500)
        #expect(p("0,5 km", "Gira a la izquierda")!.km == false)
        let km = p("1,5 km", "Gira a la izquierda")!
        #expect(km.dist == 1.5 && km.km && km.picto == 22 && km.line2 == "IZQUIERDA")
        #expect(abs(p("100 ft", "Turn left")!.dist - 30.48) < 1e-9)
        let mi = p("2 mi", "Turn left")!
        #expect(mi.dist == 3.218 && mi.km)
        #expect(p("300 pies", "turn right")!.picto == 24)
        #expect(p("", "")  == nil && p(nil, nil) == nil)
    }
    @Test func etaAndRemaining() {
        #expect(p("100 m", "Gira a la derecha", nil, "5 km · 7:45 p.m.", nil)!.eta == "7:45PM")
        #expect(p("100 m", "Gira a la derecha", nil, "5 km 18:05", nil)!.eta == "18:05")
        #expect(p("100 m", "Gira a la derecha")!.eta == "" && p("100 m", "Gira a la derecha")!.remDist == -1)
    }
    @Test func ruleOrder() {
        #expect(p("Recalculando…")!.picto == 99 && p("Recalculando…")!.line1 == "RECALCULANDO")
        let rb = p("150 m", "En la rotonda toma la 2.ª salida")!
        #expect(rb.picto == 68 && rb.line1 == "ROTONDA" && rb.line2 == "SALIDA 2")
        #expect(p("100 m", "At the roundabout take the 1st exit")!.picto == 70)
        #expect(p("100 m", "Roundabout, third exit")!.picto == 66)
        #expect(p("100 m", "Rotonda")!.line2 == "TOME LA SALIDA")
        let arr = p("50 m", "Has llegado a tu destino, a la derecha")!
        #expect(arr.picto == 8 && arr.line1 == "DESTINO" && arr.line2 == "A LA DERECHA")
        #expect(p("10 m", "Has llegado a tu destino, gira a la derecha")!.picto == 24)
        let u = p("80 m", "Da la vuelta en U")!
        #expect(u.picto == 6 && u.line1 == "RETORNO" && u.line2 == "EN U")
        let sharp = p("80 m", "Gira a la izquierda en curva cerrada")!
        #expect(sharp.picto == 1 && sharp.line1 == "GIRO FUERTE" && sharp.line2 == "IZQUIERDA")
        #expect(p("80 m", "Sharp right")!.picto == 4)
        let slight = p("80 m", "Gira ligeramente a la derecha")!
        #expect(slight.picto == 5 && slight.line1 == "MANTENGASE")
        #expect(p("80 m", "Toma la salida a la izquierda")!.line1 == "SALIDA")
        #expect(p("80 m", "Toma la salida a la izquierda")!.picto == 2)
    }
    @Test func leftRightTieBreakAndStraight() {
        #expect(p("10 m", "Gira a la derecha y luego a la izquierda")!.picto == 24)
        #expect(p("10 m", "Gira a la izquierda y luego a la derecha")!.picto == 22)
        let s = p("2 km", "Sigue recto por Ruta 27")!
        #expect(s.picto == 7 && s.line1 == "SIGA RECTO" && s.line2 == "")
        let only = p("300 m", "Avenida Segunda")!
        #expect(only.picto == 7 && only.line2 == "AVENIDA SEGUNDA" && only.dist == 300)
        #expect(p("Avenida Segunda") == nil)
    }
    @Test func dashAndHelpers() {
        #expect(NavParser.dash("Avenida Central, Café ñandú!", 16) == "AVENIDA CENTRAL")
        #expect(NavParser.dash("a/b:c-d.e", 20) == "A/B:C-D.E")
        #expect(NavParser.dash(nil, 5) == "")
        #expect(NavParser.fmt(12) == "12" && NavParser.fmt(12.34) == "12.3")
        #expect(NavParser.isJunk("WAZE_HEADER") && NavParser.isJunk("WAZE MAIN") && NavParser.isJunk("A_B") && !NavParser.isJunk("GIRE"))
        #expect(p("200 m", "Gira a la derecha")!.description == "GIRE / DERECHA · 200 m (picto 24)")
    }
}
