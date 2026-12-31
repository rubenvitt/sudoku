import SwiftUI
import SudokuEngine

/// The board with its Sandwich sums: one above each column and one left of each row, where the puzzle shows them.
/// Other variants get the board alone. The board stays an exact square, so the Scribble layer on it keeps its cells.
struct SandwichFrame<Board: View>: View {
    let variant: Variant
    @ViewBuilder let board: Board

    /// The strip for the sums, as a share of a cell.
    private static var gutter: CGFloat { 0.62 }

    var body: some View {
        if variant.sandwiches.isEmpty {
            board
        } else {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let step = side / (9 + Self.gutter)
                let strip = step * Self.gutter
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: strip, height: strip)
                        ForEach(0..<9, id: \.self) { column in
                            clue(line: 9 + column, size: step)
                                .frame(width: step, height: strip, alignment: .bottom)
                        }
                    }
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            ForEach(0..<9, id: \.self) { row in
                                clue(line: row, size: step)
                                    .frame(width: strip, height: step, alignment: .trailing)
                            }
                        }
                        board.frame(width: step * 9, height: step * 9)
                    }
                }
                // Centred in whatever space the layout offers.
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }

    @ViewBuilder
    private func clue(line: Int, size: CGFloat) -> some View {
        if let sum = variant.sandwichSum(line: line) {
            Text(verbatim: String(sum))
                .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(line < 9 ? .trailing : .bottom, size * 0.08)
                .accessibilityLabel(line < 9
                    ? String(localized: "Sandwich-Summe Zeile \(line + 1): \(sum)")
                    : String(localized: "Sandwich-Summe Spalte \(line - 8): \(sum)"))
        } else {
            Color.clear
        }
    }
}
