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
        XCTAssertEqual(week.map(\.variant.id), ["classic", "killer", "classic", "classic", "killer", "kropki", "windoku"])
        XCTAssertEqual(week.map(\.difficulty), [.easy, .easy, .medium, .medium, .hard, .hard, .expert])
        // Killer, Thermo and Kropki stop at hard, also on a Sunday.
        XCTAssertEqual(Daily.plan(for: "2027-01-03").variant.id, "diagonal")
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
        let puzzle = Daily.puzzle(for: "2027-01-11")
        XCTAssertEqual(puzzle.day, "2027-01-11")
        XCTAssertEqual(puzzle.variant, .classic)
        XCTAssertEqual(puzzle.difficulty, .easy)
        XCTAssertEqual(Grader.grade(puzzle.givens, in: puzzle.variant), .easy)
        XCTAssertEqual(Solver.solve(puzzle.givens, in: puzzle.variant), puzzle.solution)
        XCTAssertNotEqual(Daily.puzzle(for: "2027-01-18").givens, puzzle.givens)
    }

    /// Everyone gets the same puzzle only while generation stays exactly as it is. If this fails after a change to the
    /// generator, the solver's search order or `Daily`, players on older app versions would see other puzzles that day:
    /// keep the old behaviour for daily puzzles rather than updating these strings.
    func testPuzzlesArePinned() {
        let classic = Daily.puzzle(for: "2027-01-11")
        XCTAssertEqual(classic.givens.text, "2....4.734..7132.........15..367..4.5.63.87.9.8..596..63.........9465..284.1....7", "givens of 2027-01-11")
        let killer = Daily.puzzle(for: "2027-01-12")
        XCTAssertEqual(killer.variant.id, Variant.killer.id)
        XCTAssertEqual(killer.givens.text + "|" + killer.variant.cages.map { "\($0.sum)" }.joined(separator: ","),
                       ".........................7......6.3..............81.......................62.....|14,13,9,12,14,16,5,16,21,15,12,17,6,6,10,24,14,11,19,8,22,17,13,11,13,16,8,12,20,7,4", "givens and cage sums of 2027-01-12")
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
