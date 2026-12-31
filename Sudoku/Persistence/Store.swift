import Foundation
import SudokuEngine

struct Store: Sendable {
    let directory: URL

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static var applicationSupport: Store {
        Store(directory: URL.applicationSupportDirectory.appending(path: "Sudoku", directoryHint: .isDirectory))
    }

    private var gameURL: URL { directory.appending(path: "game.json") }
    /// Classic keeps the file name from before variants existed, so its stock survives the update.
    private func stockURL(_ variant: Variant) -> URL {
        directory.appending(path: variant == .classic ? "stock.json" : "stock-\(variant.id).json")
    }
    private var inkURL: URL { directory.appending(path: "ink.json") }
    private var statisticsURL: URL { directory.appending(path: "statistics.json") }

    /// Missing and corrupt files both mean "no saved game".
    func loadGame() -> Game? { load(Game.self, from: gameURL) }

    /// The handwriting is written with every save, so a new game never shows the last game's ink.
    func save(_ game: Game, ink: [Int: Ink] = [:]) throws {
        try write(game, to: gameURL)
        try write(ink, to: inkURL)
    }

    /// The saved game's handwriting; missing or corrupt means none, and the digits show typeset.
    func loadInk() -> [Int: Ink] { load([Int: Ink].self, from: inkURL) ?? [:] }

    func deleteGame() throws {
        for url in [gameURL, inkURL] {
            do { try FileManager.default.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile {}
        }
    }

    func loadStock(_ variant: Variant = .classic) -> [Difficulty: Puzzle] {
        load([Difficulty: Puzzle].self, from: stockURL(variant)) ?? [:]
    }

    func saveStock(_ stock: [Difficulty: Puzzle], variant: Variant = .classic) throws {
        try write(stock, to: stockURL(variant))
    }

    private var exercisesURL: URL { directory.appending(path: "exercises.json") }
    private var practiceURL: URL { directory.appending(path: "practice.json") }

    /// Mined practice exercises by technique name; missing or corrupt means none, and the starters fill in.
    func loadExercises() -> [String: [Exercise]] { load([String: [Exercise]].self, from: exercisesURL) ?? [:] }

    func saveExercises(_ exercises: [String: [Exercise]]) throws { try write(exercises, to: exercisesURL) }

    /// Solved exercises by technique name.
    func loadPractice() -> [String: Int] { load([String: Int].self, from: practiceURL) ?? [:] }

    func savePractice(_ solved: [String: Int]) throws { try write(solved, to: practiceURL) }

    private var dailyURL: URL { directory.appending(path: "daily.json") }
    private var dailyResultsURL: URL { directory.appending(path: "daily-results.json") }

    /// The last generated daily puzzle, so a relaunch on the same day doesn't generate it again. Missing or corrupt means none.
    func loadDaily() -> Puzzle? { load(Puzzle.self, from: dailyURL) }

    func saveDaily(_ puzzle: Puzzle) throws { try write(puzzle, to: dailyURL) }

    /// Solved daily puzzles by day. Missing or corrupt means none solved yet.
    func loadDailyResults() -> [String: DailyResult] { load([String: DailyResult].self, from: dailyResultsURL) ?? [:] }

    /// Keeps the first solve of a day; solving it again (from an old save) doesn't replace it.
    func recordDaily(_ game: Game) throws {
        guard let day = game.puzzle.day else { return }
        var results = loadDailyResults()
        guard results[day] == nil else { return }
        results[day] = DailyResult(elapsed: game.elapsed, hints: game.hintsUsed)
        try write(results, to: dailyResultsURL)
    }

    /// Missing or corrupt means no games played yet.
    func loadStatistics() -> Statistics { load(Statistics.self, from: statisticsURL) ?? Statistics() }

    func saveStatistics(_ statistics: Statistics) throws { try write(statistics, to: statisticsURL) }

    /// Reads, changes and writes the statistics. Nil if the write failed: that game is then missing from them.
    @discardableResult
    func updateStatistics<T>(_ change: (inout Statistics) -> T) -> T? {
        var statistics = loadStatistics()
        let result = change(&statistics)
        do { try saveStatistics(statistics) } catch { return nil }
        return result
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
