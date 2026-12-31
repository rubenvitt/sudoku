/// Arrow and Sandwich: shafts that add up to their circle, and sums between the 1 and the 9 of a row or column.
extension Board {
    /// The circle holds the sum of its shaft. Every way to fill an arrow from the candidates left keeps that sum, so a
    /// digit that is part of no such way drops out.
    func arrow(_ visit: Visit) {
        for arrow in layout.variant.arrows {
            let all = arrow.cells
            guard all.contains(where: { cells[$0] == 0 }) else { continue }
            let options = all.map { cells[$0] == 0 ? cand[$0] : digitBit(Int(cells[$0])) }
            var possible = [CandidateMask](repeating: 0, count: all.count)
            var chosen = [Int](repeating: 0, count: all.count)
            // Index 0 is the circle; the shaft is filled first, and the circle takes its sum.
            func fill(_ i: Int, _ total: Int) {
                if i == all.count {
                    guard total <= 9, options[0] & digitBit(total) != 0,
                          !(1..<all.count).contains(where: { chosen[$0] == total && layout.isPeer[all[0] * 81 + all[$0]] })
                    else { return }
                    chosen[0] = total
                    for k in all.indices { possible[k] |= digitBit(chosen[k]) }
                    return
                }
                let after = all.count - 1 - i
                for d in digits(options[i]) where total + d + after <= 9 {
                    if (1..<i).contains(where: { chosen[$0] == d && layout.isPeer[all[$0] * 81 + all[i]] }) { continue }
                    chosen[i] = d
                    fill(i + 1, total + d)
                }
            }
            fill(1, 0)
            var eliminations: [(cell: Int, digit: Int)] = []
            for (k, c) in all.enumerated() where cells[c] == 0 {
                eliminations += digits(cand[c] & ~possible[k]).map { (cell: c, digit: $0) }
            }
            guard !eliminations.isEmpty else { continue }
            let step = Step(technique: .arrow, placement: nil, eliminations: eliminations, focus: all) { language in
                localized("""
                    Die Ziffern auf dem markierten Pfeil ergeben zusammen die Ziffer in seinem Kreis, \
                    also fällt in seinen Feldern weg, was zu keiner solchen Summe passt.
                    """, language)
            }
            if visit(step) { return }
        }
    }

    /// The digits between the 1 and the 9 of a row or column add up to its Sandwich sum. For each place the 1 and the 9
    /// can still take, the digit sets that reach the sum say what fits between them and what is left for the cells outside.
    func sandwich(_ visit: Visit) {
        let variant = layout.variant
        for clue in variant.sandwiches {
            let line = variant.cells(of: clue)
            guard line.contains(where: { cells[$0] == 0 }) else { continue }
            let possible = sandwichFillings(line.map { cells[$0] == 0 ? cand[$0] : digitBit(Int(cells[$0])) }, sum: clue.sum)
            var eliminations: [(cell: Int, digit: Int)] = []
            for (i, c) in line.enumerated() where cells[c] == 0 {
                eliminations += digits(cand[c] & ~possible[i]).map { (cell: c, digit: $0) }
            }
            guard !eliminations.isEmpty else { continue }
            let step = Step(technique: .sandwich, placement: nil, eliminations: eliminations, focus: line) { [layout] language in
                localized("""
                    \(sentenceStart(layout.inGroup(clue.line, language))) ergeben die Ziffern zwischen der 1 und der 9 \
                    zusammen \(clue.sum), also fällt dort weg, was dazu nicht passt.
                    """, language)
            }
            if visit(step) { return }
        }
    }
}

/// Per cell of a row or column, the digits it takes in at least one way to reach the Sandwich `sum`, given `options`, the
/// digits each of its nine cells may still hold. All zero when no way is left. For each place the 1 and the 9 can take,
/// the digit sets adding up to `sum` say what fits between them and what is left for the cells outside.
func sandwichFillings(_ options: [CandidateMask], sum: Int) -> [CandidateMask] {
    let one = digitBit(1), nine = digitBit(9)
    let middle: CandidateMask = 0x1FF & ~one & ~nine
    var possible = [CandidateMask](repeating: 0, count: 9)
    for p in 0..<9 where options[p] & one != 0 {
        for q in 0..<9 where q != p && options[q] & nine != 0 {
            let low = min(p, q), high = max(p, q)
            let between = low + 1 ..< high
            let reachable = between.reduce(CandidateMask(0)) { $0 | options[$1] } & middle
            var fits = false
            for set in digitCombinations[between.count][sum] where set & ~reachable == 0 {
                let rest = middle & ~set
                // Every cell between needs a digit of the set, every cell outside one of the rest.
                guard between.allSatisfy({ options[$0] & set != 0 }),
                      (0..<9).allSatisfy({ $0 == p || $0 == q || between.contains($0) || options[$0] & rest != 0 })
                else { continue }
                fits = true
                for i in 0..<9 where i != p && i != q {
                    possible[i] |= options[i] & (between.contains(i) ? set : rest)
                }
            }
            if fits {
                possible[p] |= one
                possible[q] |= nine
            }
        }
    }
    return possible
}

/// Random arrows laid over a solution: a circle and a shaft of two to four cells whose digits add up to the circle's.
enum Arrows {
    static func make(over solution: Grid, using rng: inout some RandomNumberGenerator,
                     count: Int = 9, lengths: [Int] = [2, 2, 3, 3, 3, 4]) -> [Arrow] {
        var used = Set<Int>()
        var arrows: [Arrow] = []
        var tries = 0
        while arrows.count < count && tries < 3_000 {
            tries += 1
            let circle = Int.random(in: 0..<81, using: &rng)
            let target = Int(solution.cells[circle])
            guard !used.contains(circle), target >= 3 else { continue }
            let length = lengths.randomElement(using: &rng) ?? 2
            var shaft: [Int] = []
            var total = 0
            var last = circle
            while shaft.count < length {
                let after = length - shaft.count - 1
                let options = Thermometers.touching(last).filter { cell in
                    let digit = Int(solution.cells[cell])
                    guard !used.contains(cell), cell != circle, !shaft.contains(cell) else { return false }
                    // The last cell makes the sum exact; earlier ones leave at least 1 for each cell still to come.
                    guard after == 0 ? total + digit == target : total + digit + after <= target else { return false }
                    return !Thermometers.crosses(last, cell, arrows.map(\.cells) + [[circle] + shaft])
                }
                guard let next = options.randomElement(using: &rng) else { break }
                shaft.append(next)
                total += Int(solution.cells[next])
                last = next
            }
            guard shaft.count == length, total == target else { continue }
            let arrow = Arrow(circle: circle, shaft: shaft)
            arrows.append(arrow)
            used.formUnion(arrow.cells)
        }
        return arrows
    }
}

/// Sandwich clues over a solution: the sum between the 1 and the 9 for a share of the rows and columns.
enum Sandwiches {
    static func make(over solution: Grid, using rng: inout some RandomNumberGenerator, share: Double = 0.7) -> [Sandwich] {
        (0..<18).compactMap { line in
            guard Double.random(in: 0..<1, using: &rng) < share else { return nil }
            return Sandwich(line: line, sum: sum(of: line, in: solution))
        }
    }

    /// The sum between the 1 and the 9 of `line`: rows 0…8, then columns 9…17.
    static func sum(of line: Int, in solution: Grid) -> Int {
        let values = (0..<9).map { Int(solution.cells[line < 9 ? line * 9 + $0 : $0 * 9 + line - 9]) }
        guard let one = values.firstIndex(of: 1), let nine = values.firstIndex(of: 9) else { return 0 }
        return values[min(one, nine) + 1 ..< max(one, nine)].reduce(0, +)
    }
}
