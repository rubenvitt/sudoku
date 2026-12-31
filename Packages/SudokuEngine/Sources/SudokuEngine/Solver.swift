public enum Solver {
    public static func countSolutions(_ grid: Grid, in variant: Variant, limit: Int) -> Int {
        var search = Search(grid, variant, limit: limit)
        var rng = SplitMix64(seed: 0)
        search.run(shuffle: false, using: &rng)
        return search.found
    }

    public static func solve(_ grid: Grid, in variant: Variant) -> Grid? {
        var search = Search(grid, variant, limit: 1)
        var rng = SplitMix64(seed: 0)
        search.run(shuffle: false, using: &rng)
        return search.first
    }

    public static func randomSolution(in variant: Variant, using rng: inout some RandomNumberGenerator) -> Grid {
        randomSolution(in: variant, using: &rng, maxNodes: .max)!
    }

    /// nil when the search gives up after `maxNodes` placements: some Jigsaw regions have no solution,
    /// and proving that can take far longer than trying other regions.
    static func randomSolution(in variant: Variant, using rng: inout some RandomNumberGenerator, maxNodes: Int) -> Grid? {
        var search = Search(Grid(cells: [UInt8](repeating: 0, count: 81)), variant, limit: 1, maxNodes: maxNodes)
        search.run(shuffle: true, using: &rng)
        return search.first
    }
}

/// Digit sets by size and sum: `combinations[k][s]` holds every mask of k distinct digits adding up to s.
let digitCombinations: [[[CandidateMask]]] = {
    var table = [[[CandidateMask]]](repeating: [[CandidateMask]](repeating: [], count: 46), count: 10)
    for mask in CandidateMask(0)..<512 {
        let sum = (1...9).filter { mask & 1 << ($0 - 1) != 0 }.reduce(0, +)
        table[mask.nonzeroBitCount][sum].append(mask)
    }
    return table
}()

/// Whether `count` distinct digits from `available` can add up to `sum`.
func canMake(_ sum: Int, count: Int, from available: CandidateMask) -> Bool {
    guard count >= 0, count <= 9, sum >= 0, sum <= 45 else { return false }
    return digitCombinations[count][sum].contains { $0 & ~available == 0 }
}

/// Per cell: every cell a thermometer or dot ties it to, with the digits that fit here for each digit there (index 1…9).
func relationLinks(_ variant: Variant) -> [[(other: Int, fits: [CandidateMask])]] {
    var links = [[(other: Int, fits: [CandidateMask])]](repeating: [], count: 81)
    func table(_ fits: (Int, Int) -> Bool) -> [CandidateMask] {
        (0...9).map { there in (1...9).filter { fits($0, there) }.reduce(CandidateMask(0)) { $0 | 1 << ($1 - 1) } }
    }
    for thermo in variant.thermos {
        for (low, high) in zip(thermo, thermo.dropFirst()) {
            links[low].append((other: high, fits: table { here, there in here < there }))
            links[high].append((other: low, fits: table { here, there in here > there }))
        }
    }
    for dot in variant.dots {
        let fits = table(dot.allows)
        links[dot.cells[0]].append((other: dot.cells[1], fits: fits))
        links[dot.cells[1]].append((other: dot.cells[0], fits: fits))
    }
    return links
}

/// Per cell: the digits its place on a thermometer leaves room for. The third cell of five holds at least 3 and at most 7.
func thermoBounds(_ variant: Variant) -> [CandidateMask] {
    var bounds = [CandidateMask](repeating: 0x1FF, count: 81)
    for thermo in variant.thermos {
        for (i, cell) in thermo.enumerated() {
            let low = i + 1, high = 9 - (thermo.count - 1 - i)
            // Intersected, so a cell on two thermometers keeps both bounds.
            bounds[cell] &= low <= high ? (low...high).reduce(CandidateMask(0)) { $0 | 1 << ($1 - 1) } : 0
        }
    }
    return bounds
}

private struct Search {
    let limit: Int
    let maxNodes: Int
    var nodes = 0
    var cells: [UInt8]
    var found = 0
    var first: Grid?
    private let cellGroups: [[Int]]
    private var used: [CandidateMask]   // per group
    private let cageOf: [Int]           // -1 = no cage
    private let cageSum: [Int]
    private var cageUsed: [CandidateMask]
    private var cageTotal: [Int]
    private var cageOpen: [Int]
    /// Thermometers and dots as pairs: `links[cell]` lists each other cell with, per digit there, the digits that fit here.
    private let links: [[(other: Int, fits: [CandidateMask])]]
    /// Digits a thermometer leaves room for at the cell's place on it.
    private let bounds: [CandidateMask]
    /// Per cell: the arrows it lies on, as indexes into `arrows`.
    private let arrowsOf: [[Int]]
    private let arrows: [Arrow]
    /// Per cell: its row's and its column's Sandwich sum, -1 where the line has none.
    private let sandwichOf: [(row: Int, column: Int)]
    /// The cells and sum of every Sandwich clue.
    private let sandwichLines: [(cells: [Int], sum: Int)]
    /// Per cell: the digits its Sandwich lines leave it at this node of the search; all nine off those lines.
    private var sandwichMask = [CandidateMask](repeating: 0x1FF, count: 81)
    private var valid = true

    init(_ grid: Grid, _ variant: Variant, limit: Int, maxNodes: Int = .max) {
        self.limit = limit
        self.maxNodes = maxNodes
        cells = grid.cells
        let groups = variant.groups
        var membership = [[Int]](repeating: [], count: 81)
        for (g, group) in groups.enumerated() { for c in group { membership[c].append(g) } }
        cellGroups = membership
        used = [CandidateMask](repeating: 0, count: groups.count)
        var cage = [Int](repeating: -1, count: 81)
        for (k, c) in variant.cages.enumerated() { for cell in c.cells { cage[cell] = k } }
        cageOf = cage
        cageSum = variant.cages.map(\.sum)
        cageUsed = [CandidateMask](repeating: 0, count: variant.cages.count)
        cageTotal = [Int](repeating: 0, count: variant.cages.count)
        cageOpen = variant.cages.map(\.cells.count)
        links = relationLinks(variant)
        bounds = thermoBounds(variant)
        arrows = variant.arrows
        var onArrow = [[Int]](repeating: [], count: 81)
        for (a, arrow) in variant.arrows.enumerated() { for cell in arrow.cells { onArrow[cell].append(a) } }
        arrowsOf = onArrow
        var rowSum = [Int](repeating: -1, count: 9), columnSum = rowSum
        for sandwich in variant.sandwiches {
            if sandwich.isRow { rowSum[sandwich.line] = sandwich.sum } else { columnSum[sandwich.line - 9] = sandwich.sum }
        }
        sandwichOf = (0..<81).map { (row: rowSum[$0 / 9], column: columnSum[$0 % 9]) }
        sandwichLines = variant.sandwiches.map { (cells: variant.cells(of: $0), sum: $0.sum) }
        for cell in 0..<81 where cells[cell] != 0 {
            let bit: CandidateMask = 1 << (cells[cell] - 1)
            if groupMask(cell) & bit == 0 || relationMask(cell) & bit == 0 { valid = false }
            for g in cellGroups[cell] { used[g] |= bit }
            let k = cageOf[cell]
            if k >= 0 {
                if cageUsed[k] & bit != 0 { valid = false }
                cageUsed[k] |= bit
                cageTotal[k] += Int(cells[cell])
                cageOpen[k] -= 1
            }
        }
        for cell in 0..<81 where cells[cell] != 0 && !fitsArrowsAndSandwiches(cell, cells[cell]) { valid = false }
        for k in cageSum.indices where !canMake(cageSum[k] - cageTotal[k], count: cageOpen[k], from: ~cageUsed[k] & 0x1FF) {
            valid = false
        }
    }

    private func groupMask(_ cell: Int) -> CandidateMask {
        // candidates = digits unused in every group containing the cell
        ~cellGroups[cell].reduce(CandidateMask(0)) { $0 | used[$1] } & 0x1FF
    }

    /// Digits that fit the thermometers and dots, given the digits placed in the linked cells.
    private func relationMask(_ cell: Int) -> CandidateMask {
        var m = bounds[cell]
        for link in links[cell] where cells[link.other] != 0 { m &= link.fits[Int(cells[link.other])] }
        return m
    }

    /// Whether `digit` in `cell` leaves its arrows able to add up and keeps the Sandwich sums of its row and column.
    /// Loose while cells are open, exact once an arrow or a line is full, so a finished grid keeps every rule.
    private func fitsArrowsAndSandwiches(_ cell: Int, _ digit: UInt8) -> Bool {
        guard fitsArrows(cell, digit) else { return false }
        let (rowSum, columnSum) = sandwichOf[cell]
        if rowSum >= 0 && !fitsSandwich(row: true, cell, rowSum, digit) { return false }
        if columnSum >= 0 && !fitsSandwich(row: false, cell, columnSum, digit) { return false }
        return true
    }

    /// Whether `digit` in `cell` leaves its arrows able to add up; exact once an arrow is full.
    private func fitsArrows(_ cell: Int, _ digit: UInt8) -> Bool {
        for a in arrowsOf[cell] {
            let arrow = arrows[a]
            let circle = arrow.circle == cell ? Int(digit) : Int(cells[arrow.circle])
            var total = 0, open = 0
            for c in arrow.shaft {
                let d = c == cell ? Int(digit) : Int(cells[c])
                if d == 0 { open += 1 } else { total += d }
            }
            // Open shaft cells hold 1 to 9 each; an open circle at most 9.
            if circle == 0 {
                if total + open > 9 { return false }
            } else if circle < total + open || circle > total + 9 * open {
                return false
            }
        }
        return true
    }

    /// Narrows `sandwichMask` to what each Sandwich line still allows, with the group candidates of its open cells as
    /// their options: the same reasoning as the Sandwich hint, which prunes far earlier than waiting for the 1 and the 9.
    /// False when a line has no way left.
    private mutating func narrowSandwiches() -> Bool {
        guard !sandwichLines.isEmpty else { return true }
        for line in sandwichLines { for cell in line.cells { sandwichMask[cell] = 0x1FF } }
        for line in sandwichLines {
            let options = line.cells.map { cells[$0] == 0 ? groupMask($0) & relationMask($0) : CandidateMask(1) << (cells[$0] - 1) }
            let possible = sandwichFillings(options, sum: line.sum)
            if possible.allSatisfy({ $0 == 0 }) { return false }
            for (i, cell) in line.cells.enumerated() { sandwichMask[cell] &= possible[i] }
        }
        return true
    }

    /// Whether the cell's row or column can still reach its Sandwich sum: for some place of the 1 and the 9 (where they
    /// stand, or else any open cell), the placed digits between them plus 2 to 8 for each open cell there can add up to
    /// `sum`. Exact once the line is full.
    private func fitsSandwich(row: Bool, _ cell: Int, _ sum: Int, _ digit: UInt8) -> Bool {
        func value(_ i: Int) -> Int {
            let c = row ? cell / 9 * 9 + i : i * 9 + cell % 9
            return c == cell ? Int(digit) : Int(cells[c])
        }
        var placedOne = -1, placedNine = -1
        for i in 0..<9 {
            switch value(i) {
            case 1: placedOne = i
            case 9: placedNine = i
            default: break
            }
        }
        for p in 0..<9 where placedOne >= 0 ? p == placedOne : value(p) == 0 {
            for direction in stride(from: -1, through: 1, by: 2) {
                var total = 0, open = 0
                var q = p + direction
                while q >= 0 && q < 9 {
                    let d = value(q)
                    let canBeNine = placedNine >= 0 ? q == placedNine : d == 0
                    if canBeNine && total + 2 * open <= sum && sum <= total + 8 * open { return true }
                    // Past a placed 1 or 9 the line can't go on, nor once the cells between already add up to too much.
                    if d == 1 || d == 9 { break }
                    if d == 0 { open += 1 } else { total += d }
                    if total + 2 * open > sum { break }
                    q += direction
                }
            }
        }
        return false
    }

    /// Group candidates, minus digits that break a thermometer, dot, arrow or Sandwich sum or leave the cell's cage
    /// unable to reach its sum.
    private func mask(_ cell: Int) -> CandidateMask {
        var m = groupMask(cell) & relationMask(cell) & sandwichMask[cell]
        if !arrowsOf[cell].isEmpty {
            for d in 1...9 where m & 1 << (d - 1) != 0 && !fitsArrows(cell, UInt8(d)) { m &= ~(1 << (d - 1)) }
        }
        let k = cageOf[cell]
        guard k >= 0 else { return m }
        let free = ~cageUsed[k] & 0x1FF
        let rest = cageSum[k] - cageTotal[k]
        var result: CandidateMask = 0
        for d in 1...9 where m & free & 1 << (d - 1) != 0 {
            let bit: CandidateMask = 1 << (d - 1)
            if canMake(rest - d, count: cageOpen[k] - 1, from: free & ~bit) { result |= bit }
        }
        return result
    }

    mutating func run(shuffle: Bool, using rng: inout some RandomNumberGenerator) {
        guard valid else { return }
        descend(shuffle: shuffle, using: &rng)
    }

    private mutating func descend(shuffle: Bool, using rng: inout some RandomNumberGenerator) {
        nodes += 1
        guard nodes <= maxNodes, narrowSandwiches() else { return }
        var best = -1, bestMask: CandidateMask = 0, bestCount = 10
        for cell in 0..<81 where cells[cell] == 0 {
            let m = mask(cell)
            let n = m.nonzeroBitCount
            if n < bestCount {
                best = cell; bestMask = m; bestCount = n
                if n <= 1 { break }
            }
        }
        if best < 0 {
            found += 1
            if first == nil { first = Grid(cells: cells) }
            return
        }
        var digits = (1...9).filter { bestMask & 1 << ($0 - 1) != 0 }
        if shuffle { digits.shuffle(using: &rng) }
        let k = cageOf[best]
        for d in digits {
            let bit: CandidateMask = 1 << (d - 1)
            cells[best] = UInt8(d)
            for g in cellGroups[best] { used[g] |= bit }
            if k >= 0 { cageUsed[k] |= bit; cageTotal[k] += d; cageOpen[k] -= 1 }
            descend(shuffle: shuffle, using: &rng)
            if k >= 0 { cageUsed[k] &= ~bit; cageTotal[k] -= d; cageOpen[k] += 1 }
            for g in cellGroups[best] { used[g] &= ~bit }
            cells[best] = 0
            if found >= limit || nodes > maxNodes { return }
        }
    }
}
