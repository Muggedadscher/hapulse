# Seite „System“: Web gegen App (22.12.2026)

**Seit F112 folgt das Web der App**; die Tabelle zeigt den Stand davor. Die Regeln stehen in
`packages/core/src/systemPage.ts`, die Prüffälle der App kommen daraus.

Vorlage: `apps/dashboard/src/pages/System.tsx`, `components/system/*`, Web-Stand F98. Aufbau und Bedienung nach Apple
(Batterien-Widget, Einstellungen → Batterie, Kategorie-Seiten in Home), Aussehen aus HAPulse.

| Web | App |
|---|---|
| Tafel: Zustand, Ringe für CPU, RAM und Speicher, gelb ab 75 % (CPU) bzw. 80 %, rot ab 90 % | gleich, dazu die Version von Home Assistant; ein Tipp auf einen Ring öffnet den Verlauf |
| Hinweise „N schwache Batterien“ und „N nicht verfügbar“ | gleich, als Zeilen, die zur Liste führen |
| Aktivität: 5 letzte Änderungen | 5 auf dem iPhone, bis zu 10 auf dem iPad, dahinter bis zu 50 nach Tagen |
| Systemmonitor: alle Werte | gleich, ohne die drei Werte der Ringe (nur solange die Tafel sichtbar ist) |
| Batterien: alle, niedrigste zuerst, Farben ab 10, 25 und 50 % | gleiche Farben; 5 bzw. 10 niedrigste, alle auf der Unterseite |
| Tipp auf einen Wert öffnet das Detail | gleich; bei Batterien das Fenster mit dem halben Jahr, das Gerät liegt dahinter |
| Reihenfolge, Breite, ausgeblendet, am Telefon ausgeblendet | werden gelesen |
| Bearbeiten (nur Admins): Reihenfolge, S/M/L, ausblenden, am Telefon ausblenden | gleich, dazu Karten ziehen; das Fenster „⋯“ (Spalten 1–4, Höhe begrenzen) fehlt wie auf der Energieseite |

Was bewusst anders ist:

- **CPU, RAM und Speicher einmal** statt in Tafel und Systemmonitor.
- **Batterien ohne Wert** stehen da („ohne Meldung“), gerade die sind oft leer. Das Web nennt sie seit F109 auch: eine Zeile
  unter der Liste, die ein Fenster mit den Namen öffnet.
- **Gerätename statt Sensorname**, der Raum darunter nur, wenn er nicht schon im Namen steckt.
- **Unterseite „Nicht verfügbar“**: Geräte in Räumen, die ganz oder teilweise ausgefallen sind, und der Rest nach
  Integration. Ohne „seit wann“: Home Assistant setzt die Zeit bei jedem Neustart zurück.
- **„Verliert schnell“** (`BatteryTrend.fastDrop`): mindestens 15 Prozentpunkte in 8 Wochen, keine Geräte, die man lädt.
- **Letzter Start in Worten**, IP-Adressen ganz (das Web schneidet sie auf die erste Zahl).
- **Aktivität ohne Schalter mit Sonderzuständen** (ein Zeitplan meldet „triggered“ und stünde sonst als „Ausgeschaltet“
  da), dafür mit Symbol und „Jetzt“, „Gestern“ oder Datum.
- **Reihenfolge ohne eigene Einstellung**: in Spalten stehen Tafel und Systemmonitor untereinander, jede Karte ist eine
  Spalte breit (im Web zwei). Wer die Seite bearbeitet, speichert die Reihenfolge, die er sieht, für alle.

Beim Öffnen zeichnen sich die Ringe, neue Änderungen schieben sich oben ein und leuchten kurz; mit „Bewegung
reduzieren“ steht alles sofort da.
