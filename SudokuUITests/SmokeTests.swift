import XCTest
import UIKit

final class SmokeTests: XCTestCase {
    @MainActor
    func testAppLaunches() {
        let app = launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    /// Menu → technique list → technique page with its example → an exercise, solved by asking for all help.
    @MainActor
    func testPracticeAnExercise() {
        let app = launch(["-uiTestFixedPuzzle"])
        scrollTo(app.buttons["practice"], in: app).tap()
        app.buttons["technique-nakedSingle"].tap()
        scrollTo(app.buttons["show-step"], in: app).tap()
        scrollTo(app.buttons["try"], in: app).tap()
        let hint = app.buttons["hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        for _ in 0..<4 { hint.tap() }
        let next = app.buttons["next-exercise"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "the fourth help shows the solution")
        next.tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertFalse(next.exists, "a fresh exercise")
    }

    /// Menu → today's puzzle → back: the card then goes on with it instead of starting it again.
    @MainActor
    func testDailyPuzzleStartsAndContinues() {
        let app = launch(["-uiTestFixedPuzzle"])
        let card = app.buttons["daily"]
        scrollTo(card, in: app).tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, leer"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Sudoku"].tap()
        XCTAssertTrue(scrollTo(card, in: app).waitForExistence(timeout: 5))
        XCTAssertTrue((card.value as? String)?.hasPrefix("Leicht · ") == true, "the card shows the running game")
        card.tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, leer"].waitForExistence(timeout: 5), "no discard question")
    }

    /// Swipes up until `element` can be tapped, for screens taller than the device.
    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        return element
    }

    @MainActor
    func testStartGameEnterDigitAndCheck() {
        let app = launch(["-uiTestFixedPuzzle"])
        app.buttons["Leicht"].tap()
        app.buttons["Zeile 1, Spalte 3, leer"].tap()
        app.buttons["Ziffer 9"].tap()           // bekannt falsch im Fixture
        app.buttons["Überprüfen"].tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, 9, falsch"].exists)
        XCTAssertTrue(app.buttons["1 Fehler markiert."].exists)
    }

    /// Plays the fixed puzzle to the end, through portrait and (on iPad) landscape, and starts the next game.
    @MainActor
    func testPlayThroughToResultAndNewGame() {
        let givens = Array("53..7....6..195....98....6.8...6...34..8.3..17...2...6.6....28....419..5....8..79")
        let solution = Array("534678912672195348198342567859761423426853791713924856961537284287419635345286179")
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(["-uiTestFixedPuzzle"])
        app.buttons["Leicht"].tap()

        app.buttons["Zeile 1, Spalte 3, leer"].tap()
        app.buttons["Notizen"].tap()
        for digit in [1, 2, 4] { app.buttons["Ziffer \(digit)"].tap() }
        app.buttons["Notizen"].tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, leer, Notizen 1, 2, 4"].exists)
        let cornerCell = app.buttons["Zeile 9, Spalte 9, 9, vorgegeben"]
        let frameWithoutBanner = cornerCell.frame
        app.buttons["Tipp"].tap()
        sleep(1) // let the banner transition finish before the screenshot
        XCTAssertEqual(cornerCell.frame, frameWithoutBanner) // the hint banner must not resize the grid
        attachScreenshot("Spiel Hochformat")

        let lastEmpty = givens.lastIndex(of: ".")!
        for (index, given) in givens.enumerated() where given == "." {
            if index == 40 && UIDevice.current.userInterfaceIdiom == .pad { // the iPhone stays in portrait
                let portraitFrame = cornerCell.frame
                XCUIDevice.shared.orientation = .landscapeLeft
                waitUntilSettled(cornerCell, awayFrom: portraitFrame) // taps during the rotation hit stale cell frames
            }
            if index == 50 && UIDevice.current.userInterfaceIdiom == .pad { attachScreenshot("Spiel Querformat") }
            let cell = "Zeile \(index / 9 + 1), Spalte \(index % 9 + 1)"
            let notes = index == 2 ? ", Notizen 1, 2, 4" : "" // the cell noted above
            let button = app.buttons["\(cell), leer\(notes)"]
            if !button.isSelected { button.tap() } // tapping the selected cell again would clear the selection
            app.buttons["Ziffer \(solution[index])"].tap()
            if index != lastEmpty { // the last entry ends the game and replaces the grid with the result
                XCTAssertTrue(app.buttons["\(cell), \(solution[index])"].waitForExistence(timeout: 5),
                              "\(cell) does not show \(solution[index]); a cell or digit tap was missed")
            }
        }

        XCTAssertTrue(app.buttons["Neues Spiel"].waitForExistence(timeout: 5))
        attachScreenshot("Auswertung")
        app.buttons["Neues Spiel"].tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, leer"].waitForExistence(timeout: 5))
    }

    /// App Store screenshots. Skipped in normal runs; the Screenshots workflow sets SCREENSHOTS=1 and one
    /// SCREENSHOT_LANGUAGE per run. Finds everything by identifier, so it works in every language.
    @MainActor
    func testAppStoreScreenshots() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["SCREENSHOTS"] == "1", "only for the Screenshots workflow")
        let givens = Array("53..7....6..195....98....6.8...6...34..8.3..17...2...6.6....28....419..5....8..79")
        let solution = Array("534678912672195348198342567859761423426853791713924856961537284287419635345286179")
        let empty = givens.indices.filter { givens[$0] == "." }
        let language = environment["SCREENSHOT_LANGUAGE"] ?? "de"
        XCUIDevice.shared.orientation = .portrait

        // The variants new in 1.4, each in a fresh launch with an empty store.
        variantScreenshot("killer", "2-Killer", language: language, solution: solution,
                          fill: [0, 9, 10, 1, 2, 3, 4, 13, 14, 22, 23, 12, 21, 18, 27, 19, 28, 36, 37, 38], select: 31)
        let jigsawGivens = Array(JigsawFixture.givens)
        variantScreenshot("jigsaw", "3-Jigsaw", language: language, solution: Array(JigsawFixture.solution),
                          fill: jigsawGivens.indices.filter { jigsawGivens[$0] == "." }.prefix(18), select: 40)

        let app = launch(["-uiTestFixedPuzzle"], language: language)
        pickVariant("classic", in: app) // the app remembers the last variant across launches
        app.buttons["difficulty-easy"].tap()

        func cell(_ index: Int) -> XCUIElement { app.buttons["cell-\(index)"] }
        func fill(_ indices: some Sequence<Int>) {
            for index in indices {
                cell(index).tap()
                app.buttons["digit-\(solution[index])"].tap()
            }
        }

        fill(empty.prefix(24))
        app.buttons["notes"].tap()
        for index in empty.dropFirst(26).prefix(6) {
            cell(index).tap()
            let digit = Int(String(solution[index]))!
            for note in Set([digit, digit % 9 + 1]).sorted() { app.buttons["digit-\(note)"].tap() }
        }
        app.buttons["notes"].tap()
        cell(0).tap() // the given 5: highlights every 5
        attachScreenshot("1-Spiel")

        app.buttons["hint"].tap() // names the technique
        app.buttons["hint"].tap() // shows the step
        sleep(1)
        attachScreenshot("4-Tipp")

        app.navigationBars.buttons["Sudoku"].tap()
        XCTAssertTrue(app.buttons["continue"].waitForExistence(timeout: 5))
        attachScreenshot("5-Menü")

        app.buttons["continue"].tap()
        fill(empty.dropFirst(24))
        XCTAssertTrue(app.buttons["newGame"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot("6-Auswertung")
    }

    /// Starts an easy game of the variant `id`, enters the solution's digit in the cells `fill`, selects `select`,
    /// takes the screenshot `name` and quits.
    @MainActor
    private func variantScreenshot(_ id: String, _ name: String, language: String, solution: [Character],
                                   fill: some Sequence<Int>, select: Int) {
        let app = launch(["-uiTestFixedPuzzle"], language: language)
        pickVariant(id, in: app)
        app.buttons["difficulty-easy"].tap()
        for index in fill {
            app.buttons["cell-\(index)"].tap()
            app.buttons["digit-\(solution[index])"].tap()
        }
        app.buttons["cell-\(select)"].tap()
        attachScreenshot(name)
        app.terminate()
    }

    /// Opens the variant sheet from the menu and picks the variant `id`, which closes the sheet again.
    @MainActor
    private func pickVariant(_ id: String, in app: XCUIApplication) {
        let card = app.buttons["variant"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let tile = app.buttons["variant-\(id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        XCTAssertTrue(tile.waitForNonExistence(timeout: 5), "the variant sheet did not close")
    }

    /// The app in `language`; German by default, which the labels in these tests are written in.
    @MainActor
    private func launch(_ arguments: [String] = [], language: String = "de") -> XCUIApplication {
        let locales = ["de": "de_DE", "en": "en_US", "fr": "fr_FR", "es": "es_ES", "it": "it_IT",
                       "ja": "ja_JP", "ko": "ko_KR", "nl": "nl_NL", "pt-BR": "pt_BR"]
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locales[language] ?? "de_DE"]
            + arguments
        app.launch()
        return app
    }

    /// Polls until the element has left `oldFrame` and its frame stays the same between two samples.
    @MainActor
    private func waitUntilSettled(_ element: XCUIElement, awayFrom oldFrame: CGRect, timeout: TimeInterval = 10) {
        var previous = oldFrame
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            usleep(300_000)
            let current = element.frame
            if current != oldFrame && current == previous { return }
            previous = current
        }
        XCTFail("\(element) did not settle in a new frame within \(timeout) s")
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The first hint names the technique and leads into the practice room; the second shows the step.
    @MainActor
    func testStagedHintOpensThePracticePage() {
        let app = launch(["-uiTestFixedPuzzle"])
        app.buttons["Leicht"].tap()
        app.buttons["hint"].tap()
        let announcement = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Hier hilft'")).firstMatch
        XCTAssertTrue(announcement.waitForExistence(timeout: 5), "the first hint names the technique")
        let practise = app.buttons["practiseTechnique"]
        XCTAssertTrue(practise.waitForExistence(timeout: 5))
        practise.tap()
        XCTAssertTrue(app.buttons["try"].waitForExistence(timeout: 5), "the technique page did not open")
        app.buttons["backToGame"].tap()
        XCTAssertTrue(app.buttons["try"].waitForNonExistence(timeout: 5))
        app.buttons["hint"].tap()
        XCTAssertTrue(announcement.waitForNonExistence(timeout: 5), "the second hint shows the step")
        XCTAssertTrue(app.buttons["practiseTechnique"].exists)
    }

    /// Arrow and Sandwich games show their arrows and sums to VoiceOver and take digits like any other.
    @MainActor
    func testArrowAndSandwichGames() {
        var app = launch(["-uiTestFixedPuzzle"])
        pickVariant("arrow", in: app)
        app.buttons["difficulty-easy"].tap()
        let circle = app.buttons["Zeile 1, Spalte 4, leer, Pfeilkreis, Pfeil mit 2 Feldern, weiter in Zeile 1, Spalte 3"]
        XCTAssertTrue(circle.waitForExistence(timeout: 5))
        circle.tap()
        app.buttons["Ziffer 6"].tap()
        XCTAssertTrue(app.buttons["cell-3"].label.hasPrefix("Zeile 1, Spalte 4, 6, Pfeilkreis"), app.buttons["cell-3"].label)
        XCTAssertTrue(app.buttons["cell-2"].label.contains("Pfeil, Feld 1 von 2, Kreis in Zeile 1, Spalte 4"),
                      app.buttons["cell-2"].label)

        // A fresh launch starts with an empty store, so the new game needs no discarding.
        app.terminate()
        app = launch(["-uiTestFixedPuzzle"])
        pickVariant("sandwich", in: app)
        app.buttons["difficulty-easy"].tap()
        XCTAssertTrue(app.staticTexts["Sandwich-Summe Zeile 4: 13"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sandwich-Summe Spalte 7: 35"].exists)
        app.buttons["Zeile 1, Spalte 3, leer"].tap()
        app.buttons["Ziffer 4"].tap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, 4"].waitForExistence(timeout: 5), "the grid takes taps inside the sums")
        attachScreenshot("Sandwich")

        // The app remembers the variant, and the other tests start classic games.
        app.terminate()
        app = launch(["-uiTestFixedPuzzle"])
        pickVariant("classic", in: app)
    }

    /// The statistics start empty and count a started game.
    @MainActor
    func testStatisticsCountAStartedGame() {
        let app = launch(["-uiTestFixedPuzzle"])
        app.buttons["statistics"].tap()
        XCTAssertTrue(app.staticTexts["Noch keine Statistik"].waitForExistence(timeout: 5))
        app.buttons["Fertig"].tap()
        pickVariant("classic", in: app) // also checks that the variant card and tiles carry their identifiers
        app.buttons["difficulty-easy"].tap()
        XCTAssertTrue(app.buttons["cell-2"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Sudoku"].tap()
        app.buttons["statistics"].tap()
        let row = app.descendants(matching: .any)["statistics-easy"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("0 von 1 gelöst"), row.label)
    }

    @MainActor
    func testTwoFingerTapUndoes() {
        let app = launch(["-uiTestFixedPuzzle"])
        app.buttons["Leicht"].tap()
        app.buttons["Zeile 1, Spalte 3, leer"].tap()
        app.buttons["Ziffer 4"].tap()
        app.buttons["Zeile 1, Spalte 3, 4"].twoFingerTap()
        XCTAssertTrue(app.buttons["Zeile 1, Spalte 3, leer"].waitForExistence(timeout: 2))
    }
}

/// The Jigsaw puzzle of `UITestFixtures.jigsaw` in the app, which the UI tests can't import.
private enum JigsawFixture {
    static let givens = "61...832...9.2....18.6...7.....3529........4..94.6.1....18.2.5.2..41.....7.3.6.12"
    static let solution = "617958324359724861182643579748135296923581647594267138461872953236419785875396412"
}
