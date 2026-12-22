# Batterie-Fenster: Abgleich mit dem Web

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Web-Stand: `main` b9de3b3 (`EnergyBatteryWindow.tsx`, `EnergyBatteryHistory.tsx`, `EnergyBatteryParts.tsx`,
`EnergyBatterySocChart.tsx`, Regeln `batteryHistory.ts`, `energyFlow.ts`, `batteryDetails.ts`). Nachtrag-Liste: F87 und F80.

| Teil im Web | App | Stand |
| --- | --- | --- |
| Kopf: Ring mit Ladung, „71 %“, Zustand · Leistung · „voll um ca.“ (nur heute) · „reicht bis ca. … (morgen)“, „x von y kWh geladen“ | `BatteryHero` | gleich, Regeln mit Prüffällen (`now`, 250 Fälle) |
| Verlauf 24 Std. / 7 Tage: Linie der Ladung mit Reserve, Phasen (geladen, entladen, geruht) mit „Reserve erreicht“/„Voll“ | `BatteryHistoryGroup`, `SocChart`, `PhaseRow` | gleich, Phasen mit Prüffällen (200 Fälle), Reihe aller Batterien (40), Demo-Tage (4), Antwort lesen (60) |
| Modus: Auswahl der Betriebsart | nur Anzeige (Name und Erklärung) | **Ändern nur im Web** |
| Steuerung, Zeitplan, sofort laden/entladen | fehlt | **nur im Web** (Schreibzugriffe, eigener PR mit Prüfung) |
| Ladebereich: „Nutzbar x kWh“, Balken, Regler „Laden bis“ und „Reserve“ | Balken und beide Werte als Text | **Regler nur im Web** |

Bewusst anders:

- ~~Geöffnet aus der Batteriezeile der Energie-Karte~~: seit der Energie-Seite (Teil 1) öffnet es wie im Web „Details“
  an der Batterie-Karte der Seite, die Batteriezeile der Übersicht zeigt nur noch an (ohne Pfeil). „Details“ steht wie im
  Web nur da, wo es Modus, Ladegrenze oder Reserve gibt.
- **Diagramm mit Swift Charts**: die Linie wird nicht wie im Web vereinfacht (Toleranz 1,5 px), die Punkte sind die
  gleichen (jeder 5. bzw. 20. je Minute). Achsen-Beschriftung über Swift Charts, Stunden und Wochentage wie im Web.
- **Uhrzeit „8:00 AM“** mit normalem Leerzeichen, wie Node es in den Prüffällen schreibt. Ob Safari dort ein schmales
  Leerzeichen setzt, ist ungeprüft.
- **Das Fenster gehört der Seite** wie das Tonnen-Fenster: es bleibt offen, wenn die Karte neu aufgebaut wird, und geht
  zu, wenn die Seite wechselt.

Ungeprüft:

- Gegen eine echte Batterie und ein echtes Home Assistant ist das Fenster noch nicht gelaufen, nur gegen das Demo.
- Mehrere Batterien zusammen sind nur über die Prüffälle abgedeckt, nicht im Bild.
- Die Tagesnamen älterer Tage im Verlauf („Mo., 14.12.“) haben keine Prüffälle; „Heute“ und „Gestern“ sind geprüft.
- Das Lesen der Home-Assistant-Antwort ist gegen `parseNumericHistory` geprüft (60 Fälle), aber nicht gegen eine echte
  Antwort.
