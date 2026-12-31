import Foundation
import SudokuEngine

/// Every started and solved game, for the statistics sheet. Kept apart from the saved game, so finishing or
/// discarding a game never touches it.
///
/// Starts and solves are single events, so two devices that played at the same time merge by putting their
/// events together (`merged(with:)`). A reset is kept as a date: whatever happened before it is gone everywhere.
struct Statistics: Codable, Equatable, Sendable {
    struct Start: Codable, Hashable, Sendable {
        /// Unique per start, so the same start from two devices counts once.
        let id: String
        /// The menu entry's id, so every Jigsaw or Killer puzzle counts for its variant.
        let variant: String
        let difficulty: Difficulty
        let date: Date
    }

    struct Solve: Codable, Hashable, Sendable {
        /// The menu entry's id, so every Jigsaw or Killer puzzle counts for its variant.
        let variant: String
        let difficulty: Difficulty
        let elapsed: TimeInterval
        let hints: Int
        let checks: Int
        let errors: Int
        let date: Date
    }

    /// What the sheet shows for one variant and difficulty, or for everything.
    struct Summary: Equatable {
        var started = 0
        var solved = 0
        var best: TimeInterval?
        var average: TimeInterval?
        var withoutHints = 0
        var playTime: TimeInterval = 0
    }

    private(set) var starts: [Start] = []
    private(set) var solves: [Solve] = []
    /// The last reset on any device; nil if there never was one.
    private(set) var resetAt: Date?
    /// Read from a file of version 1.4 or older, which only counted starts. Save it once, so the starts made up
    /// for those counts keep their ids.
    private(set) var isLegacy = false

    init() {}

    var isEmpty: Bool { starts.isEmpty && solves.isEmpty }

    mutating func recordStart(_ puzzle: Puzzle, on date: Date = .now) {
        starts.append(Start(id: UUID().uuidString, variant: puzzle.variant.offered.id, difficulty: puzzle.difficulty,
                            date: date))
    }

    /// Records a solved game; true if it beat an earlier best time for its variant and difficulty.
    @discardableResult
    mutating func recordSolve(_ game: Game, on date: Date = .now) -> Bool {
        let variant = game.puzzle.variant.offered.id
        let previousBest = summary(variant: variant, difficulty: game.puzzle.difficulty).best
        solves.append(Solve(variant: variant, difficulty: game.puzzle.difficulty, elapsed: game.elapsed,
                            hints: game.hintsUsed, checks: game.checksUsed, errors: game.errorsFound, date: date))
        return previousBest.map { game.elapsed < $0 } ?? false
    }

    /// Forgets everything up to `date`, on this device now and on the others once they merge.
    mutating func reset(at date: Date = .now) {
        starts = []
        solves = []
        resetAt = max(resetAt ?? date, date)
        isLegacy = false
    }

    /// Both devices' events, each once, without those before the later reset.
    func merged(with other: Statistics) -> Statistics {
        var result = Statistics()
        let reset = [resetAt, other.resetAt].compactMap { $0 }.max()
        let keeps = { (date: Date) in reset.map { date > $0 } ?? true }
        var startIDs = Set<String>()
        result.starts = (starts + other.starts)
            .filter { keeps($0.date) && startIDs.insert($0.id).inserted }
            .sorted(by: Self.order)
        result.solves = Array(Set(solves + other.solves))
            .filter { keeps($0.date) }
            .sorted(by: Self.order)
        result.resetAt = reset
        return result
    }

    /// A fixed order, so two devices that merge the same events get equal values and stop writing back and forth.
    private static func order(_ a: Start, _ b: Start) -> Bool { (a.date, a.id) < (b.date, b.id) }

    private static func order(_ a: Solve, _ b: Solve) -> Bool {
        if a.date != b.date { return a.date < b.date }
        if a.elapsed != b.elapsed { return a.elapsed < b.elapsed }
        return (a.variant, a.difficulty.rawValue, a.hints, a.checks, a.errors)
            < (b.variant, b.difficulty.rawValue, b.hints, b.checks, b.errors)
    }

    /// Nil arguments match every variant or difficulty.
    func summary(variant: String? = nil, difficulty: Difficulty? = nil) -> Summary {
        let matches = { (v: String, d: Difficulty) in (variant == nil || v == variant) && (difficulty == nil || d == difficulty) }
        let matching = solves.filter { matches($0.variant, $0.difficulty) }
        let startCount = self.starts.filter { matches($0.variant, $0.difficulty) }.count
        let times = matching.map(\.elapsed)
        let total = times.reduce(0, +)
        return Summary(
            // Games solved before statistics existed were never counted as started.
            started: max(startCount, matching.count),
            solved: matching.count,
            best: times.min(),
            average: times.isEmpty ? nil : total / Double(times.count),
            withoutHints: matching.filter { $0.hints == 0 }.count,
            playTime: total)
    }

    /// The offered variants that have been played, in menu order.
    var playedVariants: [Variant] {
        Variant.all.filter { summary(variant: $0.id).started > 0 }
    }

    static func == (lhs: Statistics, rhs: Statistics) -> Bool {
        lhs.starts == rhs.starts && lhs.solves == rhs.solves && lhs.resetAt == rhs.resetAt
    }

    private enum CodingKeys: String, CodingKey {
        case starts, solves, resetAt
        /// Up to 1.4: games started per "variant/difficulty".
        case started
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        solves = try c.decodeIfPresent([Solve].self, forKey: .solves) ?? []
        resetAt = try c.decodeIfPresent(Date.self, forKey: .resetAt)
        if let starts = try c.decodeIfPresent([Start].self, forKey: .starts) {
            self.starts = starts
        } else if let counts = try c.decodeIfPresent([String: Int].self, forKey: .started), !counts.isEmpty {
            // Old starts have no date; the distant past keeps them before any later reset.
            starts = counts.sorted { $0.key < $1.key }.flatMap { key, count -> [Start] in
                let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
                guard parts.count == 2, let difficulty = Difficulty(rawValue: parts[1]) else { return [] }
                return (0..<max(count, 0)).map { _ in
                    Start(id: UUID().uuidString, variant: parts[0], difficulty: difficulty, date: .distantPast)
                }
            }
            isLegacy = true
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(starts, forKey: .starts)
        try c.encode(solves, forKey: .solves)
        try c.encodeIfPresent(resetAt, forKey: .resetAt)
    }
}
