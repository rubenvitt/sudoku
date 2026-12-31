import SwiftUI
import SudokuEngine

struct MenuView: View {
    let store: Store
    @Environment(PuzzleStock.self) private var stock
    @Environment(DailyStock.self) private var daily
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var saved: Game?
    @State private var path: [Session] = []
    @State private var pendingDiscard: PendingStart?
    @State private var starting: PendingStart?
    @State private var choosingAccent = false
    @State private var showingStatistics = false
    @AppStorage("variant") private var variantID = Variant.classic.id
    @Environment(\.accent) private var accent

    /// A start that replaces the saved game, so it asks first; also what is starting while its puzzle arrives.
    enum PendingStart: Hashable {
        case game(Difficulty)
        case daily
    }

    struct Session: Hashable {
        let id = UUID()
        let game: Game

        static func == (lhs: Session, rhs: Session) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            menu
                .navigationTitle("Sudoku")
                .toolbar {
                    // Statistics stay a side door: a toolbar icon, not a card among the games.
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingStatistics = true } label: {
                            Image(systemName: "chart.bar")
                        }
                        .accessibilityLabel("Statistik")
                        .accessibilityIdentifier("statistics")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { choosingAccent = true } label: {
                            Image(systemName: "paintpalette")
                        }
                        .accessibilityLabel("Akzentfarbe")
                    }
                }
                .sheet(isPresented: $choosingAccent) {
                    AccentPicker().presentationDetents([.medium, .large])
                }
                .sheet(isPresented: $showingStatistics) {
                    StatisticsView(store: store)
                }
                .navigationDestination(for: Session.self) { session in
                    // Leaving saves the game first, so reloading afterwards shows the current time.
                    GameView(game: session.game, store: store,
                             onNewGame: { start($0, variant: session.game.puzzle.variant.offered) },
                             onMenu: { path.removeAll() }, onLeave: { saved = store.loadGame(); daily.refresh() })
                        .id(session.id)
                }
        }
    }

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let saved { continueCard(saved) }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Neues Spiel").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 4)
                    VariantCard(selection: $variantID)
                        .disabled(starting != nil)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                        ForEach(variant.difficulties, id: \.self) { difficulty in
                            difficultyButton(difficulty)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Tagesrätsel").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    dailyCard
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Techniken üben").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 4)
                    PracticeEntry()
                        .disabled(starting != nil)
                }
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, sizeClass == .compact ? 16 : 32)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .onAppear {
            saved = store.loadGame()
            daily.refresh()
        }
        .onChange(of: scenePhase) { if scenePhase == .active { daily.refresh() } } // a new day may have begun
        .onReceive(NotificationCenter.default.publisher(for: .cloudGameDidChange)) { _ in saved = store.loadGame() }
        // A daily puzzle solved on another device shows as solved here too.
        .onReceive(NotificationCenter.default.publisher(for: .cloudProgressDidChange)) { _ in daily.refresh() }
        .onChange(of: variantID, initial: true) { stock.fillAll(variant) }
        .confirmationDialog("Aktuelles Spiel verwerfen?", isPresented: .init(
            get: { pendingDiscard != nil }, set: { if !$0 { pendingDiscard = nil } }
        ), titleVisibility: .visible, presenting: pendingDiscard) { pending in
            switch pending {
            case let .game(difficulty):
                Button("Verwerfen und \(difficulty.title) starten", role: .destructive) { start(difficulty, variant: variant) }
            case .daily:
                Button("Verwerfen und Tagesrätsel starten", role: .destructive) { startDaily() }
            }
        } message: { _ in
            Text("Dein laufendes Spiel geht dabei verloren.")
        }
    }

    private func continueCard(_ game: Game) -> some View {
        Button { path = [Session(game: game)] } label: {
            HStack(spacing: 20) {
                BoardThumbnail(game: game)
                    .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Weiterspielen").font(.title2.bold())
                    Text("\(game.puzzle.label) · \(game.elapsed.clock)")
                        .font(.subheadline.monospacedDigit())
                        .opacity(0.85)
                    ProgressView(value: game.progress)
                        .tint(.white)
                        .padding(.top, 4)
                        .accessibilityLabel("\(Int(game.progress * 100)) Prozent gelöst")
                }
                Spacer(minLength: 0)
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 44))
                    .symbolRenderingMode(.hierarchical)
            }
            .foregroundStyle(.white)
            .padding(18)
            .background(accent.gradient, in: .rect(cornerRadius: 24, style: .continuous))
            .shadow(color: accent.opacity(0.3), radius: 16, y: 8)
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(starting != nil) // a pending start would replace this game once its puzzle arrives
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Weiterspielen")
        .accessibilityIdentifier("continue")
        .accessibilityValue("\(game.puzzle.label), \(game.elapsed.clock)")
    }

    private func difficultyButton(_ difficulty: Difficulty) -> some View {
        Button {
            if saved != nil { pendingDiscard = .game(difficulty) } else { start(difficulty, variant: variant) }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: difficulty.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(difficulty.color.gradient, in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(difficulty.title).font(.headline)
                    Text(difficulty.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if starting == .game(difficulty) {
                    ProgressView()
                } else {
                    DifficultyMeter(level: difficulty.level, color: difficulty.color)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(starting != nil)
        .accessibilityLabel(difficulty.title)
        .accessibilityHint(difficulty.subtitle)
        .accessibilityIdentifier("difficulty-\(difficulty.rawValue)")
    }

    /// The variant picked in the menu; an unknown stored id falls back to classic.
    private var variant: Variant { Variant.named(variantID) ?? .classic }

    private func start(_ difficulty: Difficulty, variant: Variant) {
        guard starting == nil else { return } // one tap, one puzzle
        starting = .game(difficulty)
        Task { begin(Game(puzzle: await stock.take(difficulty, variant: variant))) }
    }

    private func startDaily() {
        guard starting == nil else { return }
        starting = .daily
        Task { begin(Game(puzzle: await daily.take())) }
    }

    private func begin(_ game: Game) {
        try? store.save(game) // a failed save only loses the resume option
        store.updateStatistics { $0.recordStart(game.puzzle) }
        starting = nil
        saved = game
        path = [Session(game: game)]
    }

    /// Today's puzzle: start it, go on with it, or see how it went. Solved, it rests until tomorrow.
    private var dailyCard: some View {
        let plan = daily.plan
        let result = daily.todaysResult
        let isSaved = saved?.puzzle.day == daily.today
        let isWaiting = !isSaved && (starting == .daily || daily.puzzle == nil)
        let kind = plan.variant == .classic ? plan.difficulty.title : "\(plan.variant.title) · \(plan.difficulty.title)"
        let status: String = if let result {
            String(localized: "Heute gelöst in \(result.elapsed.clock)")
        } else if isSaved, let saved {
            "\(kind) · \(saved.elapsed.clock)"
        } else {
            kind
        }
        return Button {
            if isSaved, let saved {
                path = [Session(game: saved)]
            } else if saved != nil {
                pendingDiscard = .daily
            } else {
                startDaily()
            }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "calendar")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(accent.gradient, in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tagesrätsel").font(.headline)
                    Text(status).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Text("Jeden Tag ein neues Rätsel – für alle dasselbe.")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if result != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                } else if isWaiting {
                    ProgressView()
                } else {
                    Image(systemName: isSaved ? "play.circle.fill" : "chevron.right")
                        .font(isSaved ? .title2 : .headline)
                        .foregroundStyle(isSaved ? AnyShapeStyle(accent) : AnyShapeStyle(.tertiary))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        // Solved, it waits for tomorrow; while its puzzle is being made, a tap would only wait as well.
        .disabled(result != nil || starting != nil || (daily.puzzle == nil && !isSaved))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tagesrätsel")
        .accessibilityValue(status)
        .accessibilityIdentifier("daily")
    }
}

/// Four bars, filled up to the difficulty's level.
private struct DifficultyMeter: View {
    let level: Int
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...4, id: \.self) { bar in
                Capsule()
                    .fill(bar <= level ? AnyShapeStyle(color) : AnyShapeStyle(.quaternary))
                    .frame(width: 5, height: 6 + CGFloat(bar) * 4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A miniature of the saved board: givens and entries as dots, on a 3×3 box grid.
private struct BoardThumbnail: View {
    let game: Game

    var body: some View {
        Canvas { context, size in
            let step = size.width / 9
            for index in 0..<81 where game.entries.cells[index] != 0 {
                let rect = CGRect(x: CGFloat(index % 9) * step, y: CGFloat(index / 9) * step, width: step, height: step)
                    .insetBy(dx: step * 0.22, dy: step * 0.22)
                let isGiven = game.puzzle.givens.cells[index] != 0
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(isGiven ? 0.95 : 0.55)))
            }
            context.stroke(game.puzzle.variant.regionBorders(side: size.width), with: .color(.white.opacity(0.35)), lineWidth: 1)
        }
        .padding(8)
        .background(Color.white.opacity(0.15), in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Shrinks slightly while pressed, like system cards.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension Difficulty {
    var level: Int { Difficulty.allCases.firstIndex(of: self)! + 1 }

    var subtitle: String {
        switch self {
        case .easy: String(localized: "Zum Ankommen – nur einfache Schritte")
        case .medium: String(localized: "Kästen, Zeilen und Spalten im Blick")
        case .hard: String(localized: "Paare und Dreier finden")
        case .expert: String(localized: "X-Wing, Swordfish & Co.")
        }
    }

    var symbol: String {
        switch self {
        case .easy: "leaf.fill"
        case .medium: "flame.fill"
        case .hard: "bolt.fill"
        case .expert: "crown.fill"
        }
    }

    var color: Color {
        switch self {
        case .easy: .green
        case .medium: .orange
        case .hard: .pink
        case .expert: .purple
        }
    }
}

extension Game {
    /// Share of the cells to fill that are filled, 0…1.
    var progress: Double {
        let open = puzzle.givens.cells.filter { $0 == 0 }.count
        guard open > 0 else { return 1 }
        let filled = zip(puzzle.givens.cells, entries.cells).filter { $0 == 0 && $1 != 0 }.count
        return Double(filled) / Double(open)
    }
}
