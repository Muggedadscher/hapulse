# Raumseite: Abgleich Web (Glas) und App

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Stand: Nachhol-Schritt 4, Web-Stand `main` 837ad2f. Quelle im Web: `apps/dashboard/src/pages/Room.tsx`,
`components/home/HeroRoomCard.tsx`, `components/cards/*`, `components/heating/*`.
Grundsatz: Funktionen wie im Web, Form nach iOS. Kacheln zeigen Name und Zustand, bedient wird im Detail.

| Funktion im Web | App vor Schritt 4 | Seit Schritt 4 |
|---|---|---|
| Abschnitte, Reihenfolge, ausgeblendete Geräte, Garage getrennt | vorhanden | – |
| Temperatur und Luftfeuchte des Raums, Tipp öffnet die Quelle | fehlt | Zeile unter dem Titel |
| Alle Lichter des Raums an/aus | fehlt | im Kopf des Abschnitts „Licht“ |
| Sollwert −/+ auf der Seite | fehlt | Thermostat-Karte im Abschnitt „Klima“ |
| Wiedergabe/Pause | fehlt | im Detail |
| Bedienung je Gerät (Klima, Luftfeuchte, Rollladen, Garage, Schloss, Medien, Sauger, Lichtfarbe) | nur Schalter und Helligkeit | im Detail |
| Heizplan: Karte, Schalter mit Rückfrage, Komfort/Eco, Zeiten | fehlt | Karte und Fenster |
| Heizplan: Zeiten ändern | fehlt | eigene Seite im Fenster, Ring und Uhrzeitfelder von iOS |
| Eigene Namen (`entityOverrides`) | fehlt | ja |
| Nicht erreichbare Geräte gedämpft | fehlt | ja |
| Wörter und Farben der Kontakte und Melder (offen, nass, erkannt …) | Wort von Home Assistant | Farbe nach Geräteklasse |
| Leerer Raum, Raum nicht gefunden | fehlt | ja |

Nicht in Schritt 4:

- **Bearbeiten** (Reihenfolge, Breite, Ausblenden, Temperaturquelle): die App schreibt `hapulse:global` noch nicht.
- **Heizplan einrichten** (nur Admins): braucht die REST-Schnittstelle und die Blueprint-Suche, beides fehlt im Kit.
- **Kamerabilder** (Sentinel und Home Assistant): es gibt noch keine Kameraseite, zu der ein Tipp führt, und im Demo-Haus
  kein Bild zum Prüfen.

## Nachtrag 30.12.2026 (F155)

Ab zwei Spalten reicht jede Kachelreihe von Rand zu Rand, kleine Abschnitte teilen sich eine Reihe (GLAS-DESIGN §5.4,
`RoomGrid.swift`, im Web `roomGrid.ts`).
