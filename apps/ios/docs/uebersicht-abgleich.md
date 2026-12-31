# Übersicht: Abgleich Web (Glas) und App

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Stand: Nachhol-Schritt 6, Web-Stand `main` 94b8f9b. Quelle im Web: `apps/dashboard/src/pages/Home.tsx`,
`components/glas/home/*`, `components/home/*`, Regeln in `packages/core/src` (`hints.ts`, `waste.ts`).
Grundsatz: Funktionen wie im Web, Form nach iOS.

| Bereich im Web | App vor Schritt 6 | Seit Schritt 6 |
|---|---|---|
| Hinweise: Tipp öffnet, worum es geht | Liste, öffnet meist das Gerätedetail | Garage, Schlösser, Türen und Fenster öffnen ihr Fenster, die Tonne ihres; auf dem iPad nebeneinander |
| Sicherheit | fehlt | Karte; Schlösser, Garage, Fenster und Türen öffnen ihr Fenster |
| Müllabholung | Karte mit Fenster | Fenster auch aus dem Hinweis |
| Aktivität | fehlt | Karte; ein Tipp öffnet das Gerät (im Web ohne Tipp) |
| Raster mit Spalten, feste Breiten (F148) | eine Spalte | Spalten auf dem iPad, gleiche Breiten |
| Szenen, Favoriten, Räume | vorhanden | – |
| Energie (`EnergyGlas.tsx`, Regeln `glasEnergy.ts`, `energy.ts`) | fehlt | Karte wie im Web: Tag/Woche/Monat, Verbrauch mit Vergleich und PV-Ertrag, Balken Netz/Batterie/Solar mit Achse und Ø, Wert beim Antippen, Batteriezeile (Nachtrag Energie, Web-Stand `main` 2c839bc) |

Energie, was bewusst anders ist als im Web:

- **Nicht eingerichtet**: keine Karte. Das Web zeigt dann seinen Einrichtungs-Hinweis; einrichten lässt sich Energie
  in der App nicht.
- **Kein Link „Details“**: die Energie-Seite gibt es in der App noch nicht.
- **Statistik in kWh angefragt** (`units: {energy: "kWh"}`). Das Web fragt ohne Einheit; ein Zähler in Wh würde dort
  vermutlich 1000-fach zu groß erscheinen (ungeprüft, im Web nicht nachgestellt).
- **Balken wachsen nicht** beim Laden (im Web federnd nacheinander); Pfeiltasten wählen keinen Balken, VoiceOver liest
  jeden Balken einzeln. Den Satz „Pfeiltasten wählen einen Balken“ spricht die App darum nicht.
- **Mit den größten Schriften** zeigt die Woche nur jeden zweiten Tag unter den Balken und das Diagramm ist 180 statt
  132 hoch.
- **Neu laden**: einmal je Stunde 90 s nach der vollen Stunde und bei neuer Verbindung, nicht beim Herunterziehen.
- **Batterie-Fenster aus der Batteriezeile**: Ein Tipp auf die Zeile öffnet das Fenster der Batterie (Pfeil am Ende der
  Zeile). Im Web hängt es an der Energie-Seite, die es in der App noch nicht gibt. Abgleich: `batterie-abgleich.md`.

Noch nicht in der App:

- **Klima**, **Rollläden** und **aktivster Raum** als eigene Karten. Klima und Rollläden bedient man
  bis dahin auf der Raumseite und im Detail.
- **Alarm bedienen, Medien** aus den Chips: neue Schreibzugriffe, sie kommen mit eigener Prüfung bzw. mit ihren
  Seiten.
- **Kameras (Sentinel)** und der Hinweis „Kamera nimmt nicht auf“: mit der NVR-Seite. Die Zeile „Kameras“ zählt deshalb
  nur Kameras aus Home Assistant.
- **Hinweis „Heizplan fehlt“**: braucht die Abfrage, welche Räume ein Plan abdeckt.
- **Links „Details“** an den Karten: sobald es die Seiten gibt.
- **Bearbeiten** der Übersicht: seit 24.12.2026 da (Reihenfolge, Ausblenden, Chips). Größen sind seit F148 fest: jede Karte ist so hoch wie
  ihr Inhalt.

## Nachtrag 24.12.2026: Wetter, Hauptraum, Klima, Rollläden, Alarm-Fenster

Web-Stand `main` 8e8250ec (F123). Entwurf von Jannick am 24.12.2026 freigegeben („Bauen, Räume als Leiste“).

| Bereich im Web | App |
|---|---|
| Wetterzeile und Wetterfenster (`WeatherLine.tsx`, `WeatherHero.tsx`) | Zeile unter dem Titel, Fenster mit Stunden, Tagen, Sonne, Wind und weiteren Werten; Quelle wählen (Admin) |
| Hauptraum (`HeroRoomCard.tsx`, `HeroGlance.tsx`, `HeroLights.tsx`) | Karte mit Temperatur, Feuchte, allen Lichtern, Solltemperatur und Pause; auf dem iPad jedes Licht als Kreis. Wer etwas bedient, behält den Raum eine Minute |
| Klima (`GlasClimateBody.tsx`, `ClimateAllModal.tsx`) | Karte mit Ring, Raumleiste und Luftfeuchte; Fenster mit allen Thermostaten und ihrem Heizplan |
| Rollläden (`GlasBlindsBody.tsx`, `BlindsAllModal.tsx`) | Karte mit Fensterbild, Raumleiste und drei Knöpfen; Fenster mit allen Rollläden nach Räumen |
| Alarm-Chip (`AlarmModal`) | Fenster so hoch wie sein Inhalt: großes Schild mit dem Zustand, darunter die Arten als Liste wie auf der Sicherheitsseite (`AlarmPanelCard`). Mehrere Anlagen: je Name und Zustand in einer Zeile, die dringendste zuerst |

Bewusst anders:

- Fenster „Rollläden“: ein Raum mit einem einzigen Rollladen ist eine Zeile mit dem Namen des Raums, ohne Überschrift.
- Fenster „Klima“: das einzige Thermostat eines Raums zeigt die Temperatur des Raums wie die Karte, nicht seine eigene.
- Der Ring lässt sich nur am Knopf ziehen, der Rollladen nur am Griff, damit die Seite überall sonst scrollt.
- Losgelassen zeigt der Rollladen das Ziel, bis er dort angekommen ist oder nach vier Sekunden nicht losgefahren ist.
- Ziehen bewegt nur Rollläden, die eine Position annehmen; die Knöpfe bewegen alle des Raums.
- Ein Tipp auf ein Gerät in den Fenstern „Klima“ und „Rollläden“ schließt das Fenster und öffnet das Detail.

## Nachtrag 30.12.2026 (F155)

Räume und Hauptraum stehen in App und Web nicht mehr auf der Übersicht, die Kameras direkt unter den Hinweisen. Ab zwei Spalten
enden alle Spalten auf einer Linie (GLAS-DESIGN §5.4), der Titel „Müllabholung“ öffnet ein Fenster mit allen Tonnen.
