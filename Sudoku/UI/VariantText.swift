import SudokuEngine

extension Variant {
    var title: String {
        switch id {
        case "diagonal": String(localized: "Diagonal")
        case "windoku": String(localized: "Windoku")
        case "jigsaw": String(localized: "Jigsaw")
        case "killer": String(localized: "Killer")
        case "thermo": String(localized: "Thermo")
        case "kropki": String(localized: "Kropki")
        case "arrow": String(localized: "Arrow")
        case "sandwich": String(localized: "Sandwich")
        default: String(localized: "Klassisch")
        }
    }

    /// The extra rule on top of rows, columns and boxes, as the menu explains it.
    var rule: String {
        switch id {
        case "diagonal": String(localized: "Auch beide Diagonalen enthalten 1 bis 9.")
        case "windoku": String(localized: "Auch die vier grauen Fenster enthalten 1 bis 9.")
        case "jigsaw": String(localized: "Statt Kästen gibt es neun verwinkelte Gebiete, jedes enthält 1 bis 9.")
        case "killer": String(localized: "Die Ziffern jedes Käfigs ergeben seine kleine Zahl und wiederholen sich darin nicht.")
        case "thermo": String(localized: "Auf jedem Thermometer steigen die Ziffern vom Kolben aus an.")
        case "kropki": String(localized: "Am weißen Punkt folgen zwei Ziffern aufeinander, am schwarzen ist eine doppelt so groß wie die andere. Nicht jedes solche Paar hat einen Punkt.")
        case "arrow": String(localized: "Die Ziffern auf jedem Pfeil ergeben zusammen die Ziffer in seinem Kreis. Auf einem Pfeil dürfen sich Ziffern wiederholen, wo Zeile, Spalte und Kasten es erlauben.")
        case "sandwich": String(localized: "Die Zahl am Rand nennt die Summe der Ziffern zwischen der 1 und der 9 dieser Zeile oder Spalte.")
        default: String(localized: "Jede Zeile, Spalte und jeder Kasten enthält 1 bis 9.")
        }
    }
}

extension Puzzle {
    /// "Schwer", or "Diagonal · Schwer" for every variant but the classic one, and "Tagesrätsel · Schwer" for a daily puzzle.
    var label: String {
        let kind = variant == .classic ? difficulty.title : "\(variant.title) · \(difficulty.title)"
        return day == nil ? kind : String(localized: "Tagesrätsel · \(kind)")
    }
}
