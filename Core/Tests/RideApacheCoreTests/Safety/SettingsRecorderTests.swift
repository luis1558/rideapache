import Foundation
import Testing
@testable import RideApacheCore

@Suite struct SettingsTests {
    @Test func keysAndDefaults() {
        #expect([PrefsSuite.cfg, PrefsSuite.sos, PrefsSuite.fuel, PrefsSuite.oil, PrefsSuite.stats, PrefsSuite.parking, PrefsSuite.trips, PrefsSuite.usage]
                == ["cfg", "sos", "fuel", "oil", "stats", "parking", "trips", "uso"])
        #expect([CfgKey.mac, CfgKey.name, CfgKey.model, CfgKey.rider, CfgKey.h24, CfgKey.tftVar, CfgKey.ch5503, CfgKey.calls,
                 CfgKey.msgs, CfgKey.accent, CfgKey.betaKey, CfgKey.updCheck, CfgKey.askedBattery, CfgKey.askedPhone]
                == ["mac", "name", "model", "rider", "h24", "tftVar", "ch5503", "calls", "msgs", "accent", "betaKey", "updCheck", "askedBattery", "askedPhone"])
        #expect(SosKey.name(0) == "n0" && SosKey.phone(2) == "p2" && SosKey.call == "call" && SosKey.crash == "crash")
        #expect([FuelKey.odo, FuelKey.left, FuelKey.price, FuelKey.tank, FuelKey.kml, FuelKey.prevFull]
                == ["odo", "left", "price", "tank", "kml", "prevFull"])
        #expect([OilKey.last, OilKey.every] == ["last", "every"])
        #expect([StatsKey.rutas, StatsKey.avisos, StatsKey.conex] == ["rutas", "avisos", "conex"])
        #expect([ParkingKey.lat, ParkingKey.lon, ParkingKey.acc, ParkingKey.at] == ["lat", "lon", "acc", "at"])
        #expect([TripsKey.list, TripsKey.cur, TripsKey.auto, TripsKey.limit, TripsKey.best060, TripsKey.record]
                == ["list", "cur", "auto", "limit", "best060", "record"])
        #expect(SettingsDefaults.rider == "RIDER" && SettingsDefaults.calls && SettingsDefaults.msgs && !SettingsDefaults.h24)
        #expect(SettingsDefaults.tftVarUI == 1 && SettingsDefaults.tftVarService == 3)
        #expect(SettingsDefaults.sosCall && SettingsDefaults.sosCrash && SettingsDefaults.tripsAuto)
        #expect(SettingsDefaults.fuelTank == 12 && SettingsDefaults.fuelOdo == -1 && SettingsDefaults.fuelKml == 0)
        #expect(SettingsDefaults.oilEvery == 2500 && SettingsDefaults.oilMinEvery == 100 && SettingsDefaults.oilLast == -1)
        #expect(SettingsDefaults.tripsList == "[]" && SettingsDefaults.tripsLimit == 0)
    }
}

@Suite struct RecorderTests {
    @Test func hexTxtGps() {
        #expect(RecorderFormat.hex([0x4c, 0x5b, 0x00, 0xff]) == "4c 5b 00 ff")
        #expect(RecorderFormat.hex([]) == "")
        #expect(RecorderFormat.txt([0x41, 0x1f, 0x20, 0x7e, 0x7f, 0xff]) == "A. ~..")
        #expect(RecorderFormat.gps(12.34) == "12.3" && RecorderFormat.gps(0) == "0.0")
        #expect(RecorderFormat.gps(-1) == "-" && RecorderFormat.gps(nil) == "-")
    }

    @Test func clockAndLine() {
        #expect(RecorderFormat.clock(epochMs: 3_723_004, utcOffsetSeconds: 0) == "01:02:03.004")
        #expect(RecorderFormat.clock(epochMs: 3_723_004, utcOffsetSeconds: -21600) == "19:02:03.004")
        #expect(RecorderFormat.line(epochMs: 3_723_004, startMs: 3_000_000, utcOffsetSeconds: 0, source: "gps", body: "x")
                == "723004 | 01:02:03.004 | gps | x\n")
    }

    @Test func fileName() {
        #expect(RecorderFormat.fileName(epochMs: 1_797_675_072_000, utcOffsetSeconds: -21600) == "moto_20261219_041112.txt")
        #expect(RecorderFormat.fileName(epochMs: 1_797_645_600_000, utcOffsetSeconds: -21600) == "moto_20261218_200000.txt")
        #expect(RecorderFormat.footer(total: 9, changes: 4) == "# fin. tramas recibidas 9, cambios 4\n")
        #expect(RecorderFormat.maxBytes == 8_388_608)
    }

    @Test func rxLogsChangesWithRepeatsAndBeat() {
        let r = RecorderSession(startMs: 0, utcOffsetSeconds: 0)
        #expect(r.rx(source: "5501", bytes: [0x41, 0x10], gpsKmh: 12.34, nowMs: 100)
                == "100 | 00:00:00.100 | moto 5501 | 41 10 | A. | gps 12.3 | 0\n")
        #expect(r.rx(source: "5501", bytes: [0x41, 0x10], gpsKmh: 12.34, nowMs: 200) == "")
        let out = r.rx(source: "5501", bytes: [0x42], gpsKmh: nil, nowMs: 2000)
        #expect(out == "2000 | 00:00:02.000 | moto 5501 | 42 | B | gps - | 1\n2000 | 00:00:02.000 | gps | - | - | gps - | tramas 3\n")
        #expect(r.total == 3 && r.changes == 2)
        // another source starts its own repeat count
        #expect(r.rx(source: "5504", bytes: [0x42], gpsKmh: 1, nowMs: 2100)
                == "2100 | 00:00:02.100 | moto 5504 | 42 | B | gps 1.0 | 0\n")
        // the beat waits 2 s from the previous one
        #expect(r.beat(nowMs: 3999, gpsKmh: 5) == "")
        #expect(r.beat(nowMs: 4000, gpsKmh: 5) == "4000 | 00:00:04.000 | gps | - | - | gps 5.0 | tramas 4\n")
    }

    @Test func txSkipsKeepalive() {
        let r = RecorderSession(startMs: 0, utcOffsetSeconds: 0)
        #expect(r.tx(bytes: [0x4c, 0x5b], gpsKmh: 3, nowMs: 10) == "")
        #expect(r.tx(bytes: [0x4c, 0x5b, 0x00], gpsKmh: 3, nowMs: 10) == "10 | 00:00:00.010 | app->moto | 4c 5b 00 | L[. | gps 3.0 | -\n")
        #expect(r.tx(bytes: [0x58, 0x01], gpsKmh: nil, nowMs: 20) == "20 | 00:00:00.020 | app->moto | 58 01 | X. | gps - | -\n")
    }

    @Test func markAndNote() {
        let r = RecorderSession(startMs: 0, utcOffsetSeconds: 0)
        #expect(r.mark("curva", gpsKmh: 40, nowMs: 5) == "5 | 00:00:00.005 | MARCA 1 | curva | - | gps 40.0 | -\n")
        #expect(r.mark("otra", gpsKmh: nil, nowMs: 6) == "6 | 00:00:00.006 | MARCA 2 | otra | - | gps - | -\n")
        #expect(r.note("a|b", gpsKmh: 1, nowMs: 7) == "7 | 00:00:00.007 | registro | a/b | - | gps 1.0 | -\n")
    }

    @Test func eightMegabyteCap() {
        let ok = RecorderSession(startMs: 0, utcOffsetSeconds: 0, headerBytes: 8_388_608)
        #expect(ok.note("x", gpsKmh: nil, nowMs: 1) != "" && ok.on)       // exactly 8 MB: still writes
        let full = RecorderSession(startMs: 0, utcOffsetSeconds: 0, headerBytes: 8_388_609)
        #expect(full.note("x", gpsKmh: nil, nowMs: 1) == "")
        #expect(!full.on && full.capReached)
        #expect(full.tx(bytes: [1], gpsKmh: nil, nowMs: 2) == "")
        #expect(full.bytesWritten == 8_388_609)
    }
}
