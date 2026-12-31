import Foundation

public enum Hint: Sendable {
    /// 1-based row of the first wrong entry.
    case wrongEntry(row: Int)
    /// The first press on a step: only the technique that helps; the next press shows the step itself.
    case technique(Technique)
    case step(Step)
}

public struct Game: Codable, Sendable {
    private struct Snapshot: Codable, Sendable {
        var entries: Grid
        var notes: [CandidateMask]
    }

    public let puzzle: Puzzle
    public private(set) var entries: Grid
    public private(set) var notes: [CandidateMask]
    public private(set) var errorMarks: Set<Int> = []
    public var elapsed: TimeInterval = 0
    public private(set) var hintsUsed = 0
    public private(set) var checksUsed = 0
    public private(set) var errorsFound = 0
    /// Wrong values already counted in `errorsFound`, as `cell * 10 + digit`, so checking again never counts them twice.
    private var countedErrors: Set<Int> = []
    /// Candidates already ruled out by shown hints; kept outside the undo history so repeated hints advance.
    public private(set) var hintEliminations = [CandidateMask](repeating: 0, count: 81)
    /// The technique the last hint named. While it is set, the next press shows its step without counting again;
    /// forgotten on any change to the entries and once a shown step has crossed something out.
    public private(set) var announcedTechnique: Technique?
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    private enum CodingKeys: String, CodingKey {
        case puzzle, entries, notes, errorMarks, elapsed, hintsUsed, checksUsed, errorsFound
        case hintEliminations, undoStack, redoStack, countedErrors, announcedTechnique
    }

    /// A corrupt save must throw, never crash later on an out-of-range index.
    /// Everything with a default is optional, so a save from an older version (a tester's running game) still loads.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        puzzle = try c.decode(Puzzle.self, forKey: .puzzle)
        entries = try c.decode(Grid.self, forKey: .entries)
        notes = try c.decode([CandidateMask].self, forKey: .notes)
        errorMarks = try c.decodeIfPresent(Set<Int>.self, forKey: .errorMarks) ?? []
        elapsed = try c.decodeIfPresent(TimeInterval.self, forKey: .elapsed) ?? 0
        hintsUsed = try c.decodeIfPresent(Int.self, forKey: .hintsUsed) ?? 0
        checksUsed = try c.decodeIfPresent(Int.self, forKey: .checksUsed) ?? 0
        errorsFound = try c.decodeIfPresent(Int.self, forKey: .errorsFound) ?? 0
        countedErrors = try c.decodeIfPresent(Set<Int>.self, forKey: .countedErrors) ?? []
        hintEliminations = try c.decodeIfPresent([CandidateMask].self, forKey: .hintEliminations)
            ?? [CandidateMask](repeating: 0, count: 81)
        announcedTechnique = try c.decodeIfPresent(Technique.self, forKey: .announcedTechnique)
        undoStack = try c.decodeIfPresent([Snapshot].self, forKey: .undoStack) ?? []
        redoStack = try c.decodeIfPresent([Snapshot].self, forKey: .redoStack) ?? []
        let snapshots = undoStack + redoStack
        let sizesOK = [puzzle.givens.cells.count, puzzle.solution.cells.count, entries.cells.count,
                       notes.count, hintEliminations.count].allSatisfy { $0 == 81 }
            && snapshots.allSatisfy { $0.entries.cells.count == 81 && $0.notes.count == 81 }
            && errorMarks.allSatisfy { (0..<81).contains($0) }
        guard sizesOK else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Game state has wrong sizes"))
        }
    }

    public init(puzzle: Puzzle) {
        self.puzzle = puzzle
        entries = puzzle.givens
        notes = [CandidateMask](repeating: 0, count: 81)
    }

    /// A game whose notes are already filled in, as a practice exercise starts.
    public init(puzzle: Puzzle, notes: [CandidateMask]) {
        precondition(notes.count == 81, "one note mask per cell")
        self.puzzle = puzzle
        entries = puzzle.givens
        self.notes = notes
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// The same position without undo and redo, small enough to travel to another device.
    public var withoutHistory: Game {
        var copy = self
        copy.undoStack = []
        copy.redoStack = []
        return copy
    }
    public var isFull: Bool { entries.isComplete }
    public var isSolved: Bool { entries == puzzle.solution }

    private func isGiven(_ cell: Int) -> Bool { puzzle.givens.cells[cell] != 0 }

    /// Runs `change`, recording an undo snapshot only if something actually changed.
    private mutating func edit(_ cell: Int, _ change: (inout Game) -> Void) {
        guard !isGiven(cell) else { return }
        let before = Snapshot(entries: entries, notes: notes)
        change(&self)
        guard entries != before.entries || notes != before.notes else { return }
        if entries != before.entries { announcedTechnique = nil }
        errorMarks.remove(cell)
        undoStack.append(before)
        redoStack.removeAll()
    }

    public mutating func setDigit(_ d: Int, at cell: Int) {
        edit(cell) { g in
            if g.entries.cells[cell] == UInt8(d) {
                g.entries.cells[cell] = 0
            } else {
                g.entries.cells[cell] = UInt8(d)
                g.notes[cell] = 0
                for peer in g.puzzle.variant.peers(of: cell) { g.notes[peer] &= ~digitBit(d) }
            }
        }
    }

    public mutating func toggleNote(_ d: Int, at cell: Int) {
        edit(cell) { g in
            guard g.entries.cells[cell] == 0 else { return }
            g.notes[cell] ^= digitBit(d)
        }
    }

    public mutating func clear(_ cell: Int) {
        edit(cell) { g in
            g.entries.cells[cell] = 0
            g.notes[cell] = 0
        }
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(Snapshot(entries: entries, notes: notes))
        restore(previous)
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(entries: entries, notes: notes))
        restore(next)
    }

    private mutating func restore(_ s: Snapshot) {
        for cell in 0..<81 where entries.cells[cell] != s.entries.cells[cell] || notes[cell] != s.notes[cell] {
            errorMarks.remove(cell)
        }
        if entries != s.entries { announcedTechnique = nil }
        entries = s.entries
        notes = s.notes
    }

    private var wrongCells: [Int] {
        (0..<81).filter { !isGiven($0) && entries.cells[$0] != 0 && entries.cells[$0] != puzzle.solution.cells[$0] }
    }

    /// Marks wrong entries without counting a check — for the automatic marking of a full grid.
    public mutating func markErrors() {
        errorMarks = Set(wrongCells)
    }

    public mutating func check() -> Set<Int> {
        markErrors()
        checksUsed += 1
        let wrong = Set(errorMarks.map { $0 * 10 + Int(entries.cells[$0]) })
        errorsFound += wrong.subtracting(countedErrors).count
        countedErrors.formUnion(wrong)
        return errorMarks
    }

    /// Staged: the first press names the technique, the second on the same position shows the step and
    /// records its crossings-out, so a later hint never builds on crossings-out the player has not seen.
    /// A step counts as one hint however often it is asked for. A wrong entry is always reported at once.
    public mutating func hint() -> Hint? {
        guard !isSolved else { return nil }
        if let first = wrongCells.first {
            hintsUsed += 1
            return .wrongEntry(row: first / 9 + 1)
        }
        let masks = candidates(for: entries, in: puzzle.variant).enumerated().map { $0.element & ~hintEliminations[$0.offset] }
        guard let step = Grader.nextStep(entries, candidates: masks, in: puzzle.variant) else { return nil }
        guard announcedTechnique == step.technique else {
            announcedTechnique = step.technique
            hintsUsed += 1
            return .technique(step.technique)
        }
        // A placement changes nothing until the player enters it, so pressing again shows the same step again,
        // uncounted. Crossing-outs advance to a new step, which starts with its technique again.
        if !step.eliminations.isEmpty { announcedTechnique = nil }
        for e in step.eliminations { hintEliminations[e.cell] |= digitBit(e.digit) }
        return .step(step)
    }
}
