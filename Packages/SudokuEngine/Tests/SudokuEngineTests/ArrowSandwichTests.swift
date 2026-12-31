import XCTest
@testable import SudokuEngine

final class ArrowTests: XCTestCase {
    /// sudoku from the Wikipedia article, solved.
    private let solution = Grid("534678912672195348198342567859761423426853791713924856961537284287419635345286179")

    func testGeneratedPuzzlesFollowTheArrows() throws {
        XCTAssertEqual(Variant.arrow.difficulties, [.easy, .medium, .hard])
        var expertRNG = SplitMix64(seed: 5)
        XCTAssertNil(Generator.make(.expert, variant: .arrow, using: &expertRNG))
        for d in Variant.arrow.difficulties {
            var rng = SplitMix64(seed: 5)
            let p = try XCTUnwrap(Generator.make(d, variant: .arrow, using: &rng), "\(d)")
            XCTAssertEqual(p.variant.offered, .arrow)
            XCTAssertFalse(p.variant.arrows.isEmpty)
            let cells = p.variant.arrows.flatMap(\.cells)
            XCTAssertEqual(Set(cells).count, cells.count, "arrows don't overlap")
            for arrow in p.variant.arrows {
                XCTAssertTrue(Variant.isPath(arrow.cells), "\(arrow)")
                XCTAssertTrue((2...4).contains(arrow.shaft.count), "\(arrow)")
                XCTAssertEqual(arrow.shaft.reduce(0) { $0 + Int(p.solution.cells[$1]) }, Int(p.solution.cells[arrow.circle]))
            }
            XCTAssertEqual(Grader.grade(p.givens, in: p.variant), d)
            XCTAssertEqual(Solver.countSolutions(p.givens, in: p.variant, limit: 2), 1)
            XCTAssertEqual(Solver.solve(p.givens, in: p.variant), p.solution)
        }
    }

    func testSolverKeepsToTheArrows() {
        // Row 1 reads 5 3 4 6 7 8 9 1 2 and row 2 starts 6 7 2: the 4 and the 2 below it add up to the 6.
        var givens = solution
        for cell in 0..<9 { givens.cells[cell] = 0 }
        XCTAssertEqual(Solver.solve(givens, in: Variant.arrow.with(arrows: [Arrow(circle: 3, shaft: [2, 11])])), solution)
        // 4 and 3 make 7, not 6.
        let wrong = Variant.arrow.with(arrows: [Arrow(circle: 3, shaft: [2, 1])])
        XCTAssertEqual(Solver.countSolutions(givens, in: wrong, limit: 2), 0)
        XCTAssertEqual(Solver.countSolutions(solution, in: wrong, limit: 2), 0, "givens that break an arrow have no solution")
    }

    func testArrowsSurviveSaving() throws {
        let variant = Variant.arrow.with(arrows: [Arrow(circle: 3, shaft: [2, 11]), Arrow(circle: 80, shaft: [70])])
        XCTAssertEqual(try JSONDecoder().decode(Variant.self, from: JSONEncoder().encode(variant)), variant)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Variant.classic)) as! [String: Any]
        XCTAssertNil(json["arrows"], "saves from before Arrow carry none")
        for bad: [[String: Any]] in [[["circle": 0, "shaft": [2]]], [["circle": 0, "shaft": [Int]()]], [["circle": 80, "shaft": [81]]],
                                     [["circle": 0, "shaft": [1, 0]]]] {
            json["arrows"] = bad
            XCTAssertThrowsError(try JSONDecoder().decode(Variant.self, from: JSONSerialization.data(withJSONObject: json)), "\(bad)")
        }
    }

    func testArrowHint() {
        // An arrow along the top row: its two shaft cells differ, so the circle holds at least 3 and neither shaft cell a 9.
        let variant = Variant.arrow.with(arrows: [Arrow(circle: 0, shaft: [1, 2])])
        let step = Grader.nextStep(Grid(String(repeating: ".", count: 81)),
                                   candidates: [CandidateMask](repeating: 0x1FF, count: 81), in: variant)
        XCTAssertEqual(step?.technique, .arrow)
        XCTAssertEqual(step?.focus, [0, 1, 2])
        XCTAssertEqual(step?.eliminations.map { [$0.cell, $0.digit] }, [[0, 1], [0, 2], [1, 9], [2, 9]])
        XCTAssertEqual(step?.explanation(language: "de"), """
            Die Ziffern auf dem markierten Pfeil ergeben zusammen die Ziffer in seinem Kreis, \
            also fällt in seinen Feldern weg, was zu keiner solchen Summe passt.
            """)
        XCTAssertTrue(step?.explanation(language: "en").contains("arrow") == true)
    }

    func testEliminationsInGeneratedPuzzlesAreCorrect() throws {
        var rng = SplitMix64(seed: 9)
        let p = try XCTUnwrap(Generator.make(.hard, variant: .arrow, using: &rng))
        assertStepsAreCorrect(p)
    }
}

final class SandwichTests: XCTestCase {
    private let solution = Grid("534678912672195348198342567859761423426853791713924856961537284287419635345286179")

    func testSums() {
        // Row 4 reads 8 5 9 7 6 1 4 2 3, row 1 has the 9 and the 1 side by side, column 1 reads 5 6 1 8 4 7 9 2 3.
        XCTAssertEqual(Sandwiches.sum(of: 3, in: solution), 13)
        XCTAssertEqual(Sandwiches.sum(of: 0, in: solution), 0)
        XCTAssertEqual(Sandwiches.sum(of: 9, in: solution), 19)
        XCTAssertEqual(Variant.sandwich.cells(of: Sandwich(line: 9, sum: 19)), [0, 9, 18, 27, 36, 45, 54, 63, 72])
    }

    func testGeneratedPuzzlesKeepTheSums() throws {
        XCTAssertEqual(Variant.sandwich.difficulties, [.easy, .medium, .hard])
        for d in Variant.sandwich.difficulties {
            var rng = SplitMix64(seed: 5)
            let p = try XCTUnwrap(Generator.make(d, variant: .sandwich, using: &rng), "\(d)")
            XCTAssertEqual(p.variant.offered, .sandwich)
            XCTAssertFalse(p.variant.sandwiches.isEmpty)
            XCTAssertEqual(Set(p.variant.sandwiches.map(\.line)).count, p.variant.sandwiches.count, "one sum per line")
            for clue in p.variant.sandwiches {
                XCTAssertEqual(Sandwiches.sum(of: clue.line, in: p.solution), clue.sum, "\(clue)")
            }
            XCTAssertEqual(Grader.grade(p.givens, in: p.variant), d)
            XCTAssertEqual(Solver.countSolutions(p.givens, in: p.variant, limit: 2), 1)
            XCTAssertEqual(Solver.solve(p.givens, in: p.variant), p.solution)
        }
    }

    func testSolverKeepsToTheSums() {
        // Without row 4 the columns still settle it; between its 9 and its 1 stand the 7 and the 6.
        var givens = solution
        for cell in 27..<36 { givens.cells[cell] = 0 }
        XCTAssertEqual(Solver.solve(givens, in: Variant.sandwich.with(sandwiches: [Sandwich(line: 3, sum: 13)])), solution)
        let wrong = Variant.sandwich.with(sandwiches: [Sandwich(line: 3, sum: 12)])
        XCTAssertEqual(Solver.countSolutions(givens, in: wrong, limit: 2), 0)
        XCTAssertEqual(Solver.countSolutions(solution, in: wrong, limit: 2), 0, "givens that break a sum have no solution")
    }

    func testSumsSurviveSaving() throws {
        let variant = Variant.sandwich.with(sandwiches: [Sandwich(line: 0, sum: 0), Sandwich(line: 17, sum: 35)])
        XCTAssertEqual(try JSONDecoder().decode(Variant.self, from: JSONEncoder().encode(variant)), variant)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Variant.classic)) as! [String: Any]
        XCTAssertNil(json["sandwiches"], "saves from before Sandwich carry none")
        for bad: [[String: Any]] in [[["line": 18, "sum": 3]], [["line": 0, "sum": 36]],
                                     [["line": 2, "sum": 3], ["line": 2, "sum": 5]]] {
            json["sandwiches"] = bad
            XCTAssertThrowsError(try JSONDecoder().decode(Variant.self, from: JSONSerialization.data(withJSONObject: json)), "\(bad)")
        }
    }

    func testSandwichHint() {
        // 35 between the 1 and the 9 takes all of 2 to 8, so the 1 and the 9 stand at both ends of the row.
        let variant = Variant.sandwich.with(sandwiches: [Sandwich(line: 0, sum: 35)])
        let step = Grader.nextStep(Grid(String(repeating: ".", count: 81)),
                                   candidates: [CandidateMask](repeating: 0x1FF, count: 81), in: variant)
        XCTAssertEqual(step?.technique, .sandwich)
        XCTAssertEqual(step?.focus, Array(0..<9))
        for cell in [0, 8] {
            XCTAssertEqual(Set(step?.eliminations.filter { $0.cell == cell }.map(\.digit) ?? []), Set(2...8))
        }
        for cell in 1...7 {
            XCTAssertEqual(Set(step?.eliminations.filter { $0.cell == cell }.map(\.digit) ?? []), [1, 9])
        }
        XCTAssertEqual(step?.explanation(language: "de"),
                       "In Zeile 1 ergeben die Ziffern zwischen der 1 und der 9 zusammen 35, also fällt dort weg, was dazu nicht passt.")
        XCTAssertEqual(step?.explanation(language: "en"),
                       "In row 1, the digits between the 1 and the 9 add up to 35, so whatever doesn't fit drops out there.")
    }

    func testEliminationsInGeneratedPuzzlesAreCorrect() throws {
        var rng = SplitMix64(seed: 9)
        let p = try XCTUnwrap(Generator.make(.hard, variant: .sandwich, using: &rng))
        assertStepsAreCorrect(p)
    }
}
