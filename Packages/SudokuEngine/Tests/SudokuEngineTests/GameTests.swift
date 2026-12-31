import XCTest
@testable import SudokuEngine

final class GameTests: XCTestCase {
    private static let givens = "530070000600195000098000060800060003400803001700020006060000280000419005000080079"
    private static let solution = "534678912672195348198342567859761423426853791713924856961537284287419635345286179"

    private func makeGame() -> Game {
        Game(puzzle: Puzzle(variant: .classic, givens: Grid(Self.givens), solution: Grid(Self.solution), difficulty: .easy))
    }

    func testGivensAreReadOnly() {
        var game = makeGame()
        game.setDigit(9, at: 0)
        game.toggleNote(1, at: 0)
        game.clear(0)
        XCTAssertEqual(game.entries, Grid(Self.givens))
        XCTAssertFalse(game.canUndo)
    }

    func testSetDigitRemovesNoteFromPeers() {
        var game = makeGame()
        game.toggleNote(4, at: 3)   // same row as cell 2
        game.toggleNote(4, at: 10)  // empty cell, same box only
        game.toggleNote(4, at: 29)  // same column as cell 2
        game.toggleNote(4, at: 40)  // not a peer
        game.toggleNote(2, at: 3)
        game.setDigit(4, at: 2)
        XCTAssertEqual(game.notes[3], digitBit(2))
        XCTAssertEqual(game.notes[10], 0)
        XCTAssertEqual(game.notes[29], 0)
        XCTAssertEqual(game.notes[40], digitBit(4))
    }

    func testSetSameDigitTwiceClears() {
        var game = makeGame()
        game.setDigit(4, at: 2)
        game.setDigit(4, at: 2)
        XCTAssertEqual(game.entries.cells[2], 0)
    }

    func testCheckMarksOnlyWrongEntries() {
        var game = makeGame()
        game.setDigit(4, at: 2)  // right
        game.setDigit(1, at: 3)  // wrong (solution 6)
        let wrong = game.check()
        XCTAssertEqual(wrong, [3])
        XCTAssertEqual(game.errorMarks, [3])
        XCTAssertEqual(game.checksUsed, 1)
        XCTAssertEqual(game.errorsFound, 1)
    }

    func testCheckingAgainCountsOnlyNewErrors() throws {
        var game = makeGame()
        game.setDigit(1, at: 3)  // wrong (solution 6)
        _ = game.check()
        _ = game.check()
        XCTAssertEqual(game.errorsFound, 1)
        game.setDigit(2, at: 3)  // another wrong value in the same cell
        _ = game.check()
        XCTAssertEqual(game.errorsFound, 2)
        game.setDigit(1, at: 3)  // the first wrong value again
        _ = game.check()
        XCTAssertEqual(game.errorsFound, 2)
        XCTAssertEqual(game.checksUsed, 4)
        let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
        var again = decoded
        _ = again.check()
        XCTAssertEqual(again.errorsFound, 2) // the counted values survive saving
    }

    func testMarkErrorsDoesNotCount() {
        var game = makeGame()
        game.setDigit(4, at: 2)  // right
        game.setDigit(1, at: 3)  // wrong (solution 6)
        game.markErrors()
        XCTAssertEqual(game.errorMarks, [3])
        XCTAssertEqual(game.checksUsed, 0)
        XCTAssertEqual(game.errorsFound, 0)
    }

    func testWithoutHistoryKeepsThePositionButNotUndo() {
        var game = makeGame()
        game.setDigit(4, at: 2)
        game.toggleNote(1, at: 3)
        game.elapsed = 42
        let bare = game.withoutHistory
        XCTAssertEqual(bare.entries, game.entries)
        XCTAssertEqual(bare.notes, game.notes)
        XCTAssertEqual(bare.elapsed, 42)
        XCTAssertFalse(bare.canUndo)
        XCTAssertFalse(bare.canRedo)
    }

    func testUndoClearsErrorMark() {
        var game = makeGame()
        game.setDigit(1, at: 3)
        _ = game.check()
        game.undo()
        XCTAssertTrue(game.errorMarks.isEmpty)
        game.redo()
        XCTAssertTrue(game.errorMarks.isEmpty)
        XCTAssertEqual(game.entries.cells[3], 1)
    }

    func testHintReportsWrongEntryRow() {
        var game = makeGame()
        game.setDigit(1, at: 27 + 2)  // row 4, solution 5
        guard case .wrongEntry(let row)? = game.hint() else { return XCTFail("expected wrongEntry") }
        XCTAssertEqual(row, 4)
        XCTAssertEqual(game.hintsUsed, 1)
    }

    func testHintIgnoresNotes() {
        var plain = makeGame()
        var noted = makeGame()
        noted.toggleNote(9, at: 2)
        noted.toggleNote(1, at: 3)
        guard case .step(let a)? = plain.fullHint(), case .step(let b)? = noted.fullHint() else { return XCTFail("expected steps") }
        XCTAssertEqual(a.explanation, b.explanation)
        XCTAssertEqual(a.placement?.cell, b.placement?.cell)
    }

    func testHintNilWhenSolved() {
        var game = Game(puzzle: Puzzle(variant: .classic, givens: Grid(Self.solution), solution: Grid(Self.solution), difficulty: .easy))
        XCTAssertNil(game.hint())
        XCTAssertEqual(game.hintsUsed, 0)
    }

    func testRepeatedHintAdvances() throws {
        // Fill naked/hidden singles until the first step is elimination-only.
        let start = "010903600000080000900000507002010430000402000064070200701000005000030000005601020"
        let solved = try XCTUnwrap(Solver.solve(Grid(start), in: .classic))
        var grid = Grid(start)
        var step = Grader.nextStep(grid, candidates: candidates(for: grid, in: .classic), in: .classic)
        while let s = step, let p = s.placement {
            grid.cells[p.cell] = UInt8(p.digit)
            step = Grader.nextStep(grid, candidates: candidates(for: grid, in: .classic), in: .classic)
        }
        XCTAssertNotNil(step)
        XCTAssertNil(step?.placement)
        var game = Game(puzzle: Puzzle(variant: .classic, givens: grid, solution: solved, difficulty: .medium))
        guard case .step(let first)? = game.fullHint(), case .step(let second)? = game.fullHint() else { return XCTFail("expected steps") }
        XCTAssertNil(first.placement)
        XCTAssertNotEqual(first.explanation, second.explanation)
    }

    func testHintNamesTheTechniqueFirst() throws {
        var game = makeGame()
        guard case .technique(let named)? = game.hint() else { return XCTFail("expected the technique first") }
        XCTAssertEqual(game.hintsUsed, 1)
        XCTAssertEqual(game.hintEliminations, [CandidateMask](repeating: 0, count: 81), "nothing crossed out yet")
        // The announcement survives a save, so the next press after a relaunch shows the step.
        var reloaded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
        guard case .step(let step)? = reloaded.hint() else { return XCTFail("expected the step second") }
        XCTAssertEqual(step.technique, named)
        XCTAssertEqual(reloaded.hintsUsed, 1, "one step counts once")
        if let placement = step.placement {
            // Until the digit is entered, pressing again shows the same step, uncounted.
            guard case .step(let again)? = reloaded.hint() else { return XCTFail("expected the same step again") }
            XCTAssertEqual(again.explanation, step.explanation)
            XCTAssertEqual(reloaded.hintsUsed, 1)
            reloaded.setDigit(placement.digit, at: placement.cell)
        } else {
            XCTAssertNil(reloaded.announcedTechnique)
        }
        guard case .technique? = reloaded.hint() else { return XCTFail("the next step starts again with its technique") }
        XCTAssertEqual(reloaded.hintsUsed, 2)
    }

    func testChangingAnEntryForgetsTheAnnouncedTechnique() {
        var game = makeGame()
        guard case .technique? = game.hint() else { return XCTFail("expected the technique") }
        game.toggleNote(9, at: 2)
        XCTAssertNotNil(game.announcedTechnique, "notes do not change the step")
        let cell = (0..<81).first { game.puzzle.givens.cells[$0] == 0 }!
        game.setDigit(Int(game.puzzle.solution.cells[cell]), at: cell)
        XCTAssertNil(game.announcedTechnique)
        guard case .technique? = game.hint() else { return XCTFail("a changed position starts with the technique again") }
    }

    func testDecodingRejectsWrongSizes() throws {
        let game = makeGame()
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        for key in ["notes", "hintEliminations"] {
            var bad = json
            bad[key] = [0, 0]
            let data = try JSONSerialization.data(withJSONObject: bad)
            XCTAssertThrowsError(try JSONDecoder().decode(Game.self, from: data), key)
        }
        var bad = json
        bad["entries"] = ["cells": [0, 0]]
        XCTAssertThrowsError(try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: bad)))
    }

    func testDecodingRejectsOutOfRangeVariant() throws {
        let variant = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Variant.classic)) as! [String: Any]
        var outOfRange = variant
        outOfRange["extras"] = [[0, 81]]
        var tooManyGroups = variant
        tooManyGroups["extras"] = [[Int]](repeating: [0], count: 65 - Variant.classic.groups.count)
        var tenRows = variant
        tenRows["rows"] = (variant["rows"] as! [[Int]]) + [[0, 1, 2, 3, 4, 5, 6, 7, 8]]
        var shortColumn = variant
        shortColumn["columns"] = (variant["columns"] as! [[Int]]).enumerated().map { $0.offset == 0 ? Array($0.element.dropLast()) : $0.element }
        var tenRegions = variant
        tenRegions["regions"] = (variant["regions"] as! [[Int]]) + [[0, 1, 2, 9, 10, 11, 18, 19, 20]]
        let game = try JSONSerialization.jsonObject(with: JSONEncoder().encode(makeGame())) as! [String: Any]
        for bad in [outOfRange, tooManyGroups, tenRows, shortColumn, tenRegions] {
            XCTAssertThrowsError(try JSONDecoder().decode(Variant.self, from: JSONSerialization.data(withJSONObject: bad)))
            var puzzle = game["puzzle"] as! [String: Any]
            puzzle["variant"] = bad
            XCTAssertThrowsError(try JSONDecoder().decode(Puzzle.self, from: JSONSerialization.data(withJSONObject: puzzle)))
            var badGame = game
            badGame["puzzle"] = puzzle
            XCTAssertThrowsError(try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: badGame)))
        }
    }

    func testNoOpEditKeepsErrorMark() {
        var game = makeGame()
        game.setDigit(1, at: 3)
        _ = game.check()
        game.toggleNote(5, at: 3)  // filled cell: no-op
        XCTAssertEqual(game.errorMarks, [3])
    }

    /// Saves from older versions lack newer fields; they must still load instead of losing the running game.
    func testDecodingOlderSaveWithoutOptionalFields() throws {
        var game = makeGame()
        game.setDigit(4, at: 2)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        for key in ["errorMarks", "elapsed", "hintsUsed", "checksUsed", "errorsFound", "countedErrors",
                    "hintEliminations", "undoStack", "redoStack"] {
            json[key] = nil
        }
        let decoded = try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.entries, game.entries)
        XCTAssertEqual(decoded.hintEliminations.count, 81)
        XCTAssertFalse(decoded.canUndo)
        XCTAssertEqual(decoded.errorsFound, 0)
    }

    func testCodableRoundTrip() throws {
        var game = makeGame()
        game.setDigit(4, at: 2)
        game.toggleNote(1, at: 3)
        game.undo()
        let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
        XCTAssertEqual(decoded.entries, game.entries)
        XCTAssertEqual(decoded.notes, game.notes)
        XCTAssertEqual(decoded.canUndo, game.canUndo)
        XCTAssertEqual(decoded.canRedo, game.canRedo)
    }
}

private extension Game {
    /// Presses hint until it shows more than the technique.
    mutating func fullHint() -> Hint? {
        let first = hint()
        if case .technique? = first { return hint() }
        return first
    }
}
