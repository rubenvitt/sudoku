import SwiftUI
import SudokuEngine

/// The square board; cells are exact `side / 9` squares, which the Scribble layer laid over it relies on.
struct GridView: View, Equatable {
    let game: Game
    @Binding var selection: Int?
    var focus: Set<Int> = []
    var ink: [Int: Ink] = [:]
    /// A lighter tint than `focus`, for the groups a practice hint points at.
    var area: Set<Int> = []
    /// Notes shown crossed out in red: what a shown step removes.
    var struck: [Int: CandidateMask] = [:]
    /// A cell that briefly flashes red: a practice move that was taken back.
    var flash: Int?
    @Environment(\.accent) private var accent

    /// Ignores `elapsed` so the per-second timer tick doesn't redraw all 81 cells.
    nonisolated static func == (lhs: GridView, rhs: GridView) -> Bool {
        MainActor.assumeIsolated {
            lhs.game.entries == rhs.game.entries && lhs.game.notes == rhs.game.notes
                && lhs.game.errorMarks == rhs.game.errorMarks && lhs.game.puzzle.givens == rhs.game.puzzle.givens
                && lhs.selection == rhs.selection && lhs.focus == rhs.focus && lhs.ink == rhs.ink
                && lhs.area == rhs.area && lhs.struck == rhs.struck && lhs.flash == rhs.flash
        }
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size.width / 9
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { column in
                            cell(row * 9 + column, size: size)
                        }
                    }
                }
            }
            .background { shading }
            .overlay { lines.allowsHitTesting(false) }
            .overlay { cages.allowsHitTesting(false) }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(.label).opacity(0.8), lineWidth: 2))
        // The shadow sits on a plain shape, so it isn't re-rendered with every cell change.
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
        }
        .animation(.easeOut(duration: 0.15), value: selection)
        .animation(.easeOut(duration: 0.25), value: focus)
    }

    private func cell(_ index: Int, size: CGFloat) -> some View {
        let value = Int(game.entries.cells[index])
        let isGiven = game.puzzle.givens.cells[index] != 0
        let isWrong = game.errorMarks.contains(index)
        let selectedValue = selection.map { Int(game.entries.cells[$0]) } ?? 0
        return Button { selection = selection == index ? nil : index } label: {
            ZStack {
                Rectangle().fill(background(index, value: value, isWrong: isWrong))
                if let ink = ink[index], ink.digit == value, !isGiven {
                    // The digit as the pencil wrote it; recognition only set the value behind it.
                    ink.path(side: size)
                        .stroke(isWrong ? Color.red : accent,
                                style: StrokeStyle(lineWidth: max(1.5, size * 0.05), lineCap: .round, lineJoin: .round))
                        .frame(width: size, height: size)
                        .transition(.opacity)
                } else if value != 0 {
                    Text("\(value)")
                        .font(.system(size: size * 0.58, weight: isGiven ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isWrong ? Color.red : isGiven ? Color.primary : accent)
                        .contentTransition(.numericText())
                } else if game.puzzle.variant.cages.contains(where: { $0.labelCell == index }) {
                    // Smaller and moved off the corner that shows the cage's sum.
                    notes(game.notes[index], size: size * 0.86, highlight: selectedValue, struck: struck[index] ?? 0)
                        .offset(x: size * 0.05, y: size * 0.07)
                } else {
                    notes(game.notes[index], size: size, highlight: selectedValue, struck: struck[index] ?? 0)
                }
            }
            .frame(width: size, height: size)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(index, value: value, isGiven: isGiven, isWrong: isWrong))
        .accessibilityIdentifier("cell-\(index)")
        .accessibilityAddTraits(selection == index ? .isSelected : [])
    }

    /// "Zeile 1, Spalte 3, leer, Notizen 1, 2, 4" / "Zeile 9, Spalte 9, 9, vorgegeben"
    private func accessibilityLabel(_ index: Int, value: Int, isGiven: Bool, isWrong: Bool) -> String {
        let content = value == 0 ? String(localized: "leer") : "\(value)"
        var label = String(localized: "Zeile \(index / 9 + 1), Spalte \(index % 9 + 1), \(content)")
        let notes = (1...9).filter { game.notes[index] & (1 << ($0 - 1)) != 0 }
        if value == 0 && !notes.isEmpty {
            label += ", " + String(localized: "Notizen \(notes.map(String.init).joined(separator: ", "))")
        }
        let variant = game.puzzle.variant
        if let cage = variant.cages.first(where: { $0.cells.contains(index) }) {
            label += ", " + String(localized: "Käfigsumme \(cage.sum)")
        }
        if let thermo = variant.thermoPlace(of: index) {
            label += ", " + String(localized: "Thermometer, Feld \(thermo.place) von \(thermo.length)")
            if let next = thermo.next { // adjacent thermometers would otherwise sound alike
                label += ", " + String(localized: "weiter in Zeile \(next / 9 + 1), Spalte \(next % 9 + 1)")
            }
        }
        if let found = variant.arrowPlace(of: index) {
            let arrow = found.arrow
            if let place = found.place {
                label += ", " + String(localized: "Pfeil, Feld \(place) von \(arrow.shaft.count), Kreis in Zeile \(arrow.circle / 9 + 1), Spalte \(arrow.circle % 9 + 1)")
            } else if let first = arrow.shaft.first {
                label += ", " + String(localized: "Pfeilkreis, Pfeil mit \(arrow.shaft.count) Feldern")
                label += ", " + String(localized: "weiter in Zeile \(first / 9 + 1), Spalte \(first % 9 + 1)")
            }
        }
        for dot in variant.dots where dot.cells.contains(index) {
            label += ", " + Self.describe(dot, from: index)
        }
        if isGiven { label += ", " + String(localized: "vorgegeben") }
        if isWrong { label += ", " + String(localized: "falsch") }
        return label
    }

    /// "weißer Punkt rechts": the dot's colour and on which side of `cell` it sits.
    private static func describe(_ dot: Dot, from cell: Int) -> String {
        let other = dot.cells[0] == cell ? dot.cells[1] : dot.cells[0]
        switch (dot.kind, other - cell) {
        case (.white, 1): return String(localized: "weißer Punkt rechts")
        case (.white, -1): return String(localized: "weißer Punkt links")
        case (.white, 9): return String(localized: "weißer Punkt unten")
        case (.white, _): return String(localized: "weißer Punkt oben")
        case (.black, 1): return String(localized: "schwarzer Punkt rechts")
        case (.black, -1): return String(localized: "schwarzer Punkt links")
        case (.black, 9): return String(localized: "schwarzer Punkt unten")
        case (.black, _): return String(localized: "schwarzer Punkt oben")
        }
    }

    /// Notes of `highlight`, the digit in the selected cell, stand out so its candidates are easy to spot.
    /// Notes in `struck` show in red, crossed out, whether or not they are still marked.
    private func notes(_ mask: CandidateMask, size: CGFloat, highlight: Int, struck: CandidateMask = 0) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(1...3, id: \.self) { column in
                        let digit = row * 3 + column
                        let isHighlighted = digit == highlight
                        let isStruck = struck & (1 << (digit - 1)) != 0
                        Text("\(digit)")
                            .font(.system(size: size * 0.22, weight: isHighlighted || isStruck ? .bold : .medium, design: .rounded))
                            .strikethrough(isStruck, color: .red)
                            .foregroundStyle(isStruck ? AnyShapeStyle(Color.red) : isHighlighted ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                            .frame(width: size / 3.4, height: size / 3.4)
                            .opacity(mask & (1 << (digit - 1)) != 0 || isStruck ? 1 : 0)
                    }
                }
            }
        }
    }

    private func background(_ index: Int, value: Int, isWrong: Bool) -> Color {
        if isWrong || flash == index { return .red.opacity(flash == index ? 0.3 : 0.15) }
        if focus.contains(index) { return .yellow.opacity(0.35) }
        if area.contains(index) { return .yellow.opacity(0.14) }
        guard let selected = selection else { return .clear }
        if selected == index { return accent.opacity(0.3) }
        let selectedValue = Int(game.entries.cells[selected])
        if selectedValue != 0 && value == selectedValue { return accent.opacity(0.18) }
        // Peers follow the variant, so a diagonal or window lights up along with row, column and box.
        if game.puzzle.variant.peers(of: selected).contains(index) { return accent.opacity(0.07) }
        return .clear
    }

    /// Cells of the variant's extra groups (diagonals, windows) are tinted, so the extra rule is visible
    /// without lines crossing the handwriting. Thermometers and arrows lie under the digits the same way.
    private var shading: some View {
        let variant = game.puzzle.variant
        let cells = Set(variant.extras.joined())
        return Canvas { context, size in
            let step = size.width / 9
            for index in cells {
                let rect = CGRect(x: CGFloat(index % 9) * step, y: CGFloat(index / 9) * step, width: step, height: step)
                context.fill(Path(rect), with: .color(Color(.tertiarySystemFill)))
            }
            variant.drawThermos(in: context, side: size.width, color: Color(.systemGray4))
            variant.drawArrows(in: context, side: size.width, color: Color(.systemGray2))
        }
    }

    /// Thin lines between all cells; thick ones where regions meet, so Jigsaw regions show their shape. Then Kropki dots.
    private var lines: some View {
        let variant = game.puzzle.variant
        return Canvas { context, size in
            let step = size.width / 9
            var thin = Path()
            for i in 1..<9 {
                let offset = CGFloat(i) * step
                thin.move(to: CGPoint(x: offset, y: 0)); thin.addLine(to: CGPoint(x: offset, y: size.height))
                thin.move(to: CGPoint(x: 0, y: offset)); thin.addLine(to: CGPoint(x: size.width, y: offset))
            }
            context.stroke(thin, with: .color(Color(.separator)), lineWidth: 0.5)
            context.stroke(variant.regionBorders(side: size.width), with: .color(Color(.label).opacity(0.8)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .square))
            // Kropki dots sit on the lines between their cells.
            variant.drawDots(in: context, side: size.width, ink: Color(.label))
        }
    }

    /// Killer cages: a dashed outline inside the cells, the sum in the corner of the first cell.
    private var cages: some View {
        let cages = game.puzzle.variant.cages
        return Canvas { context, size in
            let step = size.width / 9
            let inset = step * 0.08
            for cage in cages {
                let text = context.resolve(Text(verbatim: String(cage.sum))
                    .font(.system(size: step * 0.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(.secondaryLabel)))
                let textSize = text.measure(in: CGSize(width: step, height: step))
                let corner = CGPoint(x: CGFloat(cage.labelCell % 9) * step + step * 0.05,
                                     y: CGFloat(cage.labelCell / 9) * step + step * 0.02)
                context.draw(text, at: corner, anchor: .topLeading)
                // The outline starts just past the sum, measured from the cell's corner.
                let label = CGSize(width: step * 0.07 + textSize.width, height: step * 0.04 + textSize.height)
                context.stroke(cage.outline(step: step, inset: inset, label: label), with: .color(Color(.label).opacity(0.55)),
                               style: StrokeStyle(lineWidth: 1, dash: [step * 0.07, step * 0.05]))
            }
        }
    }
}
