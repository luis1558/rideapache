import AudioToolbox
import CoreMotion
import Foundation
import Observation
import RideApacheCore
import UIKit
import UserNotifications

/// Crash detection (CoreMotion), SOS plan, fuel and oil alerts (T6, S7).
@MainActor
@Observable
final class SafetyService: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let crashCategory = "CRASH"
    nonisolated static let imOKAction = "IM_OK"
    static let crashNotificationID = "crash-countdown"
    static let sosNotificationID = "sos-fired"
    static let alertKey = "caida"

    // Observable state
    private(set) var countdownLeft = -1
    private(set) var pendingSos: SosPlan?
    private(set) var contacts = SosContacts()
    private(set) var statusText = ""

    @ObservationIgnored let crash = CrashDetector()
    @ObservationIgnored let fuel: Fuel
    @ObservationIgnored let oil: Oil
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var watchTimer: Timer?
    @ObservationIgnored private var countdownTimer: Timer?
    @ObservationIgnored private var running = false

    // Hooks (wired by AppModel)
    @ObservationIgnored var bikeFresh: () -> Bool = { false }
    @ObservationIgnored var bikeSpeedKmh: () -> Float = { -1 }
    @ObservationIgnored var gpsKmh: () -> Float = { -1 }
    @ObservationIgnored var lastLocation: () -> SosLocation? = { nil }
    @ObservationIgnored var dashAlert: (_ type: Character, _ text: String, _ ms: Int, _ key: String) -> Void = { _, _, _, _ in }
    @ObservationIgnored var dashAlertEnd: (String) -> Void = { _ in }

    var crashEnabled: Bool {
        get { Prefs.suite(PrefsSuite.sos).object(forKey: SosKey.crash) as? Bool ?? SettingsDefaults.sosCrash }
        set { Prefs.suite(PrefsSuite.sos).set(newValue, forKey: SosKey.crash) }
    }
    var callFirst: Bool {
        get { Prefs.suite(PrefsSuite.sos).object(forKey: SosKey.call) as? Bool ?? SettingsDefaults.sosCall }
        set { Prefs.suite(PrefsSuite.sos).set(newValue, forKey: SosKey.call) }
    }

    override init() {
        let f = Prefs.suite(PrefsSuite.fuel)
        var fs = FuelState()
        fs.odo = (f.object(forKey: FuelKey.odo) as? Int64) ?? SettingsDefaults.fuelOdo
        fs.left = f.object(forKey: FuelKey.left) as? Float
        fs.price = f.object(forKey: FuelKey.price) as? Float ?? 0
        fs.tank = f.object(forKey: FuelKey.tank) as? Float
        fs.kml = f.object(forKey: FuelKey.kml) as? Float ?? 0
        fs.prevFull = f.bool(forKey: FuelKey.prevFull)
        fuel = Fuel(state: fs)
        let o = Prefs.suite(PrefsSuite.oil)
        var os = OilState()
        os.last = (o.object(forKey: OilKey.last) as? Int64) ?? SettingsDefaults.oilLast
        os.every = o.object(forKey: OilKey.every) as? Int ?? SettingsDefaults.oilEvery
        oil = Oil(state: os)
        super.init()
        loadContacts()
    }

    // MARK: Persistence

    func loadContacts() {
        let s = Prefs.suite(PrefsSuite.sos)
        var c = SosContacts()
        for i in 0..<SosContacts.max {
            if let p = s.string(forKey: SosKey.phone(i)), !p.isEmpty {
                c.set(i, name: s.string(forKey: SosKey.name(i)), phone: p)
            }
        }
        contacts = c
    }

    func setContact(_ i: Int, name: String?, phone: String) {
        let s = Prefs.suite(PrefsSuite.sos)
        contacts.set(i, name: name, phone: phone)
        s.set(name, forKey: SosKey.name(i)); s.set(phone, forKey: SosKey.phone(i))
    }

    func clearContact(_ i: Int) {
        let s = Prefs.suite(PrefsSuite.sos)
        contacts.clear(i)
        s.removeObject(forKey: SosKey.name(i)); s.removeObject(forKey: SosKey.phone(i))
    }

    func persistFuel() {
        let f = Prefs.suite(PrefsSuite.fuel), s = fuel.state
        f.set(s.odo, forKey: FuelKey.odo)
        f.set(s.left, forKey: FuelKey.left)
        f.set(s.price, forKey: FuelKey.price)
        f.set(s.tank, forKey: FuelKey.tank)
        f.set(s.kml, forKey: FuelKey.kml)
        f.set(s.prevFull, forKey: FuelKey.prevFull)
    }

    func persistOil() {
        let o = Prefs.suite(PrefsSuite.oil)
        o.set(oil.state.last, forKey: OilKey.last)
        o.set(oil.state.every, forKey: OilKey.every)
    }

    // MARK: Lifecycle

    /// Registers the notification category/delegate and starts the accelerometer + 500 ms watch.
    func start() {
        guard !running else { return }
        running = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let action = UNNotificationAction(identifier: Self.imOKAction, title: "Estoy bien", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.crashCategory, actions: [action], intentIdentifiers: [], options: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 1.0 / 50
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let a = data?.acceleration else { return }
                let g = CrashDetector.g(g: Float(a.x), Float(a.y), Float(a.z))
                guard g >= CrashDetector.impactG else { return }
                MainActor.assumeIsolated { self?.onImpact(g) }
            }
        }
        watchTimer = Timer.scheduledTimer(withTimeInterval: Double(CrashDetector.watchIntervalMs) / 1000, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watch() }
        }
    }

    func stop() {
        motion.stopAccelerometerUpdates()
        watchTimer?.invalidate(); watchTimer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
        running = false
    }

    // MARK: Crash

    private func onImpact(_ g: Float) {
        handle(crash.onImpact(g: g, nowMs: Prefs.nowMs(), enabled: crashEnabled, contactCount: contacts.count))
    }

    private func watch() {
        let speed = CrashDetector.speed(bikeFresh: bikeFresh(), bikeSpeedKmh: bikeSpeedKmh(), gpsKmh: gpsKmh())
        handle(crash.watchTick(nowMs: Prefs.nowMs(), speedKmh: speed))
    }

    /// Test button ("probar caída"): starts the countdown directly.
    func beginCrashCountdown() { handle(crash.begin()) }

    /// "Estoy bien".
    func cancelCrash() { handle(crash.cancel()) }

    private func handle(_ events: [CrashEvent]) {
        for e in events {
            switch e {
            case .impactDetected(let g):
                statusText = String(format: "Impacto %.1f g", g)
            case .falseAlarm:
                statusText = "Falsa alarma"
            case .countdownStarted:
                countdownTimer?.invalidate()
                countdownTimer = Timer.scheduledTimer(withTimeInterval: Double(CrashDetector.tickIntervalMs) / 1000, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.handle(self?.crash.countdownTick() ?? []) }
                }
                postCrashNotification(left: CrashDetector.countdownSeconds)
                handle(crash.countdownTick())
            case .countdown(let left, let text, let ms, let vibrate, let notify):
                countdownLeft = left
                dashAlert("C", text, ms, Self.alertKey)
                _ = vibrate  // iOS has no duration control: single system vibration.
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                if notify { postCrashNotification(left: left) }
            case .fireSos:
                countdownTimer?.invalidate(); countdownTimer = nil
                countdownLeft = -1
                removeNotification(Self.crashNotificationID)
                fireSos(fall: true)
            case .cancelled(let wasActive):
                countdownTimer?.invalidate(); countdownTimer = nil
                countdownLeft = -1
                if wasActive {
                    dashAlertEnd(Self.alertKey)
                    removeNotification(Self.crashNotificationID)
                }
            }
        }
    }

    private func postCrashNotification(left: Int) {
        let c = UNMutableNotificationContent()
        c.title = "¿Te caíste?"
        c.body = "SOS en \(left) s. Tocá \"Estoy bien\" para cancelar."
        c.categoryIdentifier = Self.crashCategory
        c.sound = .defaultCritical
        c.interruptionLevel = .timeSensitive
        let req = UNNotificationRequest(identifier: Self.crashNotificationID, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func removeNotification(_ id: String) {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.actionIdentifier
        if id == Self.imOKAction {
            await MainActor.run { self.cancelCrash() }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // MARK: SOS

    /// SOS button / countdown end: builds the plan; the UI presents `MessageComposeView` for `pendingSos`
    /// and then calls `completeSos()`.
    func fireSos(fall: Bool) {
        let plan = Sos.plan(contacts: contacts, callFirst: callFirst, rider: Prefs.rider,
                            location: lastLocation(), fall: fall, nowMs: Prefs.nowMs())
        dashAlert("C", plan.dashAlertText, plan.dashAlertMs, "sos")
        pendingSos = plan
        // The app may be in the background (crash): tell the user to open it to send.
        let c = UNMutableNotificationContent()
        c.title = "SOS listo para enviar"
        c.body = "Abrí Ride Apache y confirmá el mensaje a tus contactos."
        c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.sosNotificationID, content: c, trigger: nil))
    }

    /// Called after the compose sheet closes (sent, cancelled or unavailable): dials the first contact if set.
    func completeSos() {
        guard let plan = pendingSos else { return }
        pendingSos = nil
        removeNotification(Self.sosNotificationID)
        if let phone = plan.callPhone, let url = URL(string: Sos.telURL(phone)) {
            UIApplication.shared.open(url)   // iOS asks the user to confirm the call.
        }
    }

    // MARK: Fuel / Oil (on every bike odometer event)

    func onOdometer(_ odo3: Int) {
        let now = Prefs.nowMs()
        if let a = oil.check(odo3: Int64(odo3), nowMs: now) { dashAlert("C", a.dashText, a.alertMs, "aceite") }
        if let a = fuel.check(odo3: Int64(odo3)) { dashAlert("C", a.dashText, a.alertMs, "gasolina") }
    }
}
