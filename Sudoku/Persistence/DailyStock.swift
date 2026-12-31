import Foundation
import Observation
import SudokuEngine

/// How a daily puzzle was solved.
struct DailyResult: Codable, Equatable, Sendable {
    let elapsed: TimeInterval
    let hints: Int

    /// Faster wins; at the same time, fewer hints.
    func isFaster(than other: DailyResult) -> Bool { (elapsed, hints) < (other.elapsed, other.hints) }
}

/// Today's puzzle, worked out ahead so the daily card starts without waiting, and the days already solved.
@MainActor @Observable
final class DailyStock {
    private let store: Store
    private let fixed: Puzzle?
    private let now: () -> Date
    /// Today as "2026-12-31", in the device's time zone.
    private(set) var today: String
    private(set) var puzzle: Puzzle?
    private(set) var results: [String: DailyResult]
    private var task: Task<Void, Never>?

    /// `fixed` is the UI-test hook: it stands in for every day's puzzle and nothing is generated.
    init(store: Store, fixed: Puzzle? = nil, now: @escaping () -> Date = { .now }) {
        self.store = store
        self.fixed = fixed
        self.now = now
        today = Daily.day(of: now())
        results = store.loadDailyResults()
        refresh()
    }

    /// What today brings, known before its puzzle is ready.
    var plan: (variant: Variant, difficulty: Difficulty) {
        if let fixed { return (fixed.variant, fixed.difficulty) }
        return Daily.plan(for: today)
    }

    var todaysResult: DailyResult? { results[today] }

    var isGenerating: Bool { task != nil }

    /// Moves on to a new day after midnight and reads the results again, which the game writes. Call it whenever
    /// the menu shows.
    func refresh() {
        today = Daily.day(of: now())
        results = store.loadDailyResults()
        guard puzzle?.day != today else { return }
        if let fixed {
            puzzle = fixed.on(day: today)
            return
        }
        if let cached = store.loadDaily(), cached.day == today {
            puzzle = cached
            return
        }
        puzzle = nil
        guard task == nil else { return }
        let day = today
        task = Task {
            let made = await Task.detached(priority: .utility) { Daily.puzzle(for: day) }.value
            task = nil
            try? store.saveDaily(made) // a lost file only costs generating it once more
            if made.day == today { puzzle = made } else { refresh() } // midnight passed meanwhile
        }
    }

    /// Today's puzzle, once it is ready.
    func take() async -> Puzzle {
        while true {
            refresh()
            if let puzzle, puzzle.day == today { return puzzle }
            await task?.value
        }
    }
}
