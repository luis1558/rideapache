import Foundation
import RideApacheCore

/// `TripStore` persisted as JSON in Application Support (replaces prefs `trips`).
final class FileTripStore: TripStore, @unchecked Sendable {
    private struct Snapshot: Codable {
        var list: [TripRecord] = []
        var current: TripRecord?
        var best060: Double = 0
        var record: Double = 0
    }

    private let url: URL
    private var loading = true

    var list: [TripRecord] = [] { didSet { save() } }
    var current: TripRecord? { didSet { save() } }
    var best060: Double = 0 { didSet { save() } }
    var record: Double = 0 { didSet { save() } }

    init(fileName: String = "trips.json") {
        let fm = FileManager.default
        let dir = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        url = dir.appendingPathComponent(fileName)
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Snapshot.self, from: data) {
            list = s.list; current = s.current; best060 = s.best060; record = s.record
        }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let s = Snapshot(list: list, current: current, best060: best060, record: record)
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
