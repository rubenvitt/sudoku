import XCTest
import SudokuEngine
@testable import Sudoku

@MainActor
final class DailyStockTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testFirstSolveOfADayIsKept() throws {
        let store = Store(directory: dir)
        var game = Game(puzzle: StoreTests.puzzle.on(day: "2027-01-11"))
        game.elapsed = 300
        try store.recordDaily(game)
        game.elapsed = 100
        try store.recordDaily(game) // an old save of the same day, solved once more
        try store.recordDaily(Game(puzzle: StoreTests.puzzle)) // not a daily puzzle
        XCTAssertEqual(store.loadDailyResults(), ["2027-01-11": DailyResult(elapsed: 300, hints: 0)])
    }

    func testFixedPuzzleStandsInForToday() async {
        let stock = DailyStock(store: Store(directory: dir), fixed: StoreTests.puzzle)
        let puzzle = await stock.take()
        XCTAssertEqual(puzzle.givens, StoreTests.puzzle.givens)
        XCTAssertEqual(puzzle.day, Daily.day(of: .now))
    }

    func testCachedPuzzleOfTodayIsServedWithoutGenerating() throws {
        let store = Store(directory: dir)
        let today = Daily.day(of: .now)
        try store.saveDaily(StoreTests.puzzle.on(day: today))
        let stock = DailyStock(store: store)
        XCTAssertEqual(stock.puzzle, StoreTests.puzzle.on(day: today))
        XCTAssertFalse(stock.isGenerating)
    }

    /// After midnight the card moves on: yesterday's cached puzzle is replaced by today's, and the result read again.
    func testNewDayReplacesYesterdaysPuzzle() async throws {
        let store = Store(directory: dir)
        var now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-11T12:00:00Z"))
        let yesterday = Daily.day(of: now)
        try store.saveDaily(StoreTests.puzzle.on(day: yesterday))
        let stock = DailyStock(store: store, now: { now })
        XCTAssertEqual(stock.puzzle?.day, yesterday)
        var game = Game(puzzle: StoreTests.puzzle.on(day: yesterday))
        game.elapsed = 42
        try store.recordDaily(game)
        stock.refresh()
        XCTAssertEqual(stock.todaysResult?.elapsed, 42)

        now = now.addingTimeInterval(86_400)
        stock.refresh()
        XCTAssertNotEqual(stock.today, yesterday)
        XCTAssertNil(stock.todaysResult)
        let puzzle = await stock.take()
        XCTAssertEqual(puzzle.day, stock.today)
        XCTAssertEqual(puzzle.variant.offered, Daily.plan(for: stock.today).variant)
        XCTAssertEqual(store.loadDaily(), puzzle)
    }
}
