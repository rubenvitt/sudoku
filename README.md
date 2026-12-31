# Sudoku

iPad- und iPhone-App für Sudoku. Auf dem iPad mit dem Apple Pencil: Ziffern und Notizen direkt in die Zellen schreiben; auf dem iPhone per Zifferntasten. Dazu unendlich viele Rätsel in vier Schwierigkeitsgraden, ein Tagesrätsel (für alle dasselbe, ohne Konto und Server), Tipp, Überprüfen und Auswertung. Der Stand wird automatisch gespeichert. Sprachen: Deutsch, Englisch, Französisch, Spanisch, Italienisch, Japanisch, Koreanisch, Niederländisch, Portugiesisch (Brasilien).

Status: bereit für den App Store, siehe [`docs/app-store.md`](docs/app-store.md). Design in [`docs/superpowers/specs`](docs/superpowers/specs), Umsetzungsplan in [`docs/superpowers/plans`](docs/superpowers/plans).

## Aufbau

| Verzeichnis | Inhalt |
|---|---|
| `Packages/SudokuEngine` | Reiner Rechenkern: Modell, Löser, Generator, Bewerter, Tipp. Tests mit `xcodebuild test -scheme SudokuEngine -destination 'platform=macOS'` (`swift test` übersetzt den String Catalog nicht, dann scheitern die Sprachtests). |
| `Sudoku` | SwiftUI-App für iPadOS und iOS 18+. |

Das Xcode-Projekt ist nicht eingecheckt, es entsteht aus `project.yml`:

```bash
brew install xcodegen
xcodegen generate && open Sudoku.xcodeproj
```

## Lizenz

MIT, siehe [LICENSE](LICENSE).
