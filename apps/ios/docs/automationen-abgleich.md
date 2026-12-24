# Seite „Automationen“: Web gegen App (22.12.2026)

Vorlage: `apps/dashboard/src/pages/Automations.tsx`, `components/automation/*`, `ha/automationCategories.ts`, Web-Stand
F98. Aufbau nach Apple Home (Reiter „Automation“: Liste nach Gruppen, Tippen öffnet die Automation mit ihrem Schalter),
Tagesbalken nach Apple Einstellungen → Batterie (Balken antippen zeigt die Stunde), Aussehen aus HAPulse.

| Web | App |
|---|---|
| Tafel: zuletzt ausgeführt, wann; Automationen, aktiv, deaktiviert, Kategorien | gleich |
| Suche in Name, Entität und Kategorie | gleich, Suchfeld von iOS |
| Filter Raum und Kategorie | gleich, in einem Menü oben rechts wie bei „Geräte“ |
| Letzte Aktivität (die 8 zuletzt gelaufenen) | 5 Zeilen, der ganze Tag unter „Alle“ |
| Kategorien mit „aktiv/gesamt“ | gleich, in Worten: „12 aktiv“ oder „5 von 7 aktiv“ |
| Zeile: Name, letzter Lauf, Schalter ohne Rückfrage, deaktiviert blasser | gleich |
| Kein Treffer, noch nie gelaufen | gleich, dazu „Filter zurücksetzen“ |
| Gespeicherte Reihenfolge und ausgeblendete Karten (auch „nur auf dem Handy“) | gleich |
| Bearbeiten (nur Admins): Reihenfolge, S/M/L, ausblenden, am Telefon ausblenden | gleich, dazu Karten ziehen; das Fenster „⋯“ (Spalten 1–4, Höhe begrenzen) fehlt wie auf den anderen Seiten |

**Seit F114 (24.12.2026) folgt das Web der App.** Was unten als Unterschied steht, war der Stand davor; was heute noch
anders ist, steht in `docs/GLEICHSTAND.md` → „Automationen“.

Zusätzlich in der App:

- **Der Tag als Balken** (Läufe je Stunde); eine gewählte Stunde nennt die häufigste Automation.
- **Der Auslöser in Worten** mit passendem Symbol, aus Home Assistants Logbuch.
- **Ein Fenster je Automation**: Schalter, Tag, Auslöser, letzte Läufe.
- **Kleiner Tagesverlauf** in jeder Zeile, die heute gelaufen ist, und **„Läuft gerade“**.

Was bewusst anders ist:

- **Gezählt werden die Läufe von heute.** Das Web zählt in „heute ausgeführt“ die
  Automationen, die heute liefen, jede einmal (F106).
- **Uhrzeit und Datum** statt „vor 60 T“.
- **Auslöser statt Kategorie** in „Letzte Aktivität“; mit Kategorien aus Home Assistant zeigt das Web dort keine.
- **Läufe von gestern** nennen Tag und Uhrzeit in der zweiten Zeile, damit der Name in einer schmalen Spalte ganz bleibt.
- **Kein Symbol vor den Zeilen** der Kategorien, es wäre in jeder Zeile dasselbe.
- **Name ohne die Kategorie davor** in der eigenen Gruppe, wenn sie mit Strich oder Doppelpunkt abgetrennt ist.
- **„Nicht verfügbar“** mit gesperrtem Schalter für eine Automation, die Home Assistant nicht laden konnte (Web: zählt als
  deaktiviert).
- **Karten so hoch wie ihr Inhalt.** Die Breite aus dem Web gilt; ohne eigene Einstellung geht die Tafel über die ganze
  Breite und „Letzte Aktivität“ ist eine Spalte breit (im Web je zwei). Im Hochformat stehen höchstens zwei Spalten.
- **„Bearbeiten“ steht auf dem iPhone im Menü des Filterknopfs.** Als eigener Knopf verdrängt es den Titel der Seite.
- **Bearbeiten erst mit den Kategorien von Home Assistant.** Fehlen sie, gruppiert die Seite nach dem Namen, und eine
  gespeicherte Reihenfolge würde die der Kategorien ersetzen. Wer sucht oder filtert, beendet das Bearbeiten.
- **Kein „Jetzt ausführen“** (das Web hat es auch nicht): Home Assistant überspringt dabei die Bedingungen.

Grenzen: Automationen, die vom Logbuch ausgeschlossen sind, haben keine Läufe, nur ihren letzten Zeitpunkt. Ob ein Benutzer
ohne Admin-Rechte das Logbuch lesen darf, ist nach Home Assistants Quellcode so, aber nicht ausprobiert.
