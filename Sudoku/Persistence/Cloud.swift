import Foundation
import SudokuEngine

/// The few calls the sync needs from iCloud's key-value storage, so tests can stand in for it.
protocol CloudStore: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
}

/// iCloud's key-value storage: at most 1 MB per app, uploaded and fetched whenever the system sees fit.
/// Without an iCloud account it only keeps the values on this device.
final class UbiquitousStore: CloudStore, @unchecked Sendable { // NSUbiquitousKeyValueStore is thread-safe
    static let shared = UbiquitousStore()
    private let store = NSUbiquitousKeyValueStore.default

    func data(forKey key: String) -> Data? { store.data(forKey: key) }
    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }

    /// Merges what other devices wrote while the app was closed, then whatever arrives while it runs.
    func startSyncing(_ local: Store) {
        _ = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { _ in
            local.mergeFromCloud().post()
        }
        store.synchronize()
        local.mergeFromCloud().post()
    }
}

enum CloudKey {
    static let game = "game"
    static let statistics = "statistics"
    static let practice = "practice"
    static let daily = "daily"
    /// Larger values stay on this device: iCloud takes at most 1 MB per app, for all keys together.
    static let maximumSize = 800_000
}

/// The saved game in iCloud. A finished or discarded game is written as nil, so the other devices drop it too.
struct CloudGame: Codable, Sendable {
    let updated: Date
    let game: Game?
}

/// What a merge with iCloud changed on this device.
struct CloudChanges: OptionSet, Sendable {
    let rawValue: Int
    static let game = CloudChanges(rawValue: 1)
    static let progress = CloudChanges(rawValue: 2)

    /// Tells the open screens, on the main thread.
    func post() {
        if contains(.game) { NotificationCenter.default.post(name: .cloudGameDidChange, object: nil) }
        if contains(.progress) { NotificationCenter.default.post(name: .cloudProgressDidChange, object: nil) }
    }
}

extension Notification.Name {
    /// Another device saved, finished or replaced the game; `Store.loadGame()` has its state.
    static let cloudGameDidChange = Notification.Name("SudokuCloudGameDidChange")
    /// Statistics or practice progress from another device were merged in.
    static let cloudProgressDidChange = Notification.Name("SudokuCloudProgressDidChange")
}
