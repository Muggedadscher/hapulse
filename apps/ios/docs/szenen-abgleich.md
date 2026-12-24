# Szenen: Abgleich Web und App

Stand: Web-Stand `main` cb77695 (F105). Quelle im Web: `apps/dashboard/src/pages/Scenes.tsx`,
`components/glas/tafel/ScenesTafel.tsx`, `components/scenes/*`. Entwurf mit Bildern von Jannick freigegeben am 22.12.2026
(„Szenen oben“). Grundsatz: Funktionen wie im Web, Form nach iOS.

| Im Web | In der App |
|---|---|
| Tafel: zuletzt genutzte Szene mit Zeit; Szenen, heute genutzt, Räume | gleich (`ScenesPage.usage`, Prüffälle `scenesPage.json`); dazu ihr Symbol in ihrer Farbe, ihr Raum und „Aktiv“. Die drei Zahlen ohne Symbole, damit sie am iPhone in eine Zeile passen |
| Je Raum ein Abschnitt mit Symbol, Name, Anzahl; „Allgemein“ am Ende | gleich; die Überschrift öffnet den Raum, Zurück führt wieder zu den Szenen. Kacheln wie auf der Übersicht, im Web auf breiten Fenstern Kacheln in einer Karte. Auf dem iPad hochkant zwei Spalten, quer drei (`ScenesPage.minColumnWidth`), je Spalte zwei Kacheln; passt ein langes Wort nicht hinein, eine (`ScenesPage.tileColumns`) |
| Tipp löst die Szene aus | gleich (`scene.turn_on`). Der Ring läuft einmal um das Symbol, dann füllt sich die Farbe, spürbares „Erledigt“ erst nach der Antwort von Home Assistant; das Web hat den Ring nur auf der Übersicht |
| „Aktiv“ und Zahl der Geräte nur auf der Übersicht | auch hier |
| Langes Drücken nur auf Übersicht und Raum | auch hier: Aktivieren, Details, Favorit, Raum |
| Letzte Aktivität: höchstens acht Szenen mit Raum und Zeit, darüber „n heute genutzt“ | gleich, ein Tipp öffnet die Details; die Zahl steht nur in der Tafel. Bei nur einer Szene entfällt die Liste, sie würde die Tafel wiederholen |
| Der eigene Name, sonst der aus Home Assistant; Symbol und Farbe folgen immer dem aus Home Assistant | gleich; ohne den Raumnamen, der daneben steht (wie auf der Raumseite), ein eigener Name bleibt ganz |
| „Vor 531T“ | nach einer Woche das Datum |
| Nicht erreichbare Szene sieht normal aus | blass, „Nicht verfügbar“, kein Auslösen, auch auf Übersicht und Raumseite |
| Ohne Szenen eine Tafel mit Nullen | Hinweis „Noch keine Szenen“ |
| Reihenfolge, Breite, Ausblenden (`sceneSection*`) | wird gelesen; ohne eigene Breite geht die Tafel über die ganze Zeile (Web: zwei Spalten) und die Aktivität nimmt eine von drei Spalten |
| Bearbeiten (nur Admins): Reihenfolge, S/M/L, ausblenden, am Telefon ausblenden | gleich, dazu Karten ziehen; Szenen lassen sich dabei nicht auslösen; das Fenster „⋯“ (Spalten 1–4, Höhe begrenzen) **fehlt** |

Reihenfolge der Szenen in einem Raum: im Web die von Home Assistant, in der App nach Entitäts-Id (die App kennt keine).
Ein Symbol, das in Home Assistant selbst an der Szene steht, zeigen Web und App nicht: die App liefert nur ausgewählte
Symbole mit.

„Aktiv“ ist eine Schätzung (`ActiveScenes`): Home Assistant kennt keine aktive Szene, die Zeit an der Szene ist alles.
Scheitert ein Gerät erst beim Ausführen, meldet die App den Fehler, „Aktiv“ und „heute genutzt“ können trotzdem erscheinen
(im Web ebenso). Das Demo-Haus verschiebt die Zeiten
der Szenen auf heute und hält nur die letzte für aktiv.
