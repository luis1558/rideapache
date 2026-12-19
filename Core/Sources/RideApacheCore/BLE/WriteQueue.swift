import Foundation

/// One queued write (BikeService$W).
public struct WriteItem: Sendable, Equatable {
    public var bytes: [UInt8]
    public var withResponse: Bool
    public var pauseAfterMs: Int
    public init(_ bytes: [UInt8], withResponse: Bool = false, pauseAfterMs: Int = 0) {
        self.bytes = bytes; self.withResponse = withResponse; self.pauseAfterMs = pauseAfterMs
    }
}

public enum WriteKind: Sendable, Equatable { case withResponse, withoutResponse }

/// Pure model of BikeService.enqueue / pump / next. The CoreBluetooth layer calls
/// `pump` when it may write, and `didFinishWrite` from the write callback / timeout.
public struct WriteQueue: Sendable {
    public private(set) var items: [WriteItem] = []
    public private(set) var busy = false
    private var pauseAfter = 0

    public static let writeTimeoutMs = 300
    public static let retryAfterRefusedMs = 100
    /// The 400 ms tick sends nothing while 4 or more items are queued.
    public static let backlogLimit = 4

    public init() {}

    public var count: Int { items.count }
    public var isBacklogged: Bool { items.count >= Self.backlogLimit }

    public mutating func enqueue(_ item: WriteItem) { items.append(item) }
    public mutating func enqueue(_ bytes: [UInt8], withResponse: Bool = false, pauseAfterMs: Int = 0) {
        items.append(WriteItem(bytes, withResponse: withResponse, pauseAfterMs: pauseAfterMs))
    }

    /// With-response unless the characteristic lacks write-without-response, or the item asks
    /// for a response and the characteristic supports it.
    public static func kind(supportsWrite: Bool, supportsWriteNoResponse: Bool, wantsResponse: Bool) -> WriteKind {
        (!supportsWriteNoResponse || (wantsResponse && supportsWrite)) ? .withResponse : .withoutResponse
    }

    /// Returns the next item to write and marks the queue busy; nil if busy, not ready or empty.
    public mutating func pump(ready: Bool) -> WriteItem? {
        guard !busy, ready, !items.isEmpty else { return nil }
        let item = items.removeFirst()
        busy = true
        pauseAfter = item.pauseAfterMs
        return item
    }

    /// The write was refused synchronously: not busy any more, caller re-pumps after 100 ms.
    public mutating func writeRefused() { busy = false }

    /// Write callback or 300 ms timeout. Returns the delay (ms) before the next pump (0 = now).
    public mutating func didFinishWrite() -> Int {
        busy = false
        let pause = max(0, pauseAfter)
        pauseAfter = 0
        return pause
    }

    /// Disconnect / closeGatt.
    public mutating func reset() { items.removeAll(); busy = false; pauseAfter = 0 }
}
