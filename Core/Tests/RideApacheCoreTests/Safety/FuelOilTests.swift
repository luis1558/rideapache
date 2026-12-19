import Foundation
import Testing
@testable import RideApacheCore

@Suite struct FuelTests {
    @Test func defaultsDecodedFromBitPatterns() {
        #expect(Float(bitPattern: 1094713344) == 12 && Fuel.defaultTank == 12)
        #expect(Float(bitPattern: 1108082688) == 35 && Fuel.defaultKml == 35)
        let f = Fuel()
        #expect(f.tank == 12 && f.kml == 35 && !f.configured && !f.real)
        #expect(f.leftL(odo3: 5000) == -1 && f.rangeKm(odo3: 5000) == -1)
        #expect(f.check(odo3: 5000) == nil)
        #expect(f.tripL(km: 70) == 2.0)
    }

    @Test func setTankBounds() {
        let f = Fuel()
        #expect(!f.setTank(3) && !f.setTank(40) && f.tank == 12)
        #expect(f.setTank(3.1) && f.tank == 3.1)
        #expect(f.setTank(39.9) && f.tank == 39.9)
    }

    @Test func fillNeedsOdometer() {
        let f = Fuel()
        #expect(f.fill(liters: 8, price: 0, full: true, odo3: -1) == "Conectá la moto para leer el odómetro")
        #expect(f.state == FuelState())
    }

    @Test func fullFillsMeasureAndBlendKml() {
        let f = Fuel()
        #expect(f.fill(liters: 8, price: 0, full: true, odo3: 10_000) == "Llenada guardada. Con la próxima calculo tu km/L real")
        #expect(f.state.odo == 10_000 && f.state.left == 12 && f.state.prevFull && f.configured)
        #expect(f.fill(liters: 10, price: 0, full: true, odo3: 14_000) == "Rendimiento: 40.0 km/L")
        #expect(f.state.kml == 40 && f.real && f.kml == 40)
        #expect(f.fill(liters: 10, price: 0, full: true, odo3: 17_000) == "Rendimiento: 30.0 km/L")
        let blended: Float = 40 * 0.4 + 0.6 * 30
        #expect(f.state.kml == blended)
        #expect(abs(f.state.kml - 34) < 1e-4)
    }

    @Test func kmlOutsideRangeIsRejected() {
        let f = Fuel()
        _ = f.fill(liters: 8, price: 0, full: true, odo3: 0)
        // exactly 8.0 km/L: rejected (strict >8)
        #expect(f.fill(liters: 10, price: 0, full: true, odo3: 800) == "Llenada guardada")
        #expect(f.state.kml == 0 && f.state.odo == 800 && f.state.prevFull)
        // 90.0 exactly rejected
        #expect(f.fill(liters: 10, price: 0, full: true, odo3: 800 + 9000) == "Llenada guardada")
        #expect(f.state.kml == 0)
        // 8.1 accepted
        #expect(f.fill(liters: 10, price: 0, full: true, odo3: 9800 + 810) == "Rendimiento: 8.1 km/L")
    }

    @Test func partialFillAndSmallFill() {
        let f = Fuel()
        _ = f.fill(liters: 8, price: 0, full: true, odo3: 0)
        // partial: no kml, left = min(tank, current left + liters), prevFull false
        #expect(f.fill(liters: 3, price: 0, full: false, odo3: 350) == "Guardado")
        // left was 12 - (35/35) = 11 -> +3 capped at 12
        #expect(f.state.left == 12 && !f.state.prevFull && f.state.odo == 350)
        _ = f.fill(liters: 0.5, price: 0, full: true, odo3: 1000)
        #expect(f.state.kml == 0)
        // prevFull false (previous partial) -> no measurement
        let g = Fuel()
        _ = g.fill(liters: 8, price: 0, full: true, odo3: 0)
        _ = g.fill(liters: 2, price: 0, full: false, odo3: 100)
        #expect(g.fill(liters: 9, price: 0, full: true, odo3: 4000) == "Llenada guardada. Con la próxima calculo tu km/L real")
        #expect(g.state.kml == 0)
    }

    @Test func priceAndLitersFromPrice() {
        let f = Fuel()
        _ = f.fill(liters: 5, price: 3000, full: false, odo3: 100)
        #expect(f.state.price == 600)
        _ = f.fill(liters: 0, price: 1200, full: false, odo3: 100)
        #expect(f.state.price == 600)
        // liters 2 derived from price: left = min(12, leftL + 2)
        let g = Fuel()
        g.state.price = 600
        _ = g.fill(liters: 0, price: 1200, full: false, odo3: 0)
        let expected: Float = 1
        #expect(g.state.left == expected)   // Java quirk: leftL is -1 before the first fill
    }

    @Test func rangeAndLeft() {
        var s = FuelState(); s.odo = 0; s.left = 12; s.kml = 10
        let f = Fuel(state: s)
        #expect(f.leftL(odo3: 0) == 12 && f.rangeKm(odo3: 0) == 120)
        #expect(f.leftL(odo3: 800) == 4 && f.rangeKm(odo3: 800) == 40)
        #expect(f.leftL(odo3: 5000) == 0 && f.rangeKm(odo3: 5000) == 0)
        // odometer behind the fill odometer: left unchanged
        var t = s; t.odo = 1000
        #expect(Fuel(state: t).leftL(odo3: 10) == 12)
        // left unset -> tank
        var u = FuelState(); u.odo = 0; u.kml = 10
        #expect(Fuel(state: u).leftL(odo3: 0) == 12)
    }

    @Test func alertLevelsOncePerFill() {
        var s = FuelState(); s.odo = 0; s.left = 12; s.kml = 10
        let f = Fuel(state: s)
        #expect(f.check(odo3: 790) == nil)    // 41 km
        #expect(f.check(odo3: 800) == FuelAlert(level: 1, rangeKm: 40, dashText: "GASOLINA ~40 KM", alertMs: 10000))
        #expect(f.check(odo3: 800) == nil)
        #expect(f.check(odo3: 1040) == nil)   // 16 km, level 1 already shown
        #expect(f.check(odo3: 1050) == FuelAlert(level: 2, rangeKm: 15, dashText: "GASOLINA ~15 KM", alertMs: 10000))
        #expect(f.check(odo3: 1100) == nil)
        // refuel resets
        _ = f.fill(liters: 10, price: 0, full: false, odo3: 1100)
        #expect(f.warned == 0)
    }

    @Test func goingAboveFortyResetsWarned() {
        var s = FuelState(); s.odo = 0; s.left = 12; s.kml = 10
        let f = Fuel(state: s)
        _ = f.check(odo3: 800)
        #expect(f.warned == 1)
        f.state.left = 12; f.state.odo = 800        // e.g. more fuel added elsewhere: range 120
        #expect(f.check(odo3: 800) == nil && f.warned == 0)
        #expect(f.check(odo3: 800 + 800)?.level == 1)
    }
}

@Suite struct OilTests {
    @Test func defaultsAndLeft() {
        let o = Oil()
        #expect(o.state.every == 2500 && o.state.last == -1)
        #expect(o.left(odo3: 12_000) == nil)          // last unknown
        o.set(last: 1000, every: 2500)
        #expect(o.left(odo3: -1) == nil)              // odometer unknown
        #expect(o.left(odo3: 12_000) == 2300)         // 1000 + 2500 - 1200
        #expect(o.left(odo3: 12_009) == 2300)         // km floor
    }

    @Test func everyIsClampedToHundred() {
        let o = Oil()
        o.set(last: 0, every: 50)
        #expect(o.state.every == 100)
        o.set(last: 0, every: 100)
        #expect(o.state.every == 100)
        o.set(last: 0, every: 3000)
        #expect(o.state.every == 3000)
    }

    @Test func alertTextsAndThreshold() {
        let o = Oil()
        o.set(last: 1000, every: 1000)   // due at 2000
        #expect(o.check(odo3: 18_990, nowMs: 0) == nil)   // 101 km left
        #expect(o.check(odo3: 19_000, nowMs: 0) == OilAlert(dashText: "ACEITE EN 100 KM", alertMs: 10000))
        #expect(o.check(odo3: 20_000, nowMs: 7_199_999) == nil)
        #expect(o.check(odo3: 20_000, nowMs: 7_200_000) == OilAlert(dashText: "TOCA CAMBIO ACEITE", alertMs: 10000))
        #expect(o.check(odo3: 20_500, nowMs: 7_200_001) == nil)
        #expect(o.check(odo3: 20_500, nowMs: 14_400_000)?.dashText == "TOCA CAMBIO ACEITE")
        // unknown odometer: nothing
        #expect(o.check(odo3: -1, nowMs: 99_999_999_999) == nil)
    }

    @Test func markChanged() {
        let o = Oil()
        #expect(o.markChanged(odo3: -1) == nil && o.state.last == -1)
        #expect(o.markChanged(odo3: 25_000) == "Listo: próximo cambio a los 5000 km")
        #expect(o.state.last == 2500 && o.state.every == 2500)
        #expect(o.markChanged(odo3: 30_000, every: 50) == "Listo: próximo cambio a los 3050 km")
        #expect(o.state.last == 3000 && o.state.every == 100)
        #expect(o.left(odo3: 30_000) == 100)
    }
}
