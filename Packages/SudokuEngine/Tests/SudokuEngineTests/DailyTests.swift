import XCTest
@testable import SudokuEngine

final class DailyTests: XCTestCase {
    func testDayIsGregorianInTheGivenTimeZone() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T23:30:00Z"))
        XCTAssertEqual(Daily.day(of: date, in: try XCTUnwrap(TimeZone(identifier: "UTC"))), "2026-12-31")
        XCTAssertEqual(Daily.day(of: date, in: try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))), "2027-01-01")
        XCTAssertEqual(Daily.day(of: date, in: try XCTUnwrap(TimeZone(identifier: "America/New_York"))), "2026-12-31")
    }

    func testWeekday() {
        XCTAssertEqual(Daily.weekday(of: "2026-12-31"), 4) // Thursday
        XCTAssertEqual(Daily.weekday(of: "2027-01-03"), 0) // Sunday
        XCTAssertEqual(Daily.weekday(of: "2028-02-29"), 2) // Tuesday, leap day
    }

    func testDifficultyClimbsThroughTheWeek() {
        // 2027-01-11 is a Monday.
        let week = (11...17).map { Daily.plan(for: "2027-01-\($0)") }
        XCTAssertEqual(week.map(\.variant.id), ["kropki", "arrow", "classic", "sandwich", "kropki", "arrow", "sandwich"])
        XCTAssertEqual(week.map(\.difficulty), [.easy, .easy, .medium, .medium, .hard, .hard, .hard])
        // Sandwich stops at hard, also on a Sunday (2027-01-17); classic goes up to expert.
        XCTAssertEqual(Daily.plan(for: "2027-01-03").variant.id, "classic")
        XCTAssertEqual(Daily.plan(for: "2027-01-03").difficulty, .expert)
        for day in 1...28 {
            let plan = Daily.plan(for: "2027-02-\(day < 10 ? "0" : "")\(day)")
            XCTAssertTrue(plan.variant.difficulties.contains(plan.difficulty))
        }
    }

    func testEveryVariantComesUp() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-03-01T12:00:00Z"))
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let days = (0..<60).map { Daily.day(of: start.addingTimeInterval(Double($0) * 86_400), in: utc) }
        XCTAssertEqual(days.last, "2027-04-29")
        let variants = Set(days.map { Daily.plan(for: $0).variant.id })
        XCTAssertEqual(variants, Set(Variant.all.map(\.id)))
    }

    func testPuzzleFollowsThePlanAndIsMarked() {
        let puzzle = Daily.puzzle(for: "2027-01-05")
        XCTAssertEqual(puzzle.day, "2027-01-05")
        XCTAssertEqual(puzzle.variant, .classic)
        XCTAssertEqual(puzzle.difficulty, .easy)
        XCTAssertEqual(Grader.grade(puzzle.givens, in: puzzle.variant), .easy)
        XCTAssertEqual(Solver.solve(puzzle.givens, in: puzzle.variant), puzzle.solution)
        XCTAssertNotEqual(Daily.puzzle(for: "2027-01-13").givens, puzzle.givens)
    }

    /// Everyone gets the same puzzle only while generation stays exactly as it is. If this fails after a change to the
    /// generator, the solver's search order or `Daily`, players on older app versions would see other puzzles that day:
    /// keep the old behaviour for daily puzzles rather than updating these strings.
    func testPuzzlesArePinned() {
        let classic = Daily.puzzle(for: "2027-01-05")
        XCTAssertEqual(classic.givens.text, ".4..38...187.5234..6..1..95..8..34..4.......2..62..5..89..2..5..7438.619...47..3.", "givens of 2027-01-05")
        let killer = Daily.puzzle(for: "2027-01-19")
        XCTAssertEqual(killer.variant.id, Variant.killer.id)
        XCTAssertEqual(killer.givens.text + "|" + killer.variant.cages.map { "\($0.sum)" }.joined(separator: ","),
                       "..4.............4.....4.6.2.........9......2....3.....8..7.......................|11,13,21,25,20,14,25,28,16,12,14,15,15,10,16,28,11,9,25,5,13,12,19,13,8,7", "givens and cage sums of 2027-01-19")
    }

    func testDayIsOptionalInSavedPuzzles() throws {
        let plain = Puzzle(variant: .classic, givens: Grid(String(repeating: ".", count: 81)),
                           solution: Grid(String(repeating: "1", count: 81)), difficulty: .easy)
        let json = try JSONEncoder().encode(plain)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("day"))
        XCTAssertEqual(try JSONDecoder().decode(Puzzle.self, from: json), plain)
        let daily = plain.on(day: "2027-01-11")
        XCTAssertEqual(try JSONDecoder().decode(Puzzle.self, from: JSONEncoder().encode(daily)).day, "2027-01-11")
    }
}

private extension Grid {
    var text: String { cells.map { $0 == 0 ? "." : String($0) }.joined() }
}
