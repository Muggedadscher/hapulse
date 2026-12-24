# Pool: Abgleich Web und App

**Seit F116 (24.12.2026) folgt das Web der App.** Was unten als Unterschied steht, war der Stand davor; was heute noch
anders ist, steht in `docs/GLEICHSTAND.md` → „Pool“.

Stand: Web `main` 4d45578 (F98). Quelle im Web: `apps/dashboard/src/pages/Pool.tsx`, `components/pool/*`,
`components/schedule/*`, `ha/pool.ts`, `packages/core/src/pool.ts`, `styles/glas/pool.css`. Entwurf mit Bildern von
Jannick am 22.12.2026 freigegeben, mit dem Zeiten-Ring und dem Zusatz „es darf nicht langweilig sein“.

| Im Web | In der App |
|---|---|
| Ohne Pool-Geräte keine Seite, kein Chip | gleich |
| Kopfkarte: Zustand der Pumpe, Grund der Automatik, Modus | gleich; dazu „Heute“ mit der Laufzeit. Die Modi stehen in der Sprache der App („Aus“ statt „Ausgeschalten“), seit F103 auch im Web |
| Pumpe nicht erreichbar | gleich (im Web seit F103): „Nicht verfügbar“; „Manuell“ und die Verwaltung sind gesperrt, der Grund steht darunter. Modus, Ziel und Zeitplan bleiben bedienbar, sie liegen in Home Assistant und nicht in der Pumpe |
| Filterzeit: Ring, Tagesziel, „Fertig bis“, was fehlt, spätester Start | gleich, Uhrzeit mit dem Feld von iOS |
| „Details“: Sonne & Akku (Ladestand, an ab, aus unter, Sonnenschwelle), Zeitplan mit Schalter | gleich, als Fenster |
| Zeiten: Tage, 24-Stunden-Ring, Zeiten dazu, weg, alle löschen | gleich; Ring `HPPeriodRing` (gleiche Regeln, `Fixtures/period-ring.json`), Uhrzeiten zusätzlich im Feld von iOS (graue Kapsel statt der großen Ziffern des Webs). Gesendet wird nur, was sich geändert hat |
| Leerer Zeitplan | gleich (seit F102 auch im Web ohne „Nächste Aktion“) |
| Manueller Lauf: Dauer wählen, Restzeit-Ring, Stoppen, Dauer für Siri und Taster | gleich, Dauer im Fenster |
| Laufzeit und Verbrauch, Tipp öffnet den Verlauf | gleich |
| Laufzeit pro Tag (14 Tage) | gleich; Finger oder Zeiger zeigen den Tag. **Anders:** ohne Lauf in 14 Tagen keine Karte |
| Verwaltung nur für Admins | gleich; „Gerät neustarten“ ist eine rote Zeile mit Rückfrage statt eines roten Knopfs |
| Chip auf der Übersicht mit Fenster | gleich |

Nur in der App: bewegtes Wasser im Kreis der laufenden Pumpe (steht bei „Bewegung reduzieren“), Ringe und Balken wachsen
beim Öffnen, Zahlen zählen, eine Zeit lässt sich am Bogen als Ganzes schieben, Haptik beim Einrasten auf fünf Minuten.

Geprüft ist die Seite im Demo-Haus und mit dem Prüf-Server; an der echten Pumpe erst im Frühling, sie ist im Winter vom Netz.
