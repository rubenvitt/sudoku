import Foundation

/// The puzzle of the day: the same for everyone on the same calendar day. It comes from the date alone, worked out on the
/// device, so it needs no server and no account. Everything here must stay deterministic: a change to the generator, the
/// rotation or the seed gives other puzzles than older app versions on the same day (`DailyTests` pins two of them).
public enum Daily {
    /// The variants the daily puzzle draws from, classic three times as often as each other one. A list of its own rather
    /// than `Variant.all`, so a new variant in the menu doesn't change the puzzles of the coming days.
    static let rotation: [Variant] = [.classic, .classic, .classic, .diagonal, .windoku, .jigsaw, .killer, .thermo, .kropki,
                                      .arrow, .sandwich]

    /// The calendar day of `date` in `timeZone`, as "2026-12-31". Always Gregorian, whatever calendar the device shows,
    /// so the same day means the same puzzle everywhere.
    public static func day(of date: Date, in timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        func padded(_ value: Int?, _ width: Int) -> String {
            let digits = String(value ?? 0)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(padded(parts.year, 4))-\(padded(parts.month, 2))-\(padded(parts.day, 2))"
    }

    /// What `day` brings: its variant, and a difficulty that climbs through the week, from easy on Monday to expert
    /// on Sunday. Variants that stop at hard (Killer, Thermo, Kropki, Arrow, Sandwich) play hard on Sunday too.
    public static func plan(for day: String) -> (variant: Variant, difficulty: Difficulty) {
        var rng = SplitMix64(seed: seed(day))
        return plan(day, &rng)
    }

    /// The puzzle of `day`. Takes as long as generating any puzzle of its kind, so call it off the main thread.
    public static func puzzle(for day: String) -> Puzzle {
        var rng = SplitMix64(seed: seed(day))
        let (variant, difficulty) = plan(day, &rng)
        while true {
            if let puzzle = Generator.make(difficulty, variant: variant, using: &rng) { return puzzle.on(day: day) }
        }
    }

    private static func plan(_ day: String, _ rng: inout SplitMix64) -> (variant: Variant, difficulty: Difficulty) {
        let variant = rotation[Int(rng.next() % UInt64(rotation.count))]
        // Monday first; `weekday` counts from Sunday.
        let byWeekday: [Difficulty] = [.expert, .easy, .easy, .medium, .medium, .hard, .hard]
        let wanted = byWeekday[weekday(of: day)]
        let difficulty = variant.difficulties.contains(wanted) ? wanted : variant.difficulties.last ?? .hard
        return (variant, difficulty)
    }

    /// 0 for Sunday through 6 for Saturday, worked out from the digits alone (Sakamoto's method).
    static func weekday(of day: String) -> Int {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return 1 }
        let offsets = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
        let month = min(max(parts[1], 1), 12)
        let year = month < 3 ? parts[0] - 1 : parts[0]
        return (year + year / 4 - year / 100 + year / 400 + offsets[month - 1] + parts[2]) % 7
    }

    /// FNV-1a over the day's text: stable across devices, launches and app versions, unlike `Hasher`.
    static func seed(_ day: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in "sudoku-daily-\(day)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
