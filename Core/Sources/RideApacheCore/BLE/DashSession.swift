import Foundation

/// Pure policy of the 400 ms tick (BikeService$4 for the classic dash, tick310 for TFT)
/// and of the TFT handshake / key hunting.
public struct DashSession: Sendable {
    public var proto: DashProtocol
    public var xorKey: Int
    public var keyFixed: Bool
    public var keepXor = true
    public var keepSwitchAt: Double = 0
    public var rx310At: Double = 0
    public var lastKeep: Double = 0
    public var lastNav310: Double = 0
    public var lastStatus: Double = 0
    public var lastClock: Double = 0
    public var lastMinute = -1

    public static let tickMs = 400
    public static let keepIntervalMs = 2000.0
    public static let navIntervalMs = 1000.0
    public static let keySwitchMs = 6000.0
    public static let statusIdleMs = 10_000.0
    public static let clockResendMs = 60_000.0

    /// `proto` is the TFT flavour (or `.apacheClassic`).
    public init(proto: DashProtocol) {
        self.proto = proto
        self.xorKey = proto.initialXorKey
        self.keyFixed = proto.keyFixedAtStart
    }

    public var isTFT: Bool { proto != .apacheClassic }

    // MARK: Handshakes

    /// Classic handshake (BikeService.handshake, `!tft`). `statusFrame`/`clock` are the
    /// current frames; `riderDash` is `NavParser.dash(rider, 15)`.
    public static func classicHandshake(status: [UInt8], clock: [UInt8], riderDash: String) -> [WriteItem] {
        let rider = Frames.riderFrame(riderDash: riderDash)
        return [
            WriteItem(Frames.hex("0100"), withResponse: true, pauseAfterMs: 1000),
            WriteItem(DashText.ascii("VApache RTR$"), pauseAfterMs: 50),
            WriteItem(status, pauseAfterMs: 100),
            WriteItem(Frames.hex("5711"), pauseAfterMs: 50),
            WriteItem(clock, pauseAfterMs: 100),
            WriteItem(rider, pauseAfterMs: 100),
            WriteItem(clock, pauseAfterMs: 100),
            WriteItem(rider, pauseAfterMs: 100),
        ]
    }

    /// TFT handshake: arms the key hunt and sends the first keep-alive with response.
    public mutating func tftHandshake(nowMs: Double, keepFrame: [UInt8]) -> WriteItem {
        keepXor = true
        keepSwitchAt = nowMs + Self.keySwitchMs
        rx310At = 0
        lastKeep = nowMs
        return WriteItem(keepFrame, withResponse: true, pauseAfterMs: 100)
    }

    // MARK: Receiving

    /// Any TFT notification: remember the time and try to detect the XOR key.
    /// Returns the newly detected key, if any.
    public mutating func didReceive(_ rx: [UInt8], nowMs: Double) -> Int? {
        rx310At = nowMs
        guard !keyFixed, let key = TFTCrypto.detectKey(rx, currentKey: xorKey) else { return nil }
        keyFixed = true
        xorKey = key
        return key
    }

    // MARK: TFT tick

    public enum KeepAction: Equatable, Sendable {
        case none
        case toggledKeepXor(Bool)   // 310: "sin XOR"/"con XOR"
        case switchedKey(Int)       // 160: 234 <-> 235
    }

    /// First half of tick310: key hunting while the dash is silent.
    public mutating func huntKey(nowMs: Double) -> KeepAction {
        switch proto {
        case .tft310:
            if rx310At == 0 && nowMs > keepSwitchAt {
                keepXor.toggle(); keepSwitchAt = nowMs + Self.keySwitchMs
                return .toggledKeepXor(keepXor)
            }
        case .tft160:
            if rx310At == 0 && !keyFixed && nowMs > keepSwitchAt {
                xorKey = xorKey == 235 ? 234 : 235; keepSwitchAt = nowMs + Self.keySwitchMs
                return .switchedKey(xorKey)
            }
        default: break
        }
        return .none
    }

    /// Keep-alive due (every 2 s); marks it sent.
    public mutating func keepDue(nowMs: Double) -> Bool {
        guard nowMs - lastKeep > Self.keepIntervalMs else { return false }
        lastKeep = nowMs
        return true
    }

    /// TFT nav is sent at most once per second; marks it sent.
    public mutating func navDue(nowMs: Double) -> Bool {
        guard nowMs - lastNav310 >= Self.navIntervalMs else { return false }
        lastNav310 = nowMs
        return true
    }

    // MARK: Classic tick

    public enum ClassicTick: Equatable, Sendable {
        case skipBacklog                 // 4+ items queued: do nothing
        case alert(type: Character, text: String)
        case nav
        case idle(sendStatus: Bool)      // `4c5b` and, if > 10 s since the last one, a status frame
    }

    /// Priority inside the classic tick: alert, then nav, then idle. Clock is handled by `clockDue`.
    public mutating func classicTick(nowMs: Double, queued: Int, alert: (type: Character, text: String, until: Double)?, hasNav: Bool) -> ClassicTick {
        if queued >= WriteQueue.backlogLimit { return .skipBacklog }
        if let a = alert, !a.text.isEmpty, nowMs < a.until { return .alert(type: a.type, text: a.text) }
        if hasNav { return .nav }
        let sendStatus = nowMs - lastStatus > Self.statusIdleMs
        if sendStatus { lastStatus = nowMs }
        return .idle(sendStatus: sendStatus)
    }

    /// Clock frame due when 60 s passed or the minute changed (classic only).
    public mutating func clockDue(nowMs: Double, minute: Int) -> Bool {
        guard nowMs - lastClock > Self.clockResendMs || minute != lastMinute else { return false }
        lastClock = nowMs; lastMinute = minute
        return true
    }
}
