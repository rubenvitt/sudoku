import XCTest
import SudokuEngine
@testable import Sudoku

/// iCloud's key-value storage in memory, shared by two stores that play two devices.
private final class MemoryCloud: CloudStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func data(forKey key: String) -> Data? { lock.withLock { values[key] } }
    func set(_ data: Data, forKey key: String) { lock.withLock { values[key] = data } }

    func game() -> CloudGame? { data(forKey: CloudKey.game).flatMap { try? JSONDecoder().decode(CloudGame.self, from: $0) } }
}

final class CloudSyncTests: XCTestCase {
    private var dirs: [URL] = []
    private let cloud = MemoryCloud()

    override func tearDown() {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
    }

    /// A store on its own device; with `online` false it doesn't reach iCloud, as if offline.
    private func device(_ name: String, online: Bool = true) -> Store {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        dirs.append(dir)
        return Store(directory: dir, cloud: online ? cloud : nil)
    }

    private func sameDevice(_ store: Store) -> Store { Store(directory: store.directory, cloud: cloud) }

    private let earlier = Date(timeIntervalSince1970: 1_700_000_000)
    private var later: Date { earlier.addingTimeInterval(60) }

    func testTheSavedGameMovesToTheOtherDeviceWithoutHandwritingOrUndo() throws {
        let phone = device("phone"), pad = device("pad")
        var game = Game(puzzle: StoreTests.puzzle)
        game.setDigit(4, at: 2)
        game.elapsed = 90
        let ink = try XCTUnwrap(Ink(digit: 4, strokes: [[.zero, CGPoint(x: 10, y: 10)]], in: CGRect(x: 0, y: 0, width: 20, height: 20)))
        try phone.save(game, ink: [2: ink])

        XCTAssertEqual(pad.mergeFromCloud(), .game)
        let arrived = try XCTUnwrap(pad.loadGame())
        XCTAssertEqual(arrived.entries, game.entries)
        XCTAssertEqual(arrived.elapsed, 90)
        XCTAssertFalse(arrived.canUndo)
        XCTAssertEqual(pad.loadInk(), [:])
        XCTAssertEqual(phone.loadGame()?.canUndo, true, "the device that played keeps its undo")
        XCTAssertEqual(pad.mergeFromCloud(), [], "nothing new the second time")
    }

    /// Solved on the phone, the day shows as solved on the iPad; solved on both offline, both keep the faster solve.
    func testDailyResultsMoveAndAgree() throws {
        let phone = device("phone")
        var game = Game(puzzle: StoreTests.puzzle.on(day: "2027-01-11"))
        game.elapsed = 300
        try phone.recordDaily(game)
        let pad = device("pad")
        XCTAssertEqual(pad.mergeFromCloud(), .progress)
        XCTAssertEqual(pad.loadDailyResults()["2027-01-11"]?.elapsed, 300)

        let offline = device("offline", online: false)
        game.elapsed = 200
        try offline.recordDaily(game)
        let back = sameDevice(offline)
        XCTAssertEqual(back.mergeFromCloud(), [], "the faster solve stays and goes up")
        XCTAssertEqual(back.loadDailyResults()["2027-01-11"]?.elapsed, 200)
        XCTAssertEqual(phone.mergeFromCloud(), .progress)
        XCTAssertEqual(phone.loadDailyResults()["2027-01-11"]?.elapsed, 200)
        XCTAssertEqual(phone.mergeFromCloud(), [], "nothing new the second time")
    }

    func testANewerGameOnThisDeviceWinsAndGoesUp() throws {
        let phone = device("phone")
        try phone.save(Game(puzzle: StoreTests.puzzle), at: earlier)
        var mine = Game(puzzle: StoreTests.puzzle)
        mine.setDigit(4, at: 2)
        let pad = device("pad", online: false)
        try pad.save(mine, at: later)

        XCTAssertEqual(sameDevice(pad).mergeFromCloud(), [])
        XCTAssertEqual(pad.loadGame()?.entries, mine.entries)
        XCTAssertEqual(cloud.game()?.game?.entries, mine.entries)
        XCTAssertEqual(cloud.game()?.updated, later)
    }

    func testAGameFinishedOnOneDeviceLeavesTheOther() throws {
        let phone = device("phone"), pad = device("pad")
        try phone.save(Game(puzzle: StoreTests.puzzle), at: earlier)
        pad.mergeFromCloud()
        XCTAssertNotNil(pad.loadGame())
        try phone.deleteGame(at: later)
        XCTAssertEqual(pad.mergeFromCloud(), .game)
        XCTAssertNil(pad.loadGame())
    }

    func testAGameFromBeforeTheUpdateCountsByItsFileDate() throws {
        let pad = device("pad", online: false)
        try pad.save(Game(puzzle: StoreTests.puzzle))
        try FileManager.default.removeItem(at: pad.directory.appendingPathComponent("game-updated.json"))
        XCTAssertNotNil(pad.gameUpdated)
        try device("phone").save(Game(puzzle: StoreTests.puzzle), at: earlier) // older than the file
        XCTAssertEqual(sameDevice(pad).mergeFromCloud(), [], "the pad's own game stays")
        XCTAssertNotNil(cloud.game()?.updated)
        XCTAssertGreaterThan(try XCTUnwrap(cloud.game()?.updated), earlier)
    }

    func testStatisticsOfBothDevicesAddUp() throws {
        let phone = device("phone"), pad = device("pad")
        phone.updateStatistics { $0.recordStart(StoreTests.puzzle) }
        var solved = Game(puzzle: StoreTests.puzzle)
        solved.elapsed = 300
        phone.updateStatistics { $0.recordSolve(solved) }
        // The pad writes before it heard of the phone's games, so iCloud holds only the pad's start for a moment.
        pad.updateStatistics { $0.recordStart(StoreTests.puzzle) }

        XCTAssertEqual(phone.mergeFromCloud(), .progress)
        XCTAssertEqual(pad.mergeFromCloud(), .progress)
        for store in [phone, pad] {
            XCTAssertEqual(store.loadStatistics().summary().started, 2)
            XCTAssertEqual(store.loadStatistics().summary().solved, 1)
            XCTAssertEqual(store.loadStatistics().summary().best, 300)
        }
        XCTAssertEqual(phone.mergeFromCloud(), [])
        XCTAssertEqual(pad.mergeFromCloud(), [])
    }

    func testAResetReachesTheOtherDeviceAndLaterGamesCountAgain() throws {
        let phone = device("phone"), pad = device("pad")
        phone.updateStatistics { $0.recordStart(StoreTests.puzzle, on: earlier) }
        pad.mergeFromCloud()
        XCTAssertFalse(pad.loadStatistics().isEmpty)

        _ = try phone.resetStatistics(at: later)
        pad.mergeFromCloud()
        XCTAssertTrue(pad.loadStatistics().isEmpty)

        pad.updateStatistics { $0.recordStart(StoreTests.puzzle, on: later.addingTimeInterval(60)) }
        phone.mergeFromCloud()
        XCTAssertEqual(phone.loadStatistics().summary().started, 1)
    }

    /// Up to 1.4 the file only counted starts; they become starts that keep their ids once loaded.
    func testOldStatisticsKeepTheirStartsAndMergeOnce() throws {
        let pad = device("pad")
        let old = #"{"started":{"\#(Variant.classic.id)/easy":2},"solves":[]}"#
        try old.write(to: pad.directory.appendingPathComponent("statistics.json"), atomically: true, encoding: .utf8)
        let first = pad.loadStatistics()
        XCTAssertEqual(first.summary(variant: Variant.classic.id, difficulty: .easy).started, 2)
        XCTAssertEqual(pad.loadStatistics(), first, "made up once, then read back the same")

        let phone = device("phone")
        phone.mergeFromCloud()
        phone.mergeFromCloud()
        pad.mergeFromCloud()
        XCTAssertEqual(phone.loadStatistics().summary().started, 2)
        XCTAssertEqual(pad.loadStatistics().summary().started, 2)
    }

    func testPracticeKeepsTheHigherCountPerTechnique() throws {
        let phone = device("phone", online: false), pad = device("pad")
        try phone.savePractice(["xWing": 1, "swordfish": 3])
        try pad.savePractice(["xWing": 2])
        XCTAssertEqual(sameDevice(phone).mergeFromCloud(), .progress)
        pad.mergeFromCloud()
        XCTAssertEqual(phone.loadPractice(), ["xWing": 2, "swordfish": 3])
        XCTAssertEqual(pad.loadPractice(), ["xWing": 2, "swordfish": 3])
    }

    func testWithoutCloudNothingIsMerged() throws {
        let store = device("alone", online: false)
        try store.save(Game(puzzle: StoreTests.puzzle))
        XCTAssertEqual(store.mergeFromCloud(), [])
        XCTAssertNil(cloud.game())
    }
}
