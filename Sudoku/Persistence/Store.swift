import Foundation
import SudokuEngine

struct Store: Sendable {
    let directory: URL
    /// Where the saved game, the statistics and the practice progress are mirrored for the user's other devices;
    /// nil keeps everything on this device. Prepared puzzles and handwriting never leave it.
    let cloud: (any CloudStore)?

    init(directory: URL, cloud: (any CloudStore)? = nil) {
        self.directory = directory
        self.cloud = cloud
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static var applicationSupport: Store {
        Store(directory: URL.applicationSupportDirectory.appending(path: "Sudoku", directoryHint: .isDirectory),
              cloud: UbiquitousStore.shared)
    }

    private var gameURL: URL { directory.appending(path: "game.json") }
    /// Classic keeps the file name from before variants existed, so its stock survives the update.
    private func stockURL(_ variant: Variant) -> URL {
        directory.appending(path: variant == .classic ? "stock.json" : "stock-\(variant.id).json")
    }
    private var inkURL: URL { directory.appending(path: "ink.json") }
    private var statisticsURL: URL { directory.appending(path: "statistics.json") }
    /// When the saved game last changed here or was taken over from another device, to tell which one is newer.
    private var gameStampURL: URL { directory.appending(path: "game-updated.json") }

    private struct GameStamp: Codable { let updated: Date }

    /// Missing and corrupt files both mean "no saved game".
    func loadGame() -> Game? { load(Game.self, from: gameURL) }

    /// The handwriting is written with every save, so a new game never shows the last game's ink.
    func save(_ game: Game, ink: [Int: Ink] = [:], at date: Date = .now) throws {
        try write(game, to: gameURL)
        try write(ink, to: inkURL)
        try? write(GameStamp(updated: date), to: gameStampURL)
        push(CloudGame(updated: date, game: game.withoutHistory), forKey: CloudKey.game)
    }

    /// The saved game's handwriting; missing or corrupt means none, and the digits show typeset.
    func loadInk() -> [Int: Ink] { load([Int: Ink].self, from: inkURL) ?? [:] }

    func deleteGame(at date: Date = .now) throws {
        try removeGameFiles()
        try? write(GameStamp(updated: date), to: gameStampURL)
        push(CloudGame(updated: date, game: nil), forKey: CloudKey.game)
    }

    private func removeGameFiles() throws {
        for url in [gameURL, inkURL] {
            do { try FileManager.default.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile {}
        }
    }

    /// When the saved game last changed. A save from before 1.5 has no stamp; its file date stands in.
    var gameUpdated: Date? {
        load(GameStamp.self, from: gameStampURL)?.updated
            ?? (try? gameURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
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

    func savePractice(_ solved: [String: Int]) throws {
        try write(solved, to: practiceURL)
        push(solved, forKey: CloudKey.practice)
    }

    private var dailyURL: URL { directory.appending(path: "daily.json") }
    private var dailyResultsURL: URL { directory.appending(path: "daily-results.json") }

    /// The last generated daily puzzle, so a relaunch on the same day doesn't generate it again. Missing or corrupt means none.
    func loadDaily() -> Puzzle? { load(Puzzle.self, from: dailyURL) }

    func saveDaily(_ puzzle: Puzzle) throws { try write(puzzle, to: dailyURL) }

    /// Solved daily puzzles by day. Missing or corrupt means none solved yet.
    func loadDailyResults() -> [String: DailyResult] { load([String: DailyResult].self, from: dailyResultsURL) ?? [:] }

    /// Keeps the first solve of a day; solving it again (from an old save) doesn't replace it. Goes to iCloud too, so the
    /// other devices show the day as solved.
    func recordDaily(_ game: Game) throws {
        guard let day = game.puzzle.day else { return }
        var results = loadDailyResults()
        guard results[day] == nil else { return }
        results[day] = DailyResult(elapsed: game.elapsed, hints: game.hintsUsed)
        try write(results, to: dailyResultsURL)
        push(results, forKey: CloudKey.daily)
    }

    /// Missing or corrupt means no games played yet.
    func loadStatistics() -> Statistics {
        guard let statistics = load(Statistics.self, from: statisticsURL) else { return Statistics() }
        if statistics.isLegacy { try? saveStatistics(statistics) } // fixes the ids of the starts made up from counts
        return statistics
    }

    func saveStatistics(_ statistics: Statistics) throws {
        try write(statistics, to: statisticsURL)
        push(statistics, forKey: CloudKey.statistics)
    }

    /// Clears the statistics here and, through iCloud, on the other devices.
    func resetStatistics(at date: Date = .now) throws -> Statistics {
        var statistics = loadStatistics()
        statistics.reset(at: date)
        try saveStatistics(statistics)
        return statistics
    }

    /// Reads, changes and writes the statistics. Nil if the write failed: that game is then missing from them.
    @discardableResult
    func updateStatistics<T>(_ change: (inout Statistics) -> T) -> T? {
        var statistics = loadStatistics()
        let result = change(&statistics)
        do { try saveStatistics(statistics) } catch { return nil }
        return result
    }

    /// Takes in what the other devices wrote: the newer saved game wins, statistics and practice add up.
    /// Whatever this device has that iCloud lacks goes back up.
    @discardableResult
    func mergeFromCloud() -> CloudChanges {
        guard let cloud else { return [] }
        var changes: CloudChanges = []
        let remoteGame = cloud.data(forKey: CloudKey.game).flatMap { try? JSONDecoder().decode(CloudGame.self, from: $0) }
        let localUpdated = gameUpdated
        if let remoteGame, remoteGame.updated > localUpdated ?? .distantPast {
            if adopt(remoteGame) { changes.insert(.game) }
        } else if let localUpdated, localUpdated > remoteGame?.updated ?? .distantPast {
            push(CloudGame(updated: localUpdated, game: loadGame()?.withoutHistory), forKey: CloudKey.game)
        }

        let statistics = loadStatistics()
        let remoteStatistics = cloud.data(forKey: CloudKey.statistics)
            .flatMap { try? JSONDecoder().decode(Statistics.self, from: $0) }
        let mergedStatistics = remoteStatistics.map { statistics.merged(with: $0) } ?? statistics
        if mergedStatistics != statistics, (try? write(mergedStatistics, to: statisticsURL)) != nil {
            changes.insert(.progress)
        }
        if mergedStatistics != remoteStatistics && !(remoteStatistics == nil && mergedStatistics == Statistics()) {
            push(mergedStatistics, forKey: CloudKey.statistics)
        }

        // Ticks only matter up to three, so the higher count per technique is enough.
        let practice = loadPractice()
        let remotePractice = cloud.data(forKey: CloudKey.practice)
            .flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
        let mergedPractice = practice.merging(remotePractice, uniquingKeysWith: max)
        if mergedPractice != practice, (try? write(mergedPractice, to: practiceURL)) != nil { changes.insert(.progress) }
        if mergedPractice != remotePractice { push(mergedPractice, forKey: CloudKey.practice) }

        // A day solved on two devices keeps the faster solve on both, so they agree and stop writing back and forth.
        let daily = loadDailyResults()
        let remoteDaily = cloud.data(forKey: CloudKey.daily)
            .flatMap { try? JSONDecoder().decode([String: DailyResult].self, from: $0) } ?? [:]
        let mergedDaily = daily.merging(remoteDaily) { $0.isFaster(than: $1) ? $0 : $1 }
        if mergedDaily != daily, (try? write(mergedDaily, to: dailyResultsURL)) != nil { changes.insert(.progress) }
        if mergedDaily != remoteDaily { push(mergedDaily, forKey: CloudKey.daily) }
        return changes
    }

    /// Takes over the other device's game. Its handwriting stays there, so the digits show typeset here.
    private func adopt(_ remote: CloudGame) -> Bool {
        do {
            if let game = remote.game {
                try write(game, to: gameURL)
                do { try FileManager.default.removeItem(at: inkURL) } catch CocoaError.fileNoSuchFile {}
            } else {
                try removeGameFiles()
            }
            try write(GameStamp(updated: remote.updated), to: gameStampURL)
            return true
        } catch {
            return false
        }
    }

    /// Hands a value to iCloud; one too large for it stays on this device only.
    private func push<T: Encodable>(_ value: T, forKey key: String) {
        guard let cloud, let data = try? JSONEncoder().encode(value), data.count <= CloudKey.maximumSize else { return }
        cloud.set(data, forKey: key)
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
