# App-Store-Veröffentlichung

Was im Repo vorbereitet ist und was nur in App Store Connect geht.

## Im Repo

| Was | Wo |
|---|---|
| App-Icon hell, dunkel, getönt | `Sudoku/Assets.xcassets/AppIcon.appiconset`, Quellen in `design/` |
| Version (`MARKETING_VERSION`), Kategorie Rätselspiele | `project.yml` |
| Datenschutz-Manifest (keine Daten, kein Tracking; Gründe für Dateidatum und UserDefaults) | `Sudoku/PrivacyInfo.xcprivacy` |
| iCloud-Schlüsselwertspeicher für Spiel, Statistik, gelöste Tagesrätsel und Übungen (bleibt „Keine Daten erhoben“, Apple gleicht ab, der Entwickler sieht nichts) | `Sudoku/Sudoku.entitlements`, `Sudoku/Persistence/Cloud.swift` |
| Exportkontrolle: keine Verschlüsselung | `ITSAppUsesNonExemptEncryption = NO` in `project.yml` |
| Texte Deutsch, Englisch, Französisch, Spanisch, Italienisch, Japanisch, Koreanisch, Niederländisch, Portugiesisch (Brasilien) (Name, Untertitel, Beschreibung, Schlüsselwörter, Werbetext, URLs) | `fastlane/metadata/de-DE`, `en-US`, `fr-FR`, `es-ES`, `it`, `ja`, `ko`, `nl-NL`, `pt-BR` |
| App-Texte in denselben neun Sprachen (String Catalogs) | `Sudoku/Localizable.xcstrings`, `Sudoku/InfoPlist.xcstrings`, Tipp-Texte in `Packages/SudokuEngine/Sources/SudokuEngine/Localizable.xcstrings` |
| Notiz an das Prüfteam | `fastlane/metadata/review_information/notes.txt` |
| Screenshots 6,9″ iPhone und 13″ iPad, je Sprache | Workflow **Screenshots**, läuft auch im Workflow **App Store** mit |
| Build | Workflow **TestFlight** bei jedem Push auf `main` |
| Texte und Screenshots hochladen, optional einreichen | Workflow **App Store** (von Hand starten, nur auf `main`) |
| Freigegebene Version veröffentlichen | Workflow **Release** (von Hand starten, nur auf `main`) |

## Workflow „App Store"

Startet unter *Actions → App Store → Run workflow* auf `main`:

- **Ohne Eingaben:** macht frische Screenshots und lädt sie mit allen Texten und der Prüfnotiz hoch (`fastlane metadata`). Nichts wird eingereicht.
- **`submit` = `einreichen`:** wie oben, hängt zusätzlich den neuesten verarbeiteten TestFlight-Build an (oder den aus `build_number`) und reicht die Version aus `project.yml` zur Prüfung ein (`fastlane submit`). Nach der Freigabe durch Apple wird die App **nicht** automatisch veröffentlicht; das geschieht von Hand in App Store Connect.
- **`screenshots` aus:** überspringt die Screenshots und behält die in App Store Connect. Hilft, wenn Apple beim Verarbeiten der Bilder hängt und der Upload ins Zeitlimit läuft.

Kontakt für das Prüfteam (Pflicht beim Einreichen, bleibt aus dem öffentlichen Repo heraus), unter *Settings → Secrets and variables → Actions*:

| Name | Art |
|---|---|
| `REVIEW_FIRST_NAME`, `REVIEW_LAST_NAME`, `REVIEW_EMAIL` | Variable |
| `REVIEW_PHONE` | Secret, mit Ländervorwahl, z. B. `+49 …` |

Wer die Felder lieber direkt in App Store Connect pflegt, lässt sie leer; die Lane überschreibt dann nur die Notiz.

## In App Store Connect (einmalig, nur im Browser)

Diese Angaben gibt es nicht über den API-Schlüssel:

1. **App-Datenschutz:** „Keine Daten erhoben" auswählen und veröffentlichen. Datenschutz-URL ist schon in den Texten (`PRIVACY.md`, Repo ist öffentlich).
2. **Altersfreigabe:** Fragebogen überall mit „Nein" bzw. „Keine" → 4+.
3. **Vertrag für bezahlte Apps:** unter *Business* (früher „Verträge, Steuern und Bankverbindungen") den Paid Apps Agreement annehmen, Bankkonto und Steuerformulare (W-8BEN für Deutschland) eintragen. Ohne aktiven Vertrag lässt sich kein Preis über 0 € setzen.
4. **Preis und Verfügbarkeit:** Grundpreis 1,49 € (Deutschland als Basisland, die anderen Länder rechnet Apple um), Länder wählen. Einmalkauf, keine In-App-Käufe.
5. **Name prüfen.** In App Store Connect heißt die App „Griffel Sudoku" (`name.txt` muss dazu passen, sonst benennt der Upload sie um). Auf dem Homescreen heißt die App weiter „Sudoku".
6. Danach Workflow **App Store** mit `submit` = `einreichen` starten, nach der Freigabe **Version veröffentlichen**.

## Hinweise für die Prüfung

Kein Login, keine Demo-Daten nötig. Die Notiz an das Prüfteam steht in `fastlane/metadata/review_information/notes.txt` und wird mit hochgeladen.

## Updates

1. `MARKETING_VERSION` in `project.yml` erhöhen und `fastlane/metadata/*/release_notes.txt` („Neuigkeiten") neu schreiben.
2. Mergen: Der Workflow **TestFlight** baut die neue Version.
3. Workflow **App Store** mit `submit` = `einreichen` starten; er legt die Version in App Store Connect an, falls sie fehlt, und nimmt den neuesten Build.
4. Nach Apples Freigabe veröffentlichen: Workflow **Release** mit `confirm` = `veröffentlichen` starten (oder in App Store Connect auf „Veröffentlichen“). Er bricht ab, wenn die Version aus `project.yml` noch nicht freigegeben oder schon veröffentlicht ist. Ist `main` schon auf die nächste Version gesprungen, die freigegebene Version in `version` eintragen (z. B. `1.3`).

## Sprachen

Entwicklungssprache ist Deutsch: Die Schlüssel in den String Catalogs sind die deutschen Texte im Code. Übersetzt sind Englisch, Französisch, Spanisch, Italienisch, Japanisch, Koreanisch, Niederländisch und Portugiesisch (Brasilien).

- **Neuer oder geänderter Text:** In Xcode bauen, dann füllt Xcode den Katalog mit dem neuen Schlüssel; die Übersetzungen im Katalog-Editor ergänzen. Fehlt eine Übersetzung, zeigt die App den deutschen Text.
- **Tipp-Texte** setzt der Rechenkern aus Bausteinen zusammen (Zeile, Kasten, Ziffernliste). Die Engine-Tests (in CI per `xcodebuild`, weil `swift test` den Katalog nicht übersetzt) prüfen für jede Sprache, dass jeder Tipp ein ganzer Satz ohne leere Platzhalter ist.
- **Neue Sprache:** in allen drei Katalogen ergänzen, `fastlane/metadata/<locale>` anlegen und die Sprache in `.github/workflows/screenshots.yml` (`LANGUAGES`) und `.github/workflows/app-store.yml` (Zuordnung zur App-Store-Locale) eintragen, außerdem in `SudokuUITests/SmokeTests.swift` (Locale für den Screenshot-Start) und in `GraderTests.assertTranslated`.
- UI-Tests starten die App immer auf Deutsch; nur der Screenshot-Test läuft je Sprache und findet die Bedienelemente über `accessibilityIdentifier`.
