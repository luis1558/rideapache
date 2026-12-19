import CoreBluetooth
import Foundation
import Observation
import RideApacheCore
import UIKit

enum BikeState: Equatable {
    case off, idle, scanning, connecting, discovering, ready
}

struct DiscoveredBike: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
}

/// BLE link to the dashboard (port of BikeService + BikeService$3/$4 for iOS, S6/S7).
/// Pure policy lives in RideApacheCore (DashSession, WriteQueue, NavController, BikeData).
@MainActor
@Observable
final class BikeBLE: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    // MARK: UUIDs (BikeService.SVC / WR / WR_ALT / TVSM_SVC / TVSM_WR)
    static let classicService = CBUUID(string: "00005500-d102-11e1-9b23-000240198212")
    static let classicWrite = CBUUID(string: "00005502-d102-11e1-9b23-000240198212")
    static let classicWriteAlt = CBUUID(string: "00005503-d102-11e1-9b23-000240198212")
    static let classicInfo = CBUUID(string: "00005504-d102-11e1-9b23-000240198212")
    static let tvsmService = CBUUID(string: "5456534d-5647-5341-5342-454e544f5251")
    static let tvsmWrite = CBUUID(string: "00005352-0000-1000-8000-00805f9b34fb")
    static let restoreID = "cr.rideapache.central"

    static let connectTimeoutMs = 15_000
    static let retryMs = 3_000
    static let logLimit = 150

    // MARK: Observable state
    private(set) var state: BikeState = .idle
    private(set) var statusText = "Desconectado"
    private(set) var logLines: [String] = []
    private(set) var discovered: [DiscoveredBike] = []
    private(set) var data = BikeData()
    private(set) var isTFT = false
    var isReady: Bool { state == .ready }
    var savedName: String? { Prefs.cfg.string(forKey: CfgKey.name) }
    var savedID: String? { Prefs.cfg.string(forKey: CfgKey.mac) }

    // MARK: Hooks (wired by AppModel)
    @ObservationIgnored var tripDistM: () -> Double = { 0 }
    @ObservationIgnored var gpsOn: () -> Bool = { false }
    @ObservationIgnored var onBikeEvents: ([BikeData.Event]) -> Void = { _ in }
    @ObservationIgnored var onReadyChanged: (Bool) -> Void = { _ in }

    // MARK: Core logic
    @ObservationIgnored var navController = NavController()
    @ObservationIgnored private var queue = WriteQueue()
    @ObservationIgnored private var session = DashSession(proto: .apacheClassic)

    // MARK: CoreBluetooth
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var found: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var writeChar: CBCharacteristic?
    @ObservationIgnored private var infoChar: CBCharacteristic?
    @ObservationIgnored private var pendingServices = 0
    @ObservationIgnored private var pendingSubs: [CBCharacteristic] = []
    @ObservationIgnored private var awaitingInfo = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var restored = false
    @ObservationIgnored private var rxCount = 0

    // MARK: Timers
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var writeTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var pumpTask: Task<Void, Never>?
    @ObservationIgnored private var infoTask: Task<Void, Never>?
    @ObservationIgnored private var awaitingWriteResponse = false
    @ObservationIgnored private var pausing = false

    // MARK: Dash alert (BikeService.alert)
    @ObservationIgnored private var alertType: Character = "C"
    @ObservationIgnored private var alertKey = ""
    @ObservationIgnored private var alertText = ""
    @ObservationIgnored private var alertUntil: Double = 0

    @ObservationIgnored private let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    override init() {
        super.init()
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    // MARK: Public API

    /// Creates the central manager (must happen at launch for state restoration).
    func activate() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionRestoreIdentifierKey: Self.restoreID,
            CBCentralManagerOptionShowPowerAlertKey: true,
        ])
    }

    /// "Conectar": reconnect to the saved bike, or scan if none is saved.
    func connect() {
        activate()
        running = true
        startTick()
        if central?.state == .poweredOn { attempt() }
    }

    /// "Desconectar".
    func disconnect() {
        running = false
        cancelTimers()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        resetLink()
        state = central?.state == .poweredOn ? .idle : .off
        statusText = "Desconectado"
        tickTimer?.invalidate(); tickTimer = nil
    }

    /// Forgets the saved bike.
    func forget() {
        disconnect()
        Prefs.cfg.removeObject(forKey: CfgKey.mac)
        Prefs.cfg.removeObject(forKey: CfgKey.name)
        peripheral = nil
    }

    /// Chooses a scanned bike: stores its identifier (prefs `mac`) and name, then connects.
    func pair(_ bike: DiscoveredBike) {
        guard let p = found[bike.id] else { return }
        Prefs.cfg.set(bike.id.uuidString, forKey: CfgKey.mac)
        Prefs.cfg.set(bike.name, forKey: CfgKey.name)
        running = true
        startTick()
        connect(to: p)
    }

    /// BikeService.alert: text is cleaned like Android; empty text is ignored.
    func alert(type: Character = "C", text: String, durationMs: Int, key: String = "") {
        let t = DashText.alertText(text)
        guard !t.isEmpty else { return }
        if t != alertText {
            log("Aviso: \(t)")
            if key != "prueba" { Prefs.bump(StatsKey.avisos) }
        }
        alertType = type; alertKey = key; alertText = t
        alertUntil = Prefs.nowMs() + Double(durationMs)
    }

    /// BikeService.alertEnd.
    func alertEnd(key: String) {
        guard key == alertKey else { return }
        alertUntil = 0
        log("Fin del aviso")
    }

    /// BikeService.onNav from an in-app source.
    func pushNav(_ n: Nav) {
        let isNew = navController.countsAsNewRoute(n)
        if navController.onNav(n, nowMs: Prefs.nowMs(), tripDistM: tripDistM()) && isNew {
            Prefs.bump(StatsKey.rutas)
        }
    }

    func endNav(source: String) { navController.onNavEnd(source: source) }
    func closeRoute() { navController.closeRoute(nowMs: Prefs.nowMs()) }

    // MARK: Log / status

    func log(_ s: String) {
        logLines.append("\(timeFormat.string(from: Date()))  \(s)")
        if logLines.count > Self.logLimit { logLines.removeFirst(logLines.count - Self.logLimit) }
    }

    private func setStatus(_ s: String) { statusText = s; log(s) }

    // MARK: Connection management

    private func after(_ ms: Int, _ body: @escaping @MainActor @Sendable () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ms))
            if !Task.isCancelled { body() }
        }
    }

    private func cancelTimers() {
        connectTask?.cancel(); connectTask = nil
        retryTask?.cancel(); retryTask = nil
        writeTimeoutTask?.cancel(); writeTimeoutTask = nil
        pumpTask?.cancel(); pumpTask = nil
        infoTask?.cancel(); infoTask = nil
    }

    private func attempt() {
        guard running, let central, central.state == .poweredOn else { return }
        guard state == .idle || state == .scanning || state == .off else { return }
        if let idStr = savedID, let uuid = UUID(uuidString: idStr) {
            if let p = central.retrievePeripherals(withIdentifiers: [uuid]).first {
                connect(to: p); return
            }
            if let p = central.retrieveConnectedPeripherals(withServices: [Self.classicService, Self.tvsmService])
                .first(where: { $0.identifier == uuid }) {
                connect(to: p); return
            }
        }
        startScan()
    }

    private func startScan() {
        guard let central else { return }
        state = .scanning
        statusText = savedID == nil ? "Buscando motos…" : "Buscando la moto…"
        log(statusText)
        central.scanForPeripherals(withServices: [Self.classicService, Self.tvsmService],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func connect(to p: CBPeripheral) {
        guard let central else { return }
        central.stopScan()
        retryTask?.cancel()
        peripheral = p
        p.delegate = self
        state = .connecting
        setStatus("Conectando a \(p.name ?? savedName ?? "la moto")…")
        central.connect(p, options: nil)
        connectTask?.cancel()
        connectTask = after(Self.connectTimeoutMs) { [weak self] in
            guard let self, self.state == .connecting || self.state == .discovering else { return }
            self.log("Tiempo de conexión agotado")
            if let p = self.peripheral { self.central?.cancelPeripheralConnection(p) }
            self.linkLost()
        }
    }

    private func resetLink() {
        let was = state == .ready
        queue.reset()
        awaitingWriteResponse = false
        pausing = false
        writeChar = nil; infoChar = nil
        pendingSubs = []; pendingServices = 0; awaitingInfo = false
        if was { onReadyChanged(false) }
    }

    private func linkLost() {
        cancelTimers()
        resetLink()
        state = .idle
        guard running else { return }
        statusText = "Desconectado; reintentando…"
        retryTask = after(Self.retryMs) { [weak self] in self?.attempt() }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if state == .off { state = .idle; statusText = "Desconectado" }
            if restored, let p = peripheral, p.state == .connected {
                restored = false
                state = .discovering
                setStatus("Conexión restaurada")
                p.discoverServices(nil)
            } else if running {
                attempt()
            }
        case .poweredOff:
            state = .off; statusText = "Bluetooth apagado"; log(statusText)
            resetLink()
        case .unauthorized:
            state = .off; statusText = "Sin permiso de Bluetooth"; log(statusText)
        case .unsupported:
            state = .off; statusText = "Bluetooth no disponible"; log(statusText)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first else { return }
        peripheral = p
        p.delegate = self
        running = true
        restored = true
        startTick()
        log("Restaurando conexión con \(p.name ?? "la moto")")
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "Moto"
        found[p.identifier] = p
        let bike = DiscoveredBike(id: p.identifier, name: name, rssi: RSSI.intValue)
        if let i = discovered.firstIndex(where: { $0.id == bike.id }) { discovered[i] = bike } else { discovered.append(bike) }
        if let saved = savedID, saved == p.identifier.uuidString, running, state == .scanning {
            connect(to: p)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peripheral else { return }
        connectTask?.cancel(); connectTask = nil
        state = .discovering
        setStatus("Conectado; buscando servicios…")
        // Keep the 15 s budget for discovery + subscriptions.
        connectTask = after(Self.connectTimeoutMs) { [weak self] in
            guard let self, self.state == .discovering else { return }
            self.log("Tiempo de descubrimiento agotado")
            if let p = self.peripheral { self.central?.cancelPeripheralConnection(p) }
            self.linkLost()
        }
        p.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        log("No se pudo conectar: \(error?.localizedDescription ?? "?")")
        linkLost()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peripheral else { return }
        log("Desconectado\(error.map { ": \($0.localizedDescription)" } ?? "")")
        linkLost()
    }

    // MARK: CBPeripheralDelegate - discovery

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peripheral else { return }
        if let error { log("Error de servicios: \(error.localizedDescription)"); return }
        let services = p.services ?? []
        log("Servicios de la moto:" + services.map { "\n   \($0.uuid.uuidString)" }.joined())
        pendingServices = services.count
        if services.isEmpty { setup(p) }
        for s in services { p.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === peripheral else { return }
        pendingServices -= 1
        if pendingServices <= 0 { setup(p) }
    }

    /// BikeService$3.onServicesDiscovered: pick write characteristic and protocol, then subscribe.
    private func setup(_ p: CBPeripheral) {
        let services = p.services ?? []
        let alt = Prefs.ch5503
        writeChar = nil; infoChar = nil
        isTFT = false
        if let svc = services.first(where: { $0.uuid == Self.classicService }) {
            let chars = svc.characteristics ?? []
            writeChar = chars.first { $0.uuid == (alt ? Self.classicWriteAlt : Self.classicWrite) }
            infoChar = chars.first { $0.uuid == Self.classicInfo }
            session = DashSession(proto: .apacheClassic)
        } else if let svc = services.first(where: { $0.uuid == Self.tvsmService }) {
            let chars = svc.characteristics ?? []
            writeChar = chars.first { $0.uuid == Self.tvsmWrite }
                ?? chars.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
            if writeChar != nil {
                let proto = DashProtocol.tft(forModel: Prefs.model)
                session = DashSession(proto: proto)
                isTFT = true
                switch proto {
                case .raider: log("Tablero de la Raider 125 detectado (TVSM). Modo de prueba, tramas sin XOR")
                case .tft160: log("Tablero nuevo de la RTR 160 4V detectado (TVSM). Formato Apache, clave \(String(session.xorKey, radix: 16))")
                default: log("Tablero TFT detectado (RTR 310 / RR 310). Modo de prueba, formato \(Array("ABCD")[min(3, max(0, Prefs.tftVar))])")
                }
            }
        }
        if alt && writeChar != nil { log("Usando canal alterno 5503") }
        guard writeChar != nil else {
            if services.contains(where: { $0.uuid.uuidString.lowercased().hasPrefix("00005351") }) {
                setStatus("Esta moto usa el protocolo SmartXonnect nuevo (5351). Mandame captura de este registro para adaptarlo.")
            } else {
                setStatus("La moto no tiene el servicio esperado. Mandame captura de este registro.")
            }
            return
        }
        pendingSubs = services.flatMap { $0.characteristics ?? [] }
            .filter { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
        subscribeNext(p)
    }

    private func subscribeNext(_ p: CBPeripheral) {
        if pendingSubs.isEmpty {
            if let info = infoChar, info.properties.contains(.read) {
                awaitingInfo = true
                p.readValue(for: info)
                infoTask = after(2000) { [weak self] in
                    guard let self, self.awaitingInfo else { return }
                    self.awaitingInfo = false
                    self.becomeReady()
                }
            } else {
                becomeReady()
            }
            return
        }
        p.setNotifyValue(true, for: pendingSubs.removeFirst())
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        guard p === peripheral, state == .discovering else { return }
        if let error { log("Error al suscribir \(Self.shortID(ch.uuid)): \(error.localizedDescription)") }
        else { log("Suscrito a \(Self.shortID(ch.uuid))") }
        subscribeNext(p)
    }

    private func becomeReady() {
        connectTask?.cancel(); connectTask = nil
        state = .ready
        rxCount = 0
        navController = NavController()
        let name = peripheral?.name ?? savedName ?? "la moto"
        setStatus("Conectado a \(name)")
        Prefs.bump(StatsKey.conex)
        if let p = peripheral, savedID == nil {
            Prefs.cfg.set(p.identifier.uuidString, forKey: CfgKey.mac)
            Prefs.cfg.set(name, forKey: CfgKey.name)
        }
        handshake()
        onReadyChanged(true)
    }

    // MARK: Handshake

    private func handshake() {
        let now = Prefs.nowMs()
        if !isTFT {
            let items = DashSession.classicHandshake(status: Frames.status(net: 2, sig: 3), clock: clockFrame(),
                                                     riderDash: NavParser.dash(Prefs.rider, 15))
            for i in items { queue.enqueue(i) }
        } else {
            let item = session.tftHandshake(nowMs: now, keepFrame: keepFrame())
            queue.enqueue(item)
        }
        pump()
    }

    // MARK: Frames helpers

    private func clockFields(_ date: Date = Date()) -> ClockFields {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .day, .month, .year], from: date)
        return ClockFields(hour24: c.hour ?? 0, minute: c.minute ?? 0, second: c.second ?? 0,
                           day: c.day ?? 1, month: c.month ?? 1, year: c.year ?? 2000)
    }

    private func clockFrame() -> [UInt8] {
        let c = clockFields()
        return Frames.clock(hour24: c.hour24, minute: c.minute, use24h: Prefs.h24)
    }

    private func batteryPercent() -> Int? {
        let l = UIDevice.current.batteryLevel
        return l < 0 ? nil : Int((l * 100).rounded())
    }

    /// sigLevel is -1 on iOS (no radio signal API); the status frame uses constants net 2 / sig 3.
    private func keepFrame() -> [UInt8] {
        if session.proto == .raider {
            return Frames.keepRaider(clock: clockFields(), batteryPercent: batteryPercent(), sigLevel: -1)
        }
        return Frames.keep310(is160: session.proto == .tft160, clock: clockFields(), batteryPercent: batteryPercent(),
                              sigLevel: -1, keepXor: session.keepXor, xorKey: session.xorKey)
    }

    // MARK: Write queue

    private func enqueue(_ item: WriteItem) {
        queue.enqueue(item)
        pump()
    }

    private func pump() {
        guard state == .ready, !pausing, let p = peripheral, p.state == .connected, let ch = writeChar,
              let next = queue.items.first else { return }
        let supportsWrite = ch.properties.contains(.write)
        let supportsNoResp = ch.properties.contains(.writeWithoutResponse)
        let kind = WriteQueue.kind(supportsWrite: supportsWrite, supportsWriteNoResponse: supportsNoResp,
                                   wantsResponse: next.withResponse)
        // Without response: wait for peripheralIsReady(toSendWriteWithoutResponse:).
        if kind == .withoutResponse && !p.canSendWriteWithoutResponse { return }
        guard let item = queue.pump(ready: true) else { return }
        if kind == .withResponse {
            awaitingWriteResponse = true
            p.writeValue(Data(item.bytes), for: ch, type: .withResponse)
            writeTimeoutTask?.cancel()
            writeTimeoutTask = after(WriteQueue.writeTimeoutMs) { [weak self] in
                guard let self, self.awaitingWriteResponse else { return }
                self.awaitingWriteResponse = false
                self.finishWrite()
            }
        } else {
            p.writeValue(Data(item.bytes), for: ch, type: .withoutResponse)
            finishWrite()
        }
    }

    private func finishWrite() {
        writeTimeoutTask?.cancel(); writeTimeoutTask = nil
        let delay = queue.didFinishWrite()
        if delay > 0 {
            pausing = true
            pumpTask?.cancel()
            pumpTask = after(delay) { [weak self] in
                self?.pausing = false
                self?.pump()
            }
        } else {
            pump()
        }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        guard p === peripheral, awaitingWriteResponse else { return }
        awaitingWriteResponse = false
        if let e = error as? CBATTError {
            log("Error al escribir: \(e.code.rawValue)" + ([5, 8, 15].contains(e.code.rawValue) ? " (pide emparejar)" : ""))
        } else if let error {
            log("Error al escribir: \(error.localizedDescription)")
        }
        finishWrite()
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
        if p === peripheral { pump() }
    }

    // MARK: Notifications

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard p === peripheral else { return }
        let bytes = [UInt8](ch.value ?? Data())
        let short = Self.shortID(ch.uuid)
        if awaitingInfo, ch.uuid == Self.classicInfo {
            awaitingInfo = false
            infoTask?.cancel()
            log("Info 5504: \(Self.show(bytes))")
            becomeReady()
            return
        }
        guard error == nil, state == .ready else { return }
        let now = Prefs.nowMs()
        let events = data.rx(characteristic: short, bytes: bytes, nowMs: now)
        rxCount += 1
        if isTFT {
            if let key = session.didReceive(bytes, nowMs: now) { log("Clave XOR detectada: \(key)") }
            if rxCount <= 40 { log("TFT → \(Self.show(bytes))") }
        } else if rxCount <= 60 {
            log("Moto → \(short): \(Self.show(bytes))")
        }
        if !events.isEmpty { onBikeEvents(events) }
    }

    // MARK: 400 ms tick

    private func startTick() {
        guard tickTimer == nil else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: Double(DashSession.tickMs) / 1000, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard state == .ready else { return }
        let now = Prefs.nowMs()
        let nav = navController.activeNav(nowMs: now, gpsOn: gpsOn(), tripDistM: tripDistM())
        // Both dashes: nothing is sent while 4+ items are queued.
        if queue.isBacklogged { return }
        if isTFT { tickTFT(now, nav) } else { tickClassic(now, nav) }
    }

    /// BikeService$4 for the classic dash: alert > nav > idle, then the clock.
    private func tickClassic(_ now: Double, _ nav: Nav?) {
        let alert = alertText.isEmpty ? nil : (type: alertType, text: alertText, until: alertUntil)
        switch session.classicTick(nowMs: now, queued: queue.count, alert: alert, hasNav: nav != nil) {
        case .skipBacklog:
            return
        case .alert(let type, let text):
            enqueue(WriteItem(Frames.alertFrame(type: type, text: text)))
        case .nav:
            if let nav {
                switch navController.sendNav(nav, nowMs: now, gpsOn: gpsOn(), tripDistM: tripDistM()) {
                case .skip(let warn):
                    if warn { log("Ruta sin distancia ni flecha; no envío nada") }
                case .frames(let items):
                    for i in items { queue.enqueue(i) }
                    pump()
                }
            }
        case .idle(let sendStatus):
            queue.enqueue(WriteItem(Frames.idle))
            if sendStatus { queue.enqueue(WriteItem(Frames.status(net: 2, sig: 3), pauseAfterMs: 100)) }
            pump()
        }
        let minute = Calendar.current.component(.minute, from: Date())
        if session.clockDue(nowMs: now, minute: minute) {
            let c = clockFrame()
            enqueue(WriteItem(c, pauseAfterMs: 100))
        }
    }

    /// BikeService.tick310: key hunt, keep-alive every 2 s, nav every 1 s.
    private func tickTFT(_ now: Double, _ nav: Nav?) {
        switch session.huntKey(nowMs: now) {
        case .none: break
        case .toggledKeepXor(let on):
            log("El tablero no manda datos todavía; pruebo el aviso de estado \(on ? "con XOR" : "sin XOR")")
        case .switchedKey(let k):
            log("El tablero no responde todavía; pruebo la clave \(String(k, radix: 16))")
        }
        if session.keepDue(nowMs: now) {
            queue.enqueue(WriteItem(keepFrame(), withResponse: true))
        }
        if let nav, session.navDue(nowMs: now) {
            let items = navController.tftFrames(for: nav, proto: session.proto, tftVariant: Prefs.tftVar,
                                                xorKey: session.xorKey, tripDistM: tripDistM())
            for i in items { queue.enqueue(i) }
        }
        pump()
    }

    // MARK: Helpers

    /// Short UUID ("5501") as used by BikeData.rx / DataRecorder.
    nonisolated static func shortID(_ uuid: CBUUID) -> String {
        let d = [UInt8](uuid.data)
        if d.count == 2 { return String(format: "%02x%02x", d[0], d[1]) }
        if d.count >= 4 { return String(format: "%02x%02x", d[2], d[3]) }
        return uuid.uuidString.lowercased()
    }

    nonisolated static func show(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
}
