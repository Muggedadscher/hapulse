# Übersicht: Abgleich Web (Glas) und App

Stand: Nachhol-Schritt 6, Web-Stand `main` 94b8f9b. Quelle im Web: `apps/dashboard/src/pages/Home.tsx`,
`components/glas/home/*`, `components/home/*`, Regeln in `packages/core/src` (`hints.ts`, `waste.ts`).
Grundsatz: Funktionen wie im Web, Form nach iOS.

| Bereich im Web | App vor Schritt 6 | Seit Schritt 6 |
|---|---|---|
| Hinweise: Tipp öffnet, worum es geht | Liste, öffnet meist das Gerätedetail | Garage, Schlösser, Türen und Fenster öffnen ihr Fenster, die Tonne ihres; auf dem iPad nebeneinander |
| Sicherheit | fehlt | Karte; Schlösser, Garage, Fenster und Türen öffnen ihr Fenster |
| Müllabholung | Karte mit Fenster | Fenster auch aus dem Hinweis |
| Aktivität | fehlt | Karte; ein Tipp öffnet das Gerät (im Web ohne Tipp) |
| Raster mit Spalten, gespeicherte Breiten (`homeSectionSpans`) | eine Spalte | Spalten auf dem iPad, Breiten übernommen |
| Szenen, Favoriten, Räume | vorhanden | – |

Noch nicht in der App:

- **Energie**: kommt als Nächstes (Branch `claude/project-thread-rwztnp-energie`).
- **Klima**, **Rollläden** und **aktivster Raum** als eigene Karten. Klima und Rollläden bedient man
  bis dahin auf der Raumseite und im Detail.
- **Alarm bedienen, Pool, Medien** aus den Chips: neue Schreibzugriffe, sie kommen mit eigener Prüfung bzw. mit ihren
  Seiten.
- **Kameras (Sentinel)** und der Hinweis „Kamera nimmt nicht auf“: mit der NVR-Seite. Die Zeile „Kameras“ zählt deshalb
  nur Kameras aus Home Assistant.
- **Hinweis „Heizplan fehlt“**: braucht die Abfrage, welche Räume ein Plan abdeckt.
- **Links „Details“** an den Karten: sobald es die Seiten gibt.
- **Bearbeiten** der Übersicht (Reihenfolge, Breite, Ausblenden): die App schreibt `hapulse:global` noch nicht. Gespeicherte
  Höhen gelten in der App nicht, jede Karte ist so hoch wie ihr Inhalt.
