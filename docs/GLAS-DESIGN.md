# Designsystem „Glas“ — HAPulse

> **Maßgeblich für das Aussehen** des Stils Glas. Architektur, Etappen, Tests: [`GLAS-PLAN.md`](GLAS-PLAN.md).
> Maschinenlesbare Werte: [`glas/glas-tokens.json`](glas/glas-tokens.json) (gleiche Werte wie hier; bei Abweichung gilt
> die JSON-Datei für Zahlen und dieses Dokument für Regeln).
> Quelle aller Zahlen: die freigegebene Skizze `glas/skizze/Glas5Handy.dc.html` (Präfix `g5-`) und
> `glas/skizze/Glas5Desktop.dc.html` (Präfix `gd5-`), Helmet-CSS + Skript. Wo Handy- und Desktop-Skizze leicht
> voneinander abweichen, steht der verbindliche Wert hier und die Abweichung in einer Fußnote „Skizze:“.
> Stand 2026-10-06.

## Inhalt

1. [Grundsatz und verbindliche Entscheidungen](#1-grundsatz-und-verbindliche-entscheidungen)
2. [Farben](#2-farben)
3. [Glas (Material)](#3-glas-material)
4. [Typografie](#4-typografie)
5. [Abstände, Raster, Radien, Trefferflächen](#5-abstände-raster-radien-trefferflächen)
6. [Bewegung](#6-bewegung)
7. [Komponenten-Katalog](#7-komponenten-katalog)
8. [Do & Don’t](#8-do--dont)
9. [Apple-Grundlagen (mit Quellen)](#9-apple-grundlagen-mit-quellen)
10. [Verweise: Skizze, Screenshots, Plan](#10-verweise)

---

## 1. Grundsatz und verbindliche Entscheidungen

**„Glas ist nur ein Stil.“** Jede HAPulse-Seite, -Karte, jeder Chip, jedes Modal, jede Information, Reihenfolge und
Interaktion bleibt wie in HAPulse (Checkliste: `glas/HAPULSE-INVENTORY.md`). Glas ändert **nur Aussehen und Bewegung**.
Wo eine Apple-Regel eine HAPulse-Funktion entfernen würde, **gewinnt HAPulse**.

### 1.1 Entscheidungen des Users (Design-Brief, verbindlich)

| # | Entscheidung | Quelle |
|---|---|---|
| D1 | Handy-Tabs wie HAPulse-Fork: **Übersicht · Räume · NVR · Pool · Mehr**; „Räume“ öffnet das Räume-Menü (Sheet, keine Seite), „Mehr“ das Mehr-Sheet | SPEC4 |
| D2 | (bis F119 und wieder seit F127, siehe §7.4) Begrüßung „Guten Morgen, Anna“ (ohne Emoji); Untertitel „Das passiert gerade in deinem Zuhause.“ nur Desktop | SPEC4, SPEC5-1 |
| D3 | Logo (PulseLogo in Akzent-Kachel) + App-Name bleiben (Seitenleiste oben) | SPEC4 |
| D4 | **Keine Suche** | SPEC4 |
| D5 | Tab-Leiste = schwebende Glas-Kapsel, **minimiert beim Runterscrollen**, fährt beim Hochscrollen aus | SPEC4 (1) |
| D6 | Großer Titel klappt beim Scrollen in eine **weiche Scroll-Kante** mit kleinem zentrierten Titel ein (keine harte Leiste) | SPEC4 (2) |
| D7 | Desktop-Seitenleiste **gruppiert** (Zuhause / Bereiche / System), schwebendes Glas-Panel, Logo, Status-Pille mit echten Zuständen, einklappbar zur Leiste | SPEC4 (3) |
| D8 | Geräte-Kacheln nach Home-App: **Symbol schaltet, Name öffnet Steuerung**, an = hell, aus = gedämpft | SPEC4 (4) |
| D9 | Zusätzlicher Bereich **„Hinweise“** (nur Abweichungen), nie Ersatz für HAPulse-Karten | SPEC4 (5) |
| D10 | Szenen zeigen die **aktive Szene** (volle Farbe + Ring + „Aktiv“) | SPEC4 (6) |
| D11 | **iOS-Sheets für alle Modals** am Handy (eingerückt, Grabber, mittel/groß, nach unten wischen, wächst aus dem Element); Desktop: zentrierter Glas-Dialog, wächst aus dem Element | SPEC4 (7) |
| D12 | Licht: großer **senkrechter Control-Center-Regler** + Ein/Aus im Licht-Detail | SPEC4 (8) |
| D13 | Kameraseite **immer dunkel**, randlos, **klare** Glas-Steuerkapsel über dem Video; Tab- und Chip-Leiste nur dort aus | SPEC4 (9), E13 |
| D14 | Riskante Aktionen bestätigen **im Sheet** (Garage öffnen, Entriegeln, Alarm-Code) | SPEC4 (10) |
| D15 | Glas-Stärke **klar / getönt / deckend** | SPEC4 (11) |
| D16 | **Feste Zustandsfarben**: Licht an = Gelb, Heizen = Orange, Kühlen = Blau, Pool = Türkis, OK = Grün, Alarm = Rot; **Akzent nur für Auswahl/Primäraktion** | SPEC4 (12) |
| D17 | Desktop-Kopf: Werkzeuggruppen als **getrennte Glas-Kapseln** [Mitteilungen] · [Bearbeiten/Fertig] · Avatar, daneben Wetter-Pille; **Chips auf jeder Seite** (bis F126; seit F127 wie in der App nur auf der Übersicht, §7.5) | SPEC4 (13) |
| D18 | **Kontextmenü bei Langdruck (550 ms)**: angehobene Vorschau + Glas-Menü (Details, Zu/Aus Favoriten, Raum öffnen, Ausblenden, + Ein/Aus) | SPEC4 (14) |
| D19 | **Wisch-Aktionen** nach links (Mitteilung → Verwerfen, Licht → Aus, Schloss → Verriegeln, Garage → Schließen); Entriegeln/Öffnen **nie** per Wischen | SPEC4 (15) |
| D20 | Bearbeiten: **feste Größen** (seit F148, Entscheid 29.12.2026; vorher S/M/L); Reihenfolge, Ausblenden, Handy-Ausblenden, Chip-/Nav-Bearbeitung bleiben; **kein Wackeln** | SPEC4 (16) |
| D21 | Desktop/iPad: Detail als **Inspector** rechts (~420 px, Übersicht bleibt bedienbar); Handy: Sheet | SPEC4 (17) |
| D22 | Dunkelmodus **reines Schwarz** (#000) mit #1C1C1E/#2C2C2E | SPEC4 |
| D23 | **Nur Systemschrift**, keine Bricolage/Schibsted/Spline Mono, kein ui-rounded | SPEC4 |
| D24 | **Eine neutrale iOS-Palette** + Akzent des Users (Akzent-Regler bleibt), keine vier Farbwelten | SPEC4, E14 |
| D25 | Schalter **iOS-Grün**, unabhängig vom Akzent | SPEC4 |
| D26 | **Kartentitel über der Karte** auf dem Seitenhintergrund (Title3 + optional „Alle ›“), Karte enthält nur Inhalt | SPEC4 |
| D27 | Handy-Kopf ruhig: oben rechts **nur der Avatar** (Glas-Kreis 40 px, roter Punkt bei Mitteilungen) → Glas-Menü „Mitteilungen (n) · Bearbeiten · Einstellungen“; unter der Begrüßung die **Wetterzeile**; Reihenfolge Begrüßung → Chips → Hinweise → Rest | SPEC5-1 |
| D28 | **Glas-3-Karten** überall (ruhig), fehlende HAPulse-Funktionen im Glas-3-Stil ergänzt | SPEC5-2 |
| D29 | (bis F126; seit F127 zweizeilig mit Kreis, §7.5) Chips: schlichte Kapseln **ohne getönte Kreise**, Farbe nur an der Glyphe | SPEC5-3 |
| D30 | **Weniger Farbe**: Symbole in Hinweisen und neben Titeln einfarbig (`--g-label-2`); Farbe nur für echte Zustände | SPEC5-4 |
| D31 | **Kontrast**: Sekundärtext ≥ 4,5:1 auf **jeder** Fläche (iPad bei Tageslicht); Ink-Varianten ≥ 3:1 für Glyphen | SPEC5-5 |
| D32 | Hintergrund „Bild“ (Wallpaper) **später, optional** (frühestens Etappe 7); Standard „grau“ | SPEC4, E15 |
| E1/E2 | Stil, Glas-Stärke und **„Transparenz reduzieren“ legt nur der Admin fest (GLOBAL)**; pro Gerät nur Hell/Dunkel. `prefers-contrast: more` wirkt automatisch pro Gerät | §7.3 |
| E3/E9 | **Hinweise, „Aktiv“ bei Szenen, Netz/Solar-Balken + PV-Ertrag in beiden Stilen** | §7.3 |
| E6 | **L = 2 Spalten + höher**; S = 1 Spalte, M = 2 Spalten; „⋯ Anpassen“ behält alle alten Werte | §7.3 |
| E8 | Hauptraum-Karte **immer schlicht** (kein Verlauf, **kein Raumbild** – auch wenn in HA gesetzt) | §7.3 |
| E11 | „Glas (Vorschau)“ nur für HA-Admins sichtbar (bis Etappe 6; seit Etappe 7 „Glas“, die Zeile sehen alle, ändern nur Admins) | §7.3 |
| E16 | Inspector ab **1100 px** | §7.3 |
| E17 | Leistungsmaßstab **iPad (Safari/WebKit)** | §7.3 |
| Energie | Apple-Health-Look: Segment Tag/Woche/Monat, schmale gerundete gestapelte Balken Netz/Solar, Hilfslinien mit Achswerten, Ø-Linie, Tipp → Info-Blase | §7.3 |

### 1.2 Die drei Ebenen

| Ebene | Was | Material |
|---|---|---|
| Hintergrund | Seite (`--g-bg`) | deckend, flach |
| Inhalt | Karten, Kacheln, Listen, Diagramme, Kamerabild | **deckend, randlos**, kein Glas |
| Funktion | Tab-Leiste, Seitenleiste, Kopf-Kapseln, Avatar, Sheets, Dialoge, Inspector, Menüs, Steuerung über Video | **Glas** (regular; über Video clear) |

---

## 2. Farben

Neutrale iOS-Palette + Akzent. Alle Werte als `--g-<name>` (Glas-eigen) und über die klassischen HAPulse-Namen
(Tabelle 2.6). Kontrast: WCAG 2.x, gemessen mit Skript (sRGB-Luminanz; Alpha über dem echten Untergrund zusammengerechnet).

### 2.1 Flächen und Text

| Token | Hell | Dunkel | Verwendung |
|---|---|---|---|
| `bg` | `#F2F2F7` | `#000000` | Seite |
| `card` / `cardSolid` | `#FFFFFF` | `#1C1C1E` | Inhaltskarten, deckende Glas-Variante |
| `card2` | `#F2F2F7` | `#2C2C2E` | Felder in Karten, Info-Blase, Raumkachel (Desktop) |
| `cardHover` | `#F7F7FA` | `#2C2C2E` | Hover (Desktop) |
| `group` | `#FFFFFF` | `#2C2C2E` | Gruppen **in** Sheets/Dialogen |
| `sheetSolid` | `#F2F2F7` | `#1C1C1E` | Sheet groß, deckende Sheets |
| `fill` | `rgba(120,120,128,.12)` | `rgba(120,120,128,.24)` | graue Kreise, Kapseln, Segment-Spur, Knöpfe |
| `fill2` | `rgba(120,120,128,.20)` | `rgba(120,120,128,.36)` | Regler-Spur, Avatare im Chip |
| `fillSolid` | `#E5E5EA` | `#3A3A3C` | deckende Badges (Bearbeiten) |
| `sep` / `sepStrong` | `rgba(60,60,67,.18)` / `.36` | `rgba(84,84,88,.55)` / `.95` | Trennlinien 0,5 px / Raster, Rand deckend |
| `label` | `#000000` | `#FFFFFF` | Primärtext |
| `label2` | **`#5F5F64`** | `#AEAEB2` | Sekundärtext (≥ 4,5:1 überall) |
| `glassLabel2` | `#3A3A3C` | `#D1D1D6` | Sekundärtext **auf Glas** (ersetzt `label2` dort) |
| `label3` | `#7C7C80` | `#8E8E93` | **nur** Chevrons/dekorative Glyphen (≥ 3:1), nie Text |
| `textFaint` | `#636366` | `#A1A1A6` | neuer Wert für HAPulse `--text-faint` (kleine Texte) |
| `glyphDark` | `#1C1C1E` | `#1C1C1E` | Glyphe auf Gelb/Orange/Türkis/Grün |
| `onMedia` | `#FFFFFF` | `#FFFFFF` | Glyphen/Text über Bild/Video |
| `grabber` | `rgba(60,60,67,.30)` | `rgba(235,235,245,.30)` | Sheet-Griff |

Skizze: Desktop `label2` `#5E5E63` → verbindlich `#5F5F64` (Plan §1.3).

### 2.2 Zustandsfarben (fest, unabhängig vom Akzent)

Regel: **Vollfarbe** (`yellow` …) für Flächen (Kreis, Balken, Schalter-Spur), **Ink** für Text und Glyphen, **Soft** für
getönte Flächen – Soft nur auf Karte/Gruppe (#FFF bzw. #1C1C1E/#2C2C2E), nie direkt auf `bg`.

| Zustand | Bedeutung | Voll hell / dunkel | Ink hell / dunkel | Soft hell / dunkel | Glyphe auf Voll |
|---|---|---|---|---|---|
| light | Licht an, Solar, „Morgen hell“ | `#FFCC00` / `#FFD60A` | **`#7D5E00`** / `#FFD60A` | `rgba(255,204,0,.24)` / `rgba(255,214,10,.20)` | `glyphDark` |
| heat | Heizen, Temperatur | `#FF9500` / `#FF9F0A` | `#B25000` / `#FFB340` | `rgba(255,149,0,.16)` / `rgba(255,159,10,.22)` | `glyphDark` |
| cool | Kühlen, Feuchte, Medien, Bewegung (info) | `#007AFF` / `#0A84FF` | `#0060DF` / `#409CFF` | `rgba(0,122,255,.12)` / `rgba(10,132,255,.22)` | weiß |
| pool | Pumpe läuft | `#30B0C7` / `#40C8E0` | `#0A7389` / `#40C8E0` | `rgba(48,176,199,.16)` / `rgba(64,200,224,.20)` | `glyphDark` |
| ok | normal, scharf, verriegelt, zu Hause | `#34C759` / `#30D158` | `#1F7A35` / `#30D158` | `rgba(52,199,89,.16)` / `rgba(48,209,88,.20)` | `glyphDark` |
| alarm | offen, Fehler, destruktiv | `#FF3B30` / `#FF453A` | `#D70015` / `#FF6961` | `rgba(255,59,48,.12)` / `rgba(255,69,58,.22)` | weiß |
| warn | Fenster offen, Störung, „morgen“ | `#FFCC00` / `#FFD60A` | `#7D5E00` / `#FFD60A` | `rgba(255,204,0,.24)` / `rgba(255,214,10,.20)` | `glyphDark` |
| Szene Kino | — | `#AF52DE` / `#BF5AF2` | `#8944AB` / `#DA8FFF` | — | weiß |
| Szene Nacht | — | `#5856D6` / `#5E5CE6` | `#3634A3` / `#9D9BFF` | — | weiß |

Weitere feste Farben: Schalter an `#34C759` / `#30D158`, aus `rgba(120,120,128,.24)` / `.32`, Knopf `#FFFFFF`;
Badge/LIVE `#D70015` mit Weiß; Live-Punkt `#FF3B30`; Wisch-Aktionen: Verwerfen `#D70015`, Verriegeln/Schließen
`#1F7A35`, Aus `#636366` (je mit Weiß); Tonnen: Rest `#8E8E93`, Papier = blue, Gelber Sack = yellow, Bio = green,
Braun `#A2845E`/`#AC8E68`; Farbtemperatur-Punkte `#FFB25B` `#FFD39C` `#FFF3E3` `#DCE8FF`.

Skizze: Handy `yellowInk` `#8F6C00` fällt auf `#F2F2F7` (4,36:1) und auf `yellowSoft` (4,36:1) durch → verbindlich
Desktop-Wert `#7D5E00`. Desktop `redInk` `#C70014` → verbindlich `#D70015` (Plan, ≥ 4,58:1 überall).

### 2.3 Akzent und Akzent-Ink

Akzent **nur** für: Auswahl (Häkchen, aktiver Tab/Nav-Eintrag), Fokusring, die **eine** Primäraktion je Ansicht
(„Alle ausschalten“, „Fertig“, „Starten“) und Text-Links (Desktop). Nie für Zustände, nie für Schalter.

| | Hell | Dunkel |
|---|---|---|
| `accent` (Fläche, Standard) | `#FF9500` | `#FF9F0A` |
| `accentInk` (Text, Häkchen, Fokus) | **`#A64B00`** (5,19:1 auf bg, 4,65:1 auf Tab-Linse) | `#FFB340` |
| `tabInk` (aktiver Tab auf Linse) | `#A64B00` | `#FFB340` |
| `accentSoft` | `rgba(255,149,0,.16)` | `rgba(255,159,10,.26)` |
| `prominent` / `onProminent` | `#FF9500` / **`#1C1C1E`** (7,74:1) | `#FF9F0A` / `#1C1C1E` (8,28:1) |

**Weiß auf Orange = 2,20:1 → verboten.** Orange als Text auf Weiß ebenfalls (2,2:1) → immer `accentInk`.

Algorithmus `glasAccent(hue)` (Plan §1.3; Werte für die vier Vorgaben in `glas-tokens.json → accent.presets`):
1. Akzent = `hsl(h, 78 %, 50 %)` hell bzw. `60 %` dunkel; ohne Hue `#FF9500` / `#FF9F0A`.
2. `accentInk`: hell RGB × 0,9 je Schritt bis ≥ 4,5:1 auf `#F2F2F7`; dunkel je Schritt 12 % Richtung Weiß bis ≥ 4,5:1 auf `#1C1C1E`.
3. `tabInk`: `accentInk` weiter × 0,93 (hell) bzw. +10 % (dunkel) bis ≥ 4,5:1 auf der Linse (`#E6E6E9` / `#3C3C3D`).
4. `onProminent`: `#1C1C1E`, wenn ≥ 4,5:1 zum Akzent; sonst Weiß, wenn ≥ 4,5:1; sonst Fläche = `accentInk` mit Weiß.

Vorgaben: Blau `#007AFF` → Ink `#0060DF`, Prominent `#0060DF` + Weiß (5,62:1), Tab dunkel `#64AFFF`;
Grün `#34C759` → Ink `#1F7A35`, Tab hell `#1D7131`; Lila `#AF52DE` → Ink `#8944AB`, Prominent + Weiß.
Skizze: Handy nutzte für Orange `#B25000` + separat gerechnete Tab-Ink; `#B25000` hat auf der Linse nur 4,17:1 →
verbindlich `#A64B00` als Akzent-Ink. `#B25000` bleibt die Heizen-Ink.

### 2.4 Diagrammfarben (Energie Netz/Solar/Batterie)

| Token | Hell | Dunkel | Regel |
|---|---|---|---|
| `chartNetz` | `#8E8E93` (3,26:1 auf Weiß) | `#8E8E93` (5,22:1) | Netz unten, neutralgrau |
| `chartSolar` | `#FFCC00` (1,51:1!) | `#FFD60A` (12,05:1) | Solar oben, gelb |
| `chartSolarEdge` | `#A67C00` als `inset 0 0 0 1px` (3,82:1) | transparent | **Pflicht im Hellen**, sonst ist Gelb auf Weiß unsichtbar |
| `chartBattery` | `#34C759` (ok-Grün) | `#30D158` | Batterie in der Mitte (Netz unten, Solar oben); Klassisch `--positive` |
| `chartBatteryEdge` | `#1F7A35` als `inset 0 0 0 1px` (5,39:1) | transparent | im Hellen Pflicht wie bei Solar (Grün allein 2,22:1 auf Weiß) |
| `house*` (30) | Platte `#F4F4F8`, Wände `#FFFFFF`/`#E4E4EA`, Dach `#C9CAD2`, Module `#334055`, leuchtend `#FFE37A` | Platte `#323236`, Wände `#4A4A4F`/`#333337`, Dach `#5A5A60`, Module `#1E2735`, leuchtend `#FFE066` | „Jetzt“ als mattes Haus-Modell (Licht oben links); Leitungen in `chartSolar`/`chartBattery`/`chartNetz`, Netz ohne Schein; Werte vollständig in `glas-tokens.json` |
| `chartGrid` | `sepStrong` | `sepStrong` | Grundlinie durchgezogen, weitere gestrichelt 2 px / 3 px Lücke |
| `chartAvg` | `label`, Deckkraft .7 | `label` | Ø-Linie gestrichelt 4 px / 3 px |
| Zukunft | `fill`, 3 px hoch | `fill` | noch nicht erreichte Stunden |

### 2.5 Kontrast — gemessen

Gerechnet für die echten Paare (Skript in der Sitzung; WCAG-Formel). Mindestwerte: Text ≤ 17 px 4,5:1; Text ≥ 24 px
bzw. ≥ 19 px fett 3:1; Glyphen/Grafik 3:1. **Hell zählt am meisten** (iPad bei Tageslicht).

**Hell – Text auf deckenden Flächen**

| Vordergrund | auf Karte `#FFF` | auf `bg #F2F2F7` | auf `fill` über Karte (`#EFEFF0`) | auf `fill` über bg (`#E3E3E9`) | Urteil |
|---|---|---|---|---|---|
| `label #000` | 21,00 | 18,82 | 18,24 | 16,48 | ✔ |
| `label2 #5F5F64` | 6,35 | 5,69 | 5,52 | 4,98 | ✔ überall |
| `glassLabel2 #3A3A3C` | 11,35 | 10,17 | 9,86 | 8,91 | ✔ |
| `textFaint #636366` | 5,99 | 5,37 | 5,20 | 4,70 | ✔ |
| `label3 #7C7C80` | 4,16 | 3,73 | 3,61 | 3,26 | ✘ Text – nur Glyphen |
| `yellowInk #7D5E00` | 6,05 | 5,42 | 5,25 | — | ✔ (auf `yellowSoft` 5,57) |
| (Skizze Handy `#8F6C00`) | 4,87 | **4,36** | 4,23 | — | ✘ → ersetzt |
| `orangeInk #B25000` | 5,20 | 4,66 | 4,51 | — | ✔ (auf `orangeSoft` 4,57) |
| `accentInk #A64B00` | 5,79 | 5,19 | 5,03 | 4,53 | ✔ (auf Tab-Linse 4,65) |
| `tealInk #0A7389` | 5,49 | 4,92 | 4,77 | — | ✔ (auf `tealSoft` 4,75) |
| `greenInk #1F7A35` | 5,39 | 4,83 | 4,69 | 4,22 | ✔ (auf `greenSoft` 4,73) |
| `redInk #D70015` | 5,38 | 4,83 | 4,68 | — | ✔ (auf `redSoft` über Karte 4,58; über bg nur 4,14 → Soft nie auf bg) |
| `blueInk #0060DF` | 5,62 | 5,03 | 4,88 | 4,39 | ✔ (auf `blueSoft` 4,81) |
| `purpleInk #8944AB` | 6,04 | 5,41 | 5,24 | — | ✔ |
| `indigoInk #3634A3` | 9,65 | 8,64 | 8,38 | — | ✔ |

**Hell – Glyphe/Text auf Vollfarbe**

| Paar | Kontrast | Urteil |
|---|---|---|
| `glyphDark` auf Gelb / Orange / Türkis / Grün | 11,25 / 7,74 / 6,61 / 7,66 | ✔ |
| Weiß auf Lila / Indigo / Rot / Blau | 4,13 / 5,65 / 3,55 / 4,02 | ✔ Glyphen (≥ 3), **kein Fließtext** auf Rot/Blau |
| Weiß auf `#D70015` (Badge, LIVE, Verwerfen, Bestätigen) | 5,38 | ✔ Text |
| Weiß auf `#1F7A35` / `#636366` (Wisch-Aktionen) | 5,39 / 5,99 | ✔ |
| `#1C1C1E` auf Akzent `#FF9500` | 7,74 | ✔ Primärknopf |
| Weiß auf Akzent `#FF9500` | 2,20 | ✘ verboten |
| Weiß auf Toast `rgba(28,28,30,.92)` | 13,72 | ✔ |
| Weiß auf `#FF3B30` (Desktop-Banner „verloren“ in der Skizze) | 3,55 | ✘ → Banner mit Mischfläche (§7.26) |

**Dunkel**

| Vordergrund | auf `#000` | auf `#1C1C1E` | auf `#2C2C2E` | auf `fill` über `#1C1C1E` | auf `fill` über `#2C2C2E` |
|---|---|---|---|---|---|
| `label #FFF` | 21,00 | 17,01 | 13,94 | 12,76 | 10,61 |
| `label2 #AEAEB2` | 9,50 | 7,69 | 6,30 | 5,77 | 4,80 |
| `glassLabel2 #D1D1D6` | 13,80 | 11,18 | 9,16 | 8,39 | 6,98 |
| `textFaint #A1A1A6` | 8,16 | 6,61 | 5,42 | 4,96 | 4,13 (Grenzfall, vermeiden) |
| `label3 #8E8E93` | 6,44 | 5,22 | 4,27 ✘ | 3,91 ✘ | 3,26 ✘ |
| Inks (gelb/orange/türkis/grün/rot/blau/lila/indigo) | ≥ 7,4 | ≥ 6,0 | ≥ 4,92 | — | — |
| `redInk` / `blueInk` auf eigenem Soft über `#1C1C1E` | — | 4,61 / 4,57 | — | — | — |

**Glas** (Füllung über Hintergrund, inkl. `brightness(1.06)` hell / `.9` dunkel; unterer, schwächster Verlaufsstopp)

| Fläche (wirksame Tönung) | über Weiß | über `#F2F2F7` | über Grau `#808080` | über `#333333` | über Schwarz |
|---|---|---|---|---|---|
| Tab-Leiste hell (t .6): `label` | 21,0 | 21,0 | 10,24 | 5,50 | 3,39 |
| Tab-Leiste hell: `tabInk` auf der Linse (deckend `#E6E6E9` seit Etappe 7; vorher `.16`: 4,79 / 4,79 / 2,53 / 1,48) | 4,65 | 4,65 | 4,65 | 4,65 | 4,65 |
| Seitenleiste hell (t .5): `glassLabel2` | 11,35 | 11,35 | 5,25 | 2,66 | — |
| Desktop-Dialog hell (Sheet-Füllung über Scrim .22, seit Etappe 7; vorher Glas t .68: `glassLabel2` 9,01 / 8,51 / 4,73 / 2,95): `label` / `glassLabel2` | 19,43 / 10,50 | 19,26 / 10,41 | 16,52 / 8,93 | 14,88 / 8,04 | 13,75 / 7,43 |
| Menü hell (t .88): `redInk` („Ausblenden“) | 5,38 | 5,38 | 3,04 | 1,89 | — |
| Sheet mittel hell (weiß, unten .82, seit Etappe 7; vorher `#F2F2F7` .80: 15,24 / 8,24 / 4,61 über Grau, 11,78 / 6,36 / 3,56 über Schwarz): `label` / `glassLabel2` / `label2` | 21,00 / 11,35 / 6,35 | 20,83 / 11,26 / 6,30 | 17,30 / 9,35 / 5,23 | — | 13,75 / 7,43 / **4,16 ✘** |
| Sheet hell über der abgedunkelten Seite (Scrim .25; Kontextmenü .18: ≥ diese Werte): `label` / `glassLabel2` | 19,26 / 10,41 | 18,94 / 10,23 | 16,36 / 8,84 | 14,73 / 7,96 | 13,75 / 7,43 |
| Fenster hell über der abgedunkelten Seite (Sheet, Dialog, Kontextmenü): farbige Schrift (Inks, Akzent, Akzent auf `accentSoft`), Ruhezustand | ≥ 4,73 | ≥ 4,65 | — | — | — |
| Glas dunkel (t .6): `label` | 3,10 ✘ | — | 7,78 | — | 18,77 |
| Sheet mittel dunkel: `label2 #AEAEB2` über Weiß | 4,37 ✘ | — | — | — | — |
| Sheet mittel dunkel: `glassLabel2` über Weiß | 6,35 ✔ | — | — | — | — |
| Fenster dunkel über der abgedunkelten Seite (Scrim .45, Kontextmenü .40): farbige Schrift, Ruhezustand | — | — | — | — | ≥ 5,94 (über `#1C1C1E` ≥ 5,76) |

**Folgerungen (Regeln):**
1. Auf **jeder Glasfläche** ersetzt `glassLabel2` den Sekundärtext (`--text-dim`/`label2`) – sonst bis 4,16:1 (hell, Sheet über
   Schwarz; vor Etappe 7 3,56:1) bzw. 4,37:1 (dunkel). In Glas-Fenstern seit Etappe 7 (K109) auch das eigene `--g-label-2`
   der Glas-Teile, ein Fenster hat also eine Sekundärfarbe.
2. Im **Ruhezustand** liegt hinter Glas nur Seitenhintergrund oder helle Karte → alle Paare ≥ 4,5:1. Die Seitenleiste liegt
   nie über Inhalt (Inhalt beginnt rechts davon). Die Tab-Leiste dagegen liegt auf langen Seiten in jeder Scroll-Lage
   über Inhalt (Messung am Bildschirm, Etappe 7, K109: aktiver Tab bis 3,1:1 über farbigen Karten) → die **Linse ist
   deckend** (`#E6E6E9` / `#3C3C3D`), `tabInk` liest sich auf ihr unabhängig vom Inhalt dahinter.
3. Dunkle Medien (Kamerabild) unter heller Glas-Tab-Leiste sind **vorübergehend** erlaubt (Apple: Überschneidung nur beim
   Scrollen); Primärtext bleibt ≥ 3:1 über `#333`. Farbiger Text (Akzent, Rot) nur im Ruhezustand prüfen.
4. Abnahmetest (Plan §5.2) prüft Glas gegen **Weiß, `#F2F2F7` und `#808080`** (realistisch schlechtester Ruhe-Untergrund);
   Schwarz/`#333` nur als Information. Stärke „getönt“ und „deckend“ heben alle Werte an.
5. Klares Glas über Video (Fläche .20): Weiß über hellstem Bild 1,61:1 ✘; **mit 35 % Abdunklung** über Hellgrau `#C8C8C8`
   5,57:1 ✔, über reinem Weiß 3,71:1 (Glyphen ✔) → Verläufe oben/unten im Bild sind Pflicht (§3.6). Kopftext „Einfahrt“ über
   `imageTopStrong` (.7) ≈ 8,5:1. **Text auf klarem Glas** (Namen der Kamerakacheln, Pille der NVR-Karte) hat seit Etappe 7
   (K109) die dichtere Füllung `textFill` .50: über weißem Bild unter dem oberen Verlauf (an der Schriftunterkante halb,
   .175) 5,49:1 (mit .20 nur 2,38:1; am Bildschirm gemessen 1,36:1 über hellem Himmel).
6. **Fenster liegen über der abgedunkelten Seite** (Scrim): gerechnet wird die Fensterfläche über dem Scrim über der
   Seite (`windowGround`). Das helle Fenstermaterial ist seit Etappe 7 weiß (K109: farbige Schrift fiel über der
   abgedunkelten Seite auf 3,9:1), der Desktop-Dialog nimmt dieselbe Füllung (mit eigenem, kleinerem Weichzeichner).
7. **Fokusringe ≥ 3:1** (WCAG 1.4.11): `focus` (= Akzent-Ink) auf Karte und Seite ≥ 4,5 bei jedem Akzent (Orange hell
   5,19 auf der Seite). Ringe, die auf einem Bild liegen (Bildleisten schneiden ab, der Ring muss nach innen): `focus` am
   Rand, die Kartenfarbe innen und, wo die beiden weniger als 9:1 auseinanderliegen (hell, Orange 5,79), dazu innen ein
   Band im Gegenton der Karte (`focusPair`, hell Schwarz; dunkel nicht nötig, Orange 9,54). Zwei Töne mit ≥ 9:1 sorgen
   dafür, dass einer von ihnen sich mit ≥ 3:1 von jedem Bild abhebt (Technik C40); mit 5,79 blieben über einem mittleren
   Grau beide darunter (≥ 2,4:1). Über dem Kamerabild liegt der Ring innen auf dem Glas des Bedienelements,
   in dessen Schriftfarbe; auf farbigen Flächen (laufender Pool-Slot) in der Schriftfarbe der Fläche, am Griff zwischen
   zwei Flächen zweifarbig (dunkel innen, Weiß außen).

### 2.6 Abbildung auf die bestehenden HAPulse-Namen

`applyAppearance` schreibt diese Werte in Glas inline auf `:root` (Plan §1.2); Klassisch setzt `applyTheme` sie zurück.
Stand der Umsetzung (Etappe 1, 2026-10-06): `--accent`, `--on-accent`, `--border` und `--radius-control` weichen von der
ersten Fassung ab, Gründe in [`glas/PLAN-ETAPPE-0-1.md`](glas/PLAN-ETAPPE-0-1.md) §1 (K6, K7, K14). Dieselben Werte stehen
in `glas-tokens.json → classicMapping`; `smoke.mjs` prüft sie gegen den Code.

| HAPulse-Token | Glas hell | Glas dunkel | Hinweis |
|---|---|---|---|
| `--bg` | `#F2F2F7` | `#000000` | |
| `--bg-raised` | `#FFFFFF` | `#1C1C1E` | Seitenleiste/Tab-Leiste/Sheets ersetzt Glas-CSS durch Material |
| `--bg-card` | `#FFFFFF` | `#1C1C1E` | Karten deckend, randlos |
| `--bg-card-hover` | `#F7F7FA` | `#2C2C2E` | |
| `--bg-subtle` | `rgba(120,120,128,.12)` | `rgba(120,120,128,.24)` | = `fill` |
| `--text` | `#000000` | `#FFFFFF` | |
| `--text-dim` | `#5F5F64` | `#AEAEB2` | auf Glas über Glas-CSS → `--g-glass-label-2` |
| `--text-faint` | `#636366` | `#A1A1A6` | **nicht** `#7C7C80` |
| `--accent` | `#A64B00` (bzw. `glasAccent(hue).accentInk`) | `#FFB340` | **Ink** (K6): Text, Symbole, Ränder, Fokus. Die Akzent-Flächen (Primärknöpfe, Schalter an — bis Etappe 5, dann iOS-Grün §7.28 —, Balken, Regler, Logo) setzen lokal `--accent: var(--g-prominent)` (`styles/glas/accent.css`) |
| `--accent-soft` | `rgba(255,149,0,.16)` | `rgba(255,159,10,.26)` | |
| `--on-accent` | `#FFFFFF` (5,79:1) | `#1C1C1E` | beste Schrift auf der Ink; auf den Akzent-Flächen `--g-on-prominent` (`#1C1C1E`); Schalter-Knöpfe nehmen in Glas immer `--g-knob` (Weiß) |
| `--line` | `rgba(60,60,67,.18)` | `rgba(84,84,88,.55)` | = `sep` |
| `--border` | `#E5E5EA` | `#3A3A3C` | = `fillSolid` (K14): Eingabefelder, Segmente, Spuren bleiben sichtbar; Karten randlos über `styles/glas/base.css` (Ränder, die einen Zustand zeigen, bleiben) |
| `--positive` (+`-soft`) | `#1F7A35` (`rgba(52,199,89,.16)`) | `#30D158` (`rgba(48,209,88,.20)`) | **Ink**, weil HAPulse es zu 54/63 als Textfarbe nutzt; Vollfarbe `--g-green` |
| `--warning` (+`-soft`) | `#7D5E00` (`rgba(255,204,0,.24)`) | `#FFD60A` (`rgba(255,214,10,.20)`) | Ink; Vollfarbe `--g-yellow` |
| `--danger` (+`-soft`) | `#D70015` (`rgba(255,59,48,.12)`) | `#FF6961` (`rgba(255,69,58,.22)`) | Ink; Vollfarbe `--g-red` |
| `--info` (+`-soft`) | `#0060DF` (`rgba(0,122,255,.12)`) | `#409CFF` (`rgba(10,132,255,.22)`) | Ink; Vollfarbe `--g-blue` |
| `--shadow-card` | `0 .5px 1px rgba(0,0,0,.04)` | `none` | Handy-Karten ohne Schatten (Glas-CSS) |
| `--shadow-elevated` | `0 1px 2px rgba(0,0,0,.08), 0 12px 32px rgba(0,0,0,.14)` | `0 1px 2px rgba(0,0,0,.3), 0 12px 32px rgba(0,0,0,.5)` | |
| `--shadow-active` | `0 1px 2px rgba(0,0,0,.04), 0 4px 14px rgba(0,0,0,.06)` | `none` | = `tileLift` |
| `--font-display/-body/-data` (CSS) | Systemschrift-Stack | | `--font-data` + `tabular-nums` |
| `--radius-card` / `--radius-control` / `--radius-pill` (CSS) | `26px` / `12px` / `999px` | | `--radius-control` trägt auch Kacheln und Panels; Kapseln je Baustein ab Etappe 2 (K7) |

**Neue `--g-*`-Variablen:** jeder Schlüssel aus `glas-tokens.json → color` als `--g-<kebab>` (z. B. `--g-yellow-ink`,
`--g-glass-label-2`, `--g-tile-off`, `--g-chart-solar-edge`), dazu `--g-glass-tint/-fill/-filter/-rim/-shadow/-glow`,
`--g-glass-clear-*`, `--g-sheet-fill/-filter/-solid/-large-shadow`, `--g-edge-blur`, `--g-scrim`,
`--g-state-{light,heat,cool,pool,ok,alarm,warn}` je `-ink`/`-soft`, `--g-switch-on/-off`, `--g-accent-ink`,
`--g-tab-ink`, `--g-prominent`, `--g-on-prominent`, `--g-focus`, `--g-lens`, `--g-seg`, `--g-seg-shadow`,
`--g-spring-{smooth,snappy,bouncy}`, `--g-d-{snappy,smooth,bouncy}`, `--g-card-head` (44 px), `--g-scroll`, `--gx/--gy`.

---

## 3. Glas (Material)

### 3.1 Wo Glas erlaubt ist – und wo nicht

| Erlaubt (Funktionsebene) | Verboten |
|---|---|
| Tab-Leiste (Handy), Seitenleiste (Desktop) | Inhaltskarten, Kacheln, Listenzeilen, Diagramme |
| Avatar-Kreis (Handy), Zurück-Knopf, Kopf-Kapseln Mitteilungen + Bearbeiten (Desktop) | Chips und Wetter-Pille (deckend `card`, nicht Glas) |
| Sheets (mittel), Desktop-Dialog, Inspector, Menüs, Popover, Toast (Desktop) | Seitenhintergrund (außer optionalem Wallpaper, später) |
| Steuerung über Kamerabild/Video (**clear**): Live-Kapsel der NVR-Karte, Kamera-Steuerkapsel, Ton, Zurück/Extern; Datum-Chip der Kameraseite (regular, über der Zeitleiste) | Glas **in** Glas (Knöpfe in der Tab-Leiste, Gruppen im Sheet bekommen Füllung, kein eigenes `backdrop-filter`) |

- **Höchstens 3 Glasflächen in Ruhe** (Handy: Tab-Leiste + Avatar [+ Zurück]; Desktop: Seitenleiste + Mitteilungen-Kapsel +
  Bearbeiten-Kapsel). Sheet/Menü kommt vorübergehend dazu, darunter liegt dann Scrim, kein weiteres Glas.
  Ausnahme Kameraseite: die clear-Steuerelemente über dem Video (Zurück, Extern, Steuerkapsel, Ton) zählen als eine
  Player-Steuerung (Skizze `g5h-kamera-d`); Tab- und Chip-Leiste sind dort aus.
- **Kein Glas auf Glas.** Elemente auf Glas: Füllung (`fill`, `lens`, `seg`), Transparenz, Farbe – nie `backdrop-filter`.
- Glas braucht Inhalt dahinter: Inhalt scrollt unter Tab-Leiste und Scroll-Kante durch (`padding-bottom` 132 px Handy).

### 3.2 Varianten: regular vs. clear

| | regular (Standard) | clear (nur über Bild/Video) |
|---|---|---|
| Einsatz | alles mit Text, alle Bars, Sheets, Menüs | Kamera-Steuerung, Live-Kapsel auf dem Kamerabild |
| Füllung hell | `linear-gradient(180deg, rgba(255,255,255,calc(.30 + .40*t)), rgba(255,255,255,calc(.14 + .40*t)))` | `rgba(0,0,0,.20)` |
| Füllung dunkel | `linear-gradient(180deg, rgba(40,40,44,calc(.30 + .40*t)), rgba(40,40,44,calc(.20 + .40*t)))` | `rgba(0,0,0,.20)` |
| Filter hell | `blur(calc(6px + 10px*t)) saturate(210%) brightness(1.06)` | `blur(4px) saturate(160%)` |
| Filter dunkel | `blur(calc(6px + 10px*t)) saturate(180%) brightness(.9)` | gleich |
| Glyphen | `label`, Sekundär `glassLabel2` | `onMedia` (Weiß) + `text-shadow 0 1px 2px rgba(0,0,0,.45)` |
| Abdunklung | — | **35 %** lokal hinter hellem Bild (Verläufe §3.6) |
| Füllung unter Text | — | `textFill` `rgba(0,0,0,.50)` (Kameranamen, Pille der NVR-Karte; seit Etappe 7, K109, §2.5 Regel 5) |

`t` = `--g-glass-tint`. Regular und clear **nie mischen** (eine Steuergruppe ist entweder clear oder regular).
Ausnahme in der Skizze: der Datum-Chip auf der (dunklen) Kameraseite ist regular (t .55), weil er über der Zeitleiste
liegt, nicht über dem Video.

### 3.3 Rezept (verbindlich, Safari-tauglich, ohne SVG-Refraktion)

```css
.g-glass {                     /* :root[data-style='glas'] … davor */
  position: relative; isolation: isolate;
  background: var(--g-glass-fill);
  -webkit-backdrop-filter: var(--g-glass-filter); backdrop-filter: var(--g-glass-filter);
  box-shadow: var(--g-glass-shadow);
}
.g-glass::before {             /* spiegelnder Rand 1 px */
  content: ""; position: absolute; inset: 0; border-radius: inherit; padding: 1px; pointer-events: none;
  background: var(--g-glass-rim);
  -webkit-mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
  -webkit-mask-composite: xor; mask-composite: exclude;
}
.g-glass::after {              /* Glanz ab Fingerpunkt */
  content: ""; position: absolute; inset: 0; border-radius: inherit; pointer-events: none; opacity: 0;
  background: radial-gradient(120px circle at var(--gx, 50%) var(--gy, 50%), var(--g-glow), transparent 60%);
  transition: opacity 400ms ease-out;
}
.g-flex:active .g-glass::after, .g-glass.g-flex:active::after { opacity: 1; transition-duration: 120ms; }
```

| Teil | Hell | Dunkel |
|---|---|---|
| Rand (`rim`, 135°) | `rgba(255,255,255,.95) 0%, .35 22%, .06 50%, .30 78%, .85 100%` | `.55 0%, .2 22%, .04 50%, .17 78%, .5 100%` |
| Linse (Lensing-Andeutung) | `inset 1.5px 1.5px 1px -1px rgba(255,255,255,.6), inset -1.5px -1.5px 1px -1px rgba(255,255,255,.4)` | `.32` / `.2` |
| Dicke | `inset 0 1px 1.5px rgba(255,255,255,.75), inset 0 -1.5px 3px rgba(255,255,255,.22), inset 0 0 16px rgba(255,255,255,.18), inset 0 -12px 20px -14px rgba(0,0,0,.10)` | `inset 0 1px 1.5px rgba(255,255,255,.24), inset 0 0 16px rgba(255,255,255,.05)` |
| Kontur (iOS 27, dunkler Rand) | `0 0 0 .5px rgba(0,0,0,.10)` | `0 0 0 .5px rgba(0,0,0,.55)` |
| Schatten | `0 1px 2px rgba(0,0,0,.08), 0 12px 32px rgba(0,0,0,.14)` | `0 1px 2px rgba(0,0,0,.3), 0 12px 32px rgba(0,0,0,.5)` |
| Glanz (`glow`) | `rgba(255,255,255,.45)` | `rgba(255,255,255,.22)` |
| clear: Rand / Schatten | `rgba(255,255,255,.62) 0%, .2 24%, .04 50%, .18 76%, .52 100%` / `inset 1.5px 1.5px 1px -1px rgba(255,255,255,.35), inset 0 1px 1px rgba(255,255,255,.28), inset 0 0 12px rgba(255,255,255,.08), 0 0 0 .5px rgba(0,0,0,.25), 0 6px 20px rgba(0,0,0,.25)` | gleich |

**Flex (Druck):** `scale(var(--flex))` mit `spring-snappy` .35 s, Loslassen `spring-bouncy` .6 s; `--flex`: 1.02 Tab-Leiste,
1.04 Kapsel mit mehreren Knöpfen, 1.06 Standard, 1.08 Avatar/Datum/LIVE, 1.10 kleine Rundknöpfe. `--gx/--gy` in px aus
`pointerdown`. Skizze: Desktop baut den Rand über `border:1px transparent` + zweite Hintergrundebene und den Linsenglanz als
`::before` mit zwei `radial-gradient` (1,5 px) – gleichwertig; verbindlich ist die Struktur oben.

### 3.4 Stärke und Mindest-Tönung je Fläche

| Stärke (`data-glass`) | `--g-glass-tint` | Wirkung |
|---|---|---|
| **klar** (`clear`, Standard) | .25 | Blur 8,5 px; durchsichtig |
| **getönt** (`tinted`) | .75 | Blur 13,5 px; deutlich deckender |
| **deckend** (`opaque`) | — | Füllung `cardSolid`, kein Filter, kein Rand-Verlauf, Schatten `0 0 0 1px var(--g-sep-strong), 0 10px 30px rgba(0,0,0,.12)`; clear → `rgba(0,0,0,.72)` + `0 0 0 1px rgba(255,255,255,.35)`; Sheet → `sheetSolid`; `label2` → `#3A3A3C` / `#D1D1D6`; `sep` → `.36` / `rgba(84,84,88,.9)` |

**Wirksame Tönung = max(Fläche, Stärke)** (deckend ignoriert sie):

| Fläche | klar | getönt |
|---|---|---|
| Standard / Kopf-Kapseln Desktop | .25 | .75 |
| Tab-Leiste, Avatar-Kreis | .60 | .75 |
| Zurück-Knopf | .50 | .75 |
| Datum-Chip Kameraseite | .55 | .75 |
| Seitenleiste | .50 | .80 |
| Desktop-Dialog (Weichzeichner; Füllung = Sheet, seit Etappe 7), Inspector, Toast (Desktop) | .68 | .85 |
| Menüs, Popover (Kontext, Avatar, Räume, Mitteilungen) | .88 | .94 |
| Sheet mittel (Handy) | ≥ .70, Fläche = `sheetFill` | |

**Sheet-Material (Handy, mittel; auch Kontext-/Avatar-/Mehr-/Räume-Menü; die Füllung auch im Desktop-Dialog):** hell
`linear-gradient(180deg, rgba(255,255,255,.88), rgba(255,255,255,.82))` (seit Etappe 7, K109; vorher `rgba(246,246,250,.86)
→ rgba(242,242,247,.80)`) + `blur(28px) saturate(190%) brightness(1.04)`; dunkel `rgba(36,36,40,.86) → rgba(28,28,30,.80)` +
`blur(28px) saturate(170%) brightness(.9)`. Groß = `sheetSolid`, ohne Filter. Hinweis: 28 px liegt über dem Budget
≤ 16 px (Plan §5.5); erlaubt, weil vorübergehend und eine einzige Fläche – reißt das iPad-Budget, auf 16 px senken.

### 3.5 Scroll-Kante (statt harter Leiste)

| | Handy | Desktop |
|---|---|---|
| Höhe | 96 px | 104 px, beginnt an der rechten Kante der Seitenleiste |
| Fläche | `linear-gradient(var(--g-bg) 0%, transparent)` + `backdrop-filter: blur(10px)` | `linear-gradient(var(--g-edge-tint) 45%, transparent)` + `blur(12px)` |
| Maske | `linear-gradient(#000 45%, transparent)` | `linear-gradient(#000 55%, transparent)` |
| Einblenden | Deckkraft = min(y/40, 1) (scroll-gekoppelt) | ab `scrollY > 8` auf 1 (.25 s ease) |
| Titel | kleiner Titel 17/22 600, zentriert (top 8, Höhe 44, 72 px seitlich frei) | — (Kopf-Kapseln bleiben) |

Auf der Übersicht trägt die Kante den Himmel dahinter statt des Seitengrunds (`data-g-sky`, §7.4), sonst liegt ein grauer
Streifen mit harten Rändern darauf. Genau **eine** Kante pro Ansicht; keine Trennlinie, keine Abdunklung. Auf der Kameraseite keine Kante.

### 3.6 Medien: Verläufe und Abdunklung

| Ort | Verlauf |
|---|---|
| NVR-Karte oben (76 px) / unten (90 px), seit F46 auch auf dem Desktop (vorher dort unten 120 px) | `rgba(0,0,0,.35) → 0` / `0 → rgba(0,0,0,.6)` |
| Kamerabühne oben (104 px) / unten (120 px) | `rgba(0,0,0,.7) → 0` / `0 → rgba(0,0,0,.35) 50 %` |

### 3.7 Barrierefreiheit und Fallbacks

| Auslöser | Wirkung |
|---|---|
| **„Transparenz reduzieren“** (App-Einstellung, GLOBAL, Admin – E2) | wie **deckend**; Scrims ohne Blur |
| `prefers-contrast: more` (pro Gerät, automatisch) | Glas deckend (`cardSolid`), Rand 1 px `label` (hell `#000`, dunkel `#FFF`), clear → `rgba(0,0,0,.72)` + `0 0 0 1px rgba(255,255,255,.7)`; `label2` → `#3A3A3C`/`#D1D1D6`; `sep` hell `.5`, stark `.7`; dunkel `.95` / `rgba(160,160,168,.9)`; Scroll-Kante ohne Blur |
| `prefers-reduced-transparency` | wie „Transparenz reduzieren“ – **nur Chromium**, Safari/iOS kennen die Abfrage nicht (deshalb der App-Schalter) |
| `forced-colors: active` | kein Glas, Systemfarben, Ränder sichtbar |
| `@supports not (backdrop-filter: blur(1px))` | deckend |
| `prefers-reduced-motion` | §6.4 |

**Safari-Grenzen:** `-webkit-backdrop-filter` **und** `backdrop-filter` immer zusammen; **keine** `backdrop-filter: url(#svg)`
(Refraktion nur Chromium; WebKit-PR offen); Maske mit `-webkit-mask-composite: xor` + `mask-composite: exclude`;
Backdrop-Root-Falle: kein Vorfahre eines Glas-Elements mit `opacity < 1`, `filter`, `mask`, `clip-path`,
`mix-blend-mode`, `backdrop-filter` oder `will-change` darauf – sonst sieht das Glas den Seitenhintergrund nicht;
`isolation: isolate` am Glas-Element gegen Artefakte mit `overflow: hidden` + Radius; `linear()` erst ab Safari 17.2 →
`cubic-bezier`-Rückfall (§6.1); nie den `backdrop-filter`-Wert animieren.

---

## 4. Typografie

### 4.1 Schrift

- Nur Systemschrift: `-apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, "Segoe UI", Roboto, sans-serif`
  (auf iPhone/iPad = SF Pro aus dem System, keine Datei ausliefern – Lizenz). Keine Webfonts in Glas (Fontsource lädt
  dann nichts).
- **Zahlen immer `font-variant-numeric: tabular-nums`** (in der Skizze auf der Wurzel gesetzt), **keine Monospace-Schrift**.
- `-webkit-font-smoothing: antialiased`. Tracking übernimmt Safari automatisch; nur die Large-Titles tragen `letter-spacing`.
- Zahlen weiter nur über `formatNumber` (deutsches Komma, `21,5 °C`).

### 4.2 Textstile (Größe/Zeilenhöhe px, Gewicht)

| Stil | Größe/Zeile | Gewicht | Tracking | Einsatz in Glas |
|---|---|---|---|---|
| Large Title | 34/41 | 700 | .37 px | Seitentitel |
| Titel der Übersicht | 30/36 | 700 | .2 px | Name des Zuhauses |
| Title 1 | 28/34 | 700 | .2 px | Hauptraum-Name (Handy), Inspector-Zustand (.36 px), Tonnen-Countdown, Pool-Dauer |
| Title 2 | 22/28 | 700 (600 für Zahlen) | — | Detail-Zustand, Alarm-/Pool-Status, Klima-Soll (Handy) |
| Title 3 | 20/25 | 600 | — | Kartentitel über der Karte, Abschnittstitel in Sheets; Wortmarke 20/700 |
| Headline | 17/22 | 600 | — | Sheet-/Dialogtitel, betonte Zeilen, kleiner Scroll-Titel |
| Body | 17/22 | 400 | — | Listenzeilen, Menüs, Seitenleiste (aktiv 600) |
| Callout | 16/21 | 400 | — | selten |
| Subhead | 15/20 | 400 / 600 | — | Chips, Untertitel, Werte, Knopftext, Links |
| Footnote | 13/18 | 400 / 600 | — | Zustandszeilen, Legenden, Segment-Labels (600) |
| Caption 1 | 12/16 | 400 | — | Achsen, Raumzeile in Kacheln, Kennzahl-Labels |
| Caption 2 | 11/13 | 600 | — | Tab-Beschriftung; LIVE-Badge 11/13 700, .6 px |
| Kennzahl | 34/41 | 600 (Licht-% 700) | — | Energie, Klima-Soll Desktop, Licht-Prozent |
| Wetter groß | 48/54 | 700 | — | Wetter-Sheet (Desktop 48/52) |
| Ziffernblock | 30/36 Handy, 26/30 Desktop | 400 / 500 | — | Alarm-Code |

Mindestgröße 11 px. Hierarchie über Stufen und Gewicht, nicht über freie px-Werte.

### 4.3 Muster

- **Übersicht (seit F127 wie in der App, `HomeCardHead`):** Titel 22/28 700 ohne Symbol, Einzug 4. Führt er weiter, ist er
  selbst der Knopf, dahinter ein Chevron 16 (`label3`, Abstand 6), kein Link am Ende der Zeile. Ein Symbol steht nur davor,
  wenn es etwas meldet (Kamera nimmt nicht auf: rot). Im Bearbeiten-Modus ist der Titel nur Text.
- **Titel über der Karte (übrige Seiten):** Zeile min. 44 px (Handy) / 40 px (Desktop), Title 3, links ein **18-px-Symbol einfarbig**
  (`label2`, Strich 2), rechts optional Link Subhead mit Chevron. Abstand zur Karte 6 px (Handy) / 8 px (Desktop),
  Abstand zum vorigen Block 20 px. Umsetzung ohne Markup: Plan §2.13 (`--g-card-head` 44 px).
- **Satzschreibung** überall („Alle anzeigen“, „Energie heute“); keine Versalien, kein Tracking bei Abschnittsköpfen.
- Link-Farbe: Handy `label2`; Desktop `accentInk` mit Hover-Fläche (Skizze; Desktop-Links 15/500).
- Untertitel/Meta im Kartentitel (Desktop): Subhead 400 `label2` direkt hinter dem Titel („Geräte 4 an“).

---

## 5. Abstände, Raster, Radien, Trefferflächen

### 5.1 Raster

8-pt-Raster mit Feinstufen: **2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 40**.

| | Handy (< 900) | Desktop (≥ 900) |
|---|---|---|
| Seitenrand | 16 | links 28 ab Seitenleiste (Inhalt ab x = 12 + 260 + 28 = 300), rechts 32 (mit Inspector 452) |
| oben | 60 (mit Banner 120) | 92 (mit Banner 136) |
| unten | 132 (Inhalt läuft unter die Tab-Leiste) | 72 |
| Kachel-/Kartenabstand | 10 | Spalten 20, Zeilen 26 |
| Spalten Übersicht | 1 (Karten), Kacheln 2 | nach Inhaltsbreite 4, 3 oder 2, auf einer Linie endend (§5.4) |
| Karten-Innenabstand | 16 (Energie 6 16 16) | 16; Energie 6 20 16; Listenkarten randlos, Zeilen 16–20 eingerückt |
| Chips | Höhe 56, Abstand 10, Reihe bis an den Rand (Rand −16, Innenabstand 16) | Höhe 56, Abstand 10 |

### 5.2 Radien (konzentrisch)

| Element | Radius |
|---|---|
| Inhaltskarte | 26 |
| Kachel (Szene, Gerät, Raum), Gruppe im Sheet | 22 |
| Sheet (mittel rundum, groß oben) | 40 |
| Desktop-Dialog / Inspector / Seitenleiste | 34 / 30 / 28 |
| Menü, Popover | 22 (Mitteilungs-Popover 26); Menüeintrag Desktop 14 |
| Desktop-Dialog-Gruppe | 18–20 |
| Thumbnail groß / klein | 16 / 12; NVR-Kachel Desktop 18 |
| Info-Blase (Energie) | 10 |
| Kapseln (Chips, Knöpfe, Segmente, Tab-Leiste) | halbe Höhe (`999px`); Tab-Leiste 31, Linse 27 |
| Licht-Regler | 32 (Handy 120 × 280), 28 (Desktop 104 × 232) |

**Regel:** innen = außen − Innenabstand (±2 px), sonst Kapsel. Beispiele: Tab-Leiste 31 − 4 = Linse 27; Segment 18 − 3 = 15;
Kamera-Tabs 20 − 3 = 17; Pool-Modus 22 − 3 = 19; Sheet 40 − 16 ≈ Gruppe 22. Nur drei Formtypen: fest, Kapsel, konzentrisch.

### 5.3 Trefferflächen

- **Min. 44 × 44 px** für alles Tippbare (sichtbar kleiner erlaubt: Schließen-Kreis 32 in 44, Energie-Segment 32 in 44,
  Avatar 40 in 44). Absolutes Minimum 28.
- Desktop-Skizze nutzt in Dialogen 40-px-Knöpfe und 36-px-Rundknöpfe → im Code **44 px Trefferfläche** (iPad ist Maßstab).
- Abstand um Elemente mit Fläche ≈ 12, ohne Fläche ≈ 24.
- `touch-action: manipulation` auf Bedienelementen; Langdruck-Ziele `-webkit-touch-callout: none; user-select: none`.

### 5.4 Alles endet auf einer Linie (ab zwei Spalten)

Entscheid Jannick, 30.12.2026 (F155), für jede Seite und jeden Raum, in App und Web. Anlass: „dass ich keine Ordnung in der
Anordnung der Karten erkenne und auch zu viel Leerräume“.

- **Alle Spalten eines Blocks enden unten auf einer Linie.** Die Karten sehen aus wie immer und behalten ihre Höhe; HAPulse
  sucht aus, welche Karte in welcher Spalte steht. Eine Karte über die ganze Breite beendet einen Block.
- **Den Rest gleichen Karten aus, denen man es nicht ansieht:** Listen zeigen so viele Zeilen, wie passen („x weitere“ darunter
  oder alles hinter dem Titel), Bilder und Diagramme werden etwas höher oder niedriger, eine Zeile wächst um höchstens
  14 px. Fehlen am Ende höchstens 16 px, geben dieselben Karten sie noch dazu (höchstens die Hälfte mehr als sonst), denn
  ein so kleiner Versatz sieht nach Fehler aus. Nie eine Karte strecken, damit sie passt.
- **Fast auf einer Linie gibt es nicht:** Fangen zwei Karten nebeneinander höchstens 24 px versetzt an, beginnen sie auf einer
  Linie, soweit die Karten darüber und darunter so viel ausgleichen können; alle Spalten dürfen dafür so viel tiefer enden. Zwei Kameras in einer Reihe haben den Abstand der
  Karten (20 px) und stehen damit genau über den zwei Spalten.
- **Spalten:** höchstens vier, keine schmaler als 290 px; reicht die Breite für lange Wörter nicht, eine weniger. Auf dem iPad
  hochkant und dem Wandtablet zwei. Enden sie mit so vielen, wie passen, nicht auf einer Linie, nimmt HAPulse weniger (bis
  zwei), solange dadurch keine Karte über die ganze Breite geht. Wo nur zwei oder drei Karten übrig sind, kann ein Rest bleiben.
- **Seiten mit wenigen Karten** (seit F163, heute „System“; `sparse` in App und Web): Bleibt ein Rest, zeigen Listen auch weniger Zeilen
  als sonst, mindestens zwei (alles steht hinter dem Titel). Hilft das nicht, bekommt eine Karte die ganze Breite, zuerst der
  Kopf, dann Systemmonitor, Batterien, Aktivität. Eine Aktivität ohne Einträge steht nicht auf der Seite.
- **Räume:** jede Kachelreihe reicht von Rand zu Rand, kleine Abschnitte teilen sich eine Reihe, neben einer hohen Karte
  (Heizplan, Kamera) stehen Abschnitte, die zusammen so hoch sind. Schmalste Kachel 200, Rollladen 270, Thermostat 300,
  Karte 370. Eine einzelne Kachel im Raum bleibt bei 420.
- **Beim Verschieben** legt man die Reihenfolge fest, nicht die Spalte. Im Bearbeiten-Modus und auf dem Handy stehen die Karten
  streng in ihrer Reihenfolge.

---

## 6. Bewegung

### 6.1 Federn

Verbindlich die Handy-Kurven (41 Stützpunkte, gedämpfte Feder). CSS: `--g-spring-*` + Dauer `--g-d-*`.

| Name | Dauer | Charakter | Dämpfung ζ | Rückfall ohne `linear()` |
|---|---|---|---|---|
| `smooth` | .5 s | kein Überschwingen | 0,995 | `cubic-bezier(.3,.6,.04,1)` |
| `snappy` | .35 s | ~4 % | 0,715 | `cubic-bezier(.34,.65,0,1.2)` |
| `bouncy` | .6 s | ~10 % | 0,595 | `cubic-bezier(.34,1.2,0,1.12)` |

```css
--g-spring-smooth: linear(0, 0.0263, 0.0895, 0.1722, 0.2626, 0.3534, 0.4399, 0.5197, 0.5916, 0.6551, 0.7104, 0.7581, 0.7988, 0.8334, 0.8624, 0.8868, 0.9071, 0.9239, 0.9379, 0.9494, 0.9588, 0.9665, 0.9729, 0.978, 0.9822, 0.9857, 0.9884, 0.9907, 0.9925, 0.994, 0.9952, 0.9961, 0.9969, 0.9975, 0.998, 0.9984, 0.9987, 0.999, 0.9992, 0.9993, 1);
--g-spring-snappy: linear(0, 0.0217, 0.0778, 0.1568, 0.2492, 0.3477, 0.4464, 0.5414, 0.6296, 0.7093, 0.7795, 0.8398, 0.8905, 0.932, 0.9651, 0.9908, 1.0099, 1.0234, 1.0323, 1.0375, 1.0398, 1.0398, 1.0381, 1.0354, 1.0319, 1.028, 1.0241, 1.0202, 1.0165, 1.0131, 1.0101, 1.0075, 1.0053, 1.0035, 1.002, 1.0008, 0.9999, 0.9993, 0.9989, 0.9986, 1);
--g-spring-bouncy: linear(0, 0.0371, 0.131, 0.2588, 0.4016, 0.5451, 0.679, 0.7967, 0.8947, 0.9716, 1.0283, 1.0667, 1.0892, 1.099, 1.099, 1.092, 1.0806, 1.0669, 1.0524, 1.0384, 1.0258, 1.015, 1.0063, 0.9997, 0.995, 0.992, 0.9904, 0.99, 0.9904, 0.9913, 0.9926, 0.9941, 0.9955, 0.9968, 0.998, 0.999, 0.9997, 1.0003, 1.0007, 1.0009, 1);
--g-d-snappy: .35s; --g-d-smooth: .5s; --g-d-bouncy: .6s;
```

Skizze: Desktop nutzt leicht andere Stützpunkte (max. Abweichung smooth 0,04 / snappy 0,13 / bouncy 0,07) – eine Kurve für beide.

### 6.2 Grundregeln

- Animiert werden nur `transform`, `opacity`, `filter` (am Element), `clip-path`, `border-radius`; Höhe nur beim Sheet-Detent.
  **Nie** `transition: all`, nie `backdrop-filter`.
- Jede Animation ist abbrechbar und folgt der Geste (Ziehen = 1:1 ohne Transition, Loslassen = Feder).
- Glas erscheint per **Materialisieren** (opacity 0, scale .92, blur 8 px → 1), nie per reinem Fade.
- Jeder Zustand ist im ersten Bild vollständig (kein Element bleibt mitten in der Animation stehen).

### 6.3 Interaktionen

| Interaktion | Bewegung |
|---|---|
| Druck Inhalt (Kachel, Karte, Chip, Knopf) | `scale(.97)` in 90–120 ms ease-out, zurück `smooth` .5 s |
| Druck Zeile | Hintergrund `fill` (150 ms); Hover Desktop `hover` |
| Druck Textlink | Deckkraft .55 |
| Druck Glas | Flex §3.3 + Glanz (120 ms ein, 400 ms aus) |
| Hover Kachel (Desktop) | `translateY(-1px)` + `cardHover`-Schatten, `smooth` .35 s |
| **Tab-Linse** | `translateX` `snappy` .35 s + Dehnung 420 ms ease-in-out (40 %: `scaleX(1.12) scaleY(.94)`); neues Symbol gefüllt + Pop `.9 → 1.15 → 1` 440 ms `cubic-bezier(.3,0,.2,1)`. Umgesetzt langsamer: Linse .75 s, Dehnung 480 ms, Pop 520 ms (K45, `glas/PLAN-ETAPPE-2.md`) |
| **Tab-Leiste minimieren** | runter: ab y > Anker + 24 px → klein (`smooth` .5 s); hoch: y < Anker − 24 px oder y ≤ 40 → groß (`bouncy` .6 s); Beschriftungen blenden zuerst aus (120 ms); Gummiband (y < 0) ignorieren. Umgesetzt langsamer: klein .65 s, groß .75 s (K45) |
| **Großer Titel** | scroll-gekoppelt (y in 4-px-Schritten, max 64): Titel `opacity 1 − y/40`, `scale(1 − .05·min(y/48,1))` (Ursprung unten links); Wetterzeile/Untertitel `opacity 1 − y/28`; Kante `y/40`; kleiner Titel `opacity (y − 24)/28` + `translateY((1 − o)·6px)`; 120–160 ms linear |
| **Sheet öffnen (Morph)** | aus dem Rechteck des Auslösers: translate + scale, Radius `22/scale → 40`, `smooth` .5 s; Inhalt fade 240 ms ab 120 ms; Scrim fade 300 ms |
| Sheet öffnen ohne Ursprung | `translateY(calc(100% + 16px)) → 0`, `smooth` .5 s |
| **Sheet schließen** | zurück ins Rechteck 420 ms `smooth` (bis 70 % deckend, dann 0), Inhalt fade 140 ms; ohne Ursprung 360 ms `cubic-bezier(.4,0,1,1)`; nach Ziehen 320 ms gleiche Kurve; Scrim 320 ms ease-in |
| **Detent / Ziehen** | Höhe/Einzug/Radius `snappy` .35 s; Ziehen folgt 1:1; im großen Detent nach oben Gummiband ×0,2; Scrim-Deckkraft `1 − dy/500` |
| Sheet-Inhalt tauschen | 300 ms `smooth` (`translateY(10px)` + fade) |
| Gestapelte Seite (Bestätigung) | von rechts `translateX(100%) → 0` `smooth` .5 s; darunter −25 % + `brightness(.86)` |
| **Desktop-Dialog** | Fläche morpht aus dem Auslöser .52 s `smooth` (Radius `22/scale → 34`, Deckkraft voll ab 18 %); Inhalt ab 40 %; schließen .44 s `cubic-bezier(.32,.72,0,1)` |
| **Inspector** | `translateX(460px) → 0` .55 s `smooth`; raus .38 s, Deckkraft → .6 |
| Seitenleiste ein-/ausklappen | Breite 260 ↔ 72 `snappy` .55 s; Labels Deckkraft .2 s; Nav-Linse `translate` .45 s `snappy` + Dehnung `scale(.97, 1.16)` |
| **Kontextmenü** | Langdruck 550 ms; Vorschau `scale(1 → 1.04)` `bouncy` 420 ms + `liftContext`; Menü `scale(.6)` + blur 6 px → 1, `snappy` 420 ms, 40 ms später, Ursprung = Kachelmitte; zu: fade 180–260 ms |
| **Avatar-Menü** | wächst aus dem Avatar: `scale(.16,.3)` + blur 4 px → 1, `snappy` 460 ms, Ursprung `230px −28px`; Inhalt fade 200 ms ab 110 ms; zu 280 ms `cubic-bezier(.4,0,1,1)` |
| **Wischen** | Richtungsentscheid nach 8 px; folgt dem Finger; Loslassen `snappy` .35 s |
| **Toggle** | Kreisfarbe 300 ms + Puls `1 → 1.12 (35 %) → 1` .6–.7 s `bouncy` |
| **Szene aktivieren** | Ring-Sweep `stroke-dashoffset 126 → 0` 760 ms `cubic-bezier(.3,0,.2,1)`, am Ende ausblenden; Kachelfläche 350 ms |
| **Zahlen rollen** | neu von unten (70 %) + fade 380 ms `snappy`; alt nach oben 260 ms ease-in; Richtung nach Änderung (Thermostat, Licht-%, Klima) |
| **Zustand wechselt** (Schloss, Tür, Person, Garage, Chip, Tafel) | neues Wort und Symbol blenden 250 ms ein, die Flächenfarbe gleitet 250 ms (`StateSpan`, `state.css`); beim ersten Anzeigen nichts |
| **Zeilen und Karten kommen, gehen, tauschen** | die anderen gleiten .5 s `smooth` an ihren Platz, Neues blendet 250 ms ein, die Listenhöhe gleitet mit; in einem Fenster im Takt des Fensters (.35 s `snappy`) (`RowsMotion`) |
| **Zahl eines anderen Zeitraums** | zählt in .45 s zum neuen Wert (`Counting`) |
| **Verlauf, Gerätebalken** | zeichnen sich .6 s von links; Balken und Verläufe der Energie- und Batterieseite erst, wenn ein Drittel zu sehen ist (`seen`) |
| **Assistent** | neue Nachricht `translateY(32px)` + fade .4 s `smooth`; die Seite gleitet mit dem Ende mit, bis jemand selbst scrollt (`useFollowEnd`) |
| Start der Übersicht | Platzhalter blenden 200 ms über den Karten aus |
| Regler | Klick: Füllung `snappy` .35 s; Ziehen ohne Transition; Kapsel `scale(1.04)` beim Ziehen |
| Segment | Linse `snappy` .35 s (Desktop .4 s) |
| Schalter | Knopf `translateX(20px)` `snappy` .35 s; Spur 250 ms |
| Klima-Bogen | `stroke-dashoffset` `bouncy` .6 s (Desktop `dasharray` `smooth` .6 s); Farbe 350 ms |
| Rollladen-Bogen | 1,4 s `cubic-bezier(.4,0,.2,1)` (zeigt die Fahrt) |
| **Energie-Balken** | `scaleY(0 → 1)` .6 s `bouncy`, Versatz i × 14 / 40 / 9 ms (Tag/Woche/Monat), beim ersten Anzeigen und je Zeitraumwechsel; Kennzahl `translateY(6px)` + fade .45 s `smooth`; Blase `scale(.88 → 1)` .3 s `snappy`, Position .35 s `snappy` |
| Bildschirm-Eintritt | Abschnitte `translateY(8px)` + fade 420 ms `smooth`, 25 ms versetzt, max. 6 Stufen |
| Tab-Wechsel | Überblendung 160 ms + 6 px Anstieg |
| Kamera öffnen | Bild aus der Kachel zur Bühne 540 ms `smooth` (`clip-path: inset(… round …)`), zurück 480 ms in die Kachel der Seite, von der aus die Kamera geöffnet wurde, an derselben Scrollstelle; Name und Zustand der Kachel blenden danach 200 ms ein; ohne Kachel mit Bild, die mindestens zur Hälfte zu sehen ist, schließt das Bild an Ort und Stelle (`scale(.92)` + Ausblenden 270 ms) |
| Bearbeiten | Badges `scale(.2 → 1)` .5 s `bouncy`, versetzt; Desktop „Bearbeiten“ (Glas, → `scale(.7,1)` + blur 6 px + fade) ↔ „Fertig“ (prominent, `scale(1.4,1) → 1` .55 s `snappy`); **kein Wackeln** |
| Code falsch | Schütteln 420 ms (−10 / 9 / −6 / 4 px) |
| Live-Punkt | Deckkraft 1 → .35 → 1, 2 s, unendlich |
| Toast | `translateY(16px) scale(.96)` → 1, 420 ms `snappy` (Desktop .5 s + blur 6 px) |

### 6.4 Reduzierte Bewegung (`prefers-reduced-motion: reduce`)

| Normal | Reduziert |
|---|---|
| jede Bewegung (Morph, Slide, Push, Zoom, Inspector) | Überblendung 200 ms ease |
| Druck-Skalieren, Glas-Flex | kein Skalieren, Deckkraft .6 |
| Puls, Sweep, Dehnung, Pop, Anheben, Schütteln, Live-Punkt | entfällt |
| Balken wachsen, Ziffern rollen | Fade 200 ms |
| Tab-Leiste minimieren | Zustandswechsel ohne Animation |
| Exit-Animationen | `fade-out` 200 ms |
| erlaubt | Farbübergänge (`background-color`, `color`, `box-shadow`, `stroke`) 200 ms |

---

## 7. Komponenten-Katalog

Notation: Maße in px; „Skizze H/D“ = Handy/Desktop. Gemeinsame Zustände (gelten für alle, sofern nicht anders genannt):

| Zustand | Regel |
|---|---|
| default | wie beschrieben |
| pressed | §6.3 (Inhalt .97, Zeile `fill`, Glas Flex + Glanz, Link .55) |
| hover (nur Desktop/Zeiger) | Zeilen/Links `hover`, Kacheln −1 px + `cardHover`, Nav-Einträge `hover` (nicht der aktive) |
| active/selected | Akzent nur als Auswahl (Linse, Häkchen `accentInk`, aktiver Tab `tabInk`); Zustandsfarbe für „an“ |
| focus-visible | `outline: 2px solid var(--g-focus)` (= `accentInk`), `outline-offset: 2px`; auf Glas über einem Bild und auf Bildern nach §2.5 Regel 7 |
| disabled | Deckkraft .4 (Knöpfe) bzw. .35 (Klima aus), kein Druckeffekt, `aria-disabled`/`disabled` |
| loading | Wert „–“, Knopf zeigt Ring-Spinner 16–20 px (`label2`, 1 s linear) statt separatem Spinner; Banner-Symbol dreht |
| empty | HAPulse-Leerzustand im Glas-Look (§7.31) |

### 7.1 Tab-Leiste (Handy)

- **Anatomie:** schwebende Glas-Kapsel, `left 16`, `bottom 22` (+ `env(safe-area-inset-bottom)`), Breite = Viewport − 32
  (358 bei 390), Höhe 62, Radius 31, Tönung ≥ .6, Innenabstand 4. Fünf Einträge (je flex 1, Höhe 54, Radius 27):
  Symbol 24 (Strich 1,75), Abstand 2, Beschriftung Caption 2 (11/13 600). Linse 70 × 54, Radius 27, `lens`.
- **Inhalt:** erste vier sichtbaren Nav-Einträge in Nutzer-Reihenfolge + Mehr (≤ 5 → alle). „Räume“ und „Mehr“ öffnen Sheets
  (`aria-haspopup="dialog"`).
- **Zustände:** aktiv = `tabInk` + gefülltes Symbol (`fill: currentColor`, Detail-Punkte mit `stroke: var(--g-bg)`) +
  Linse; inaktiv = `label`. **Minimiert:** Glasfläche `scale(.1453, .8387)` mit Ursprung unten links (→ 52 × 52 Kreis),
  Radius `179px / 31px` (kompensiert), Füllung .84 (ohne Linse braucht das Symbol sie über dunklen Bildern), aktives Symbol wandert in den Kreis (`translate(26 − cx, 12.5px)`), übrige
  `opacity 0` + `scale(.5)`, Beschriftungen aus; unsichtbarer 52-px-Knopf „Tab-Leiste einblenden“; `--flex 1.1`.
  **Versteckt** (Sheet, Kontextmenü, Kamera): `translateY(14px) scale(.94)`, Glas fade + blur 8 px.
- **Hell/Dunkel:** Glas regular; Linse deckend `#E6E6E9` / `#3C3C3D` (Skizze: `rgba(120,120,128,.16)` / `rgba(255,255,255,.14)`; Etappe 7, K109, §2.5 Regel 2).
- **A11y:** `<nav aria-label="Hauptnavigation">`, `aria-current="page"`, Tab-Reihenfolge bleibt; minimiert nur der
  Einblenden-Knopf fokussierbar. Fokusring innen (−2 px) in der Schriftfarbe des Eintrags (`label` auf dem Glas, `tabInk`
  auf der Linse), beim Einblenden-Knopf ebenso: das Glas zeigt, was darunter scrollt, über einem Kamerabild hatte `focus`
  2,5:1 (Etappe 7, K109, §2.5 Regel 7).

**Tablet im Hochformat** (Jannick, 27.12.2026, „Oben wie auf dem iPad“, seit F136; `app/glas/GlasTopTabs.tsx`,
`styles/glas/toptabs.css`): Von 600 bis 899 px Breite und ab 480 px Höhe (iPad hochkant, Wandtablet 601 × 962) ersetzt eine
Leiste oben die Tab-Leiste unten.

- **Anatomie:** Glas-Kapsel, `top 12`, seitlich mindestens 16, so breit wie ihr Inhalt und mittig, Höhe 46. Alle sichtbaren
  Seiten als Wörter 15/20 600 ohne Symbol und ohne „Mehr“, Linse 38. Passt nicht alles hinein, lässt sie sich wischen; die
  Ränder laufen aus, und ein Pfeil je Seite blättert. Der gezeigte Eintrag steht immer im Bild. Sie wird beim Scrollen
  nicht kleiner.
- **Darunter:** Titelzeile, Avatar und „⋯“ beginnen unter der Leiste. Die Variablen `--g-bar-top` und `--g-bar-bottom`
  (`shell.css`) sagen allen anderen Teilen, wie viel Platz oben und unten belegt ist: neue schwebende Teile rechnen damit,
  nie mit festen 84 px.
- **„Räume“** öffnet die Raumliste als Blase (320 breit) unter dem Wort. Hinweise stehen zu zweit nebeneinander.
- **Kameraseite:** ohne Leiste, wie auf jeder Breite. Ein quer gehaltenes Handy (unter 480 px hoch) behält die Tab-Leiste
  unten.
- **A11y:** gleiches `nav` wie unten, `aria-current="page"`; die Pfeile sind für Vorlesen und Tastatur unsichtbar, der Fokus
  holt jeden Eintrag ins Bild.

### 7.2 Seitenleiste (Desktop ≥ 900)

- **Anatomie:** Glas-Panel `left/top/bottom 12`, Breite 260 (Leiste 72), Radius 28, Innenabstand 12, Tönung .5.
  Kopf 48: PulseLogo-Kachel (Akzent) + „HAPulse“ 20/25 700 (.2 px). Gruppenköpfe 13/18 600 `glassLabel2`
  (Höhe 26 erste, 34 weitere; Text unten bündig, Einzug 12). Einträge 40 hoch, Kapsel, Innenabstand 0 12 0 13, Abstand 12,
  Symbol 20 + Body 17 (aktiv 600), Abstand zwischen Einträgen 2. Linse 40 hoch `lens`.
- **Gruppen (fest, E10):** Zuhause (Übersicht, Räume, Szenen, Automationen) · Bereiche (NVR, Pool, Sicherheit, Energie,
  Musik, Geräte) · System (System, Einstellungen); Reihenfolge innerhalb = Nutzer-Reihenfolge; im Bearbeiten-Modus flache
  Liste wie HAPulse.
- **Status-Pille (unten):** min. 52, Radius 18, `fill`; Kreis 26 in Zustandsfarbe mit Glyphe `glyphDark` (OK: Grün +
  Haken; unbekannt: `label3` + ?); Titel 15/19 600 („Alle Systeme normal“ / „N nicht verfügbar“ …), darunter
  „Heimstatus“ 12/16 `glassLabel2` → System. Darunter Einklapp-Knopf 44 × 36, Chevron `glassLabel2`.
- **Räume** hat Chevron und öffnet ein Glas-Popover (280 breit, Tönung .88, Einträge 44, Radius 14, Symbol + Name 17 + ›).
- **Zustände:** aktiv = Linse + Symbol `accentInk` + 600; inaktiv Symbol `glassLabel2`; hover `hover`; eingeklappt =
  Breite 72, Beschriftungen Deckkraft 0, Gruppenköpfe werden 0,5-px-Trennlinien, `title`-Tooltips; Bearbeiten = Auge-Knopf
  32 (`fill`) rechts, Übersicht/Einstellungen ohne Auge, ausgeblendete Einträge .4.
- **A11y:** `aria-current`, `aria-expanded` am Einklapp-Knopf, Popover `role="menu"` mit Pfeiltasten/Esc.
- Hinweis: iOS 27 färbt Sidebar-Symbole wieder im Akzent – Glas bleibt bewusst einfarbig (D30), nur der aktive Eintrag trägt Akzent.

### 7.3 Kopf Desktop

- **Anatomie:** `top 16`, Höhe 56, von Inhaltsrand links bis `padR`, Abstand 10, Reihenfolge:
  [Zurück 48 Glas-Kreis – nur Raumseiten] · **Wetter-Pille** (nicht auf der Übersicht, dort §7.4; 44, Kapsel,
  `card` + `card`-Schatten, Symbol + „14 °C“ 600 + Zustand `label2`, 15/20) · **[Mitteilungen]** Glas-Kapsel 48
  (Innenabstand 2) mit Glocken-Knopf 44 + Badge (min. 18, `#D70015`, Weiß 11/18 700, „9+“) · **[Bearbeiten]** Glas-Kapsel
  124 × 48, Text 17/22 500 ↔ „Fertig“ 92 × 48 prominent (17/22 600, Schatten `0 6px 16px rgba(0,0,0,.16)`) ·
  **Avatar** 44 (Kreis 40, `accentSoft`, Initiale 17/22 600 `label`) → Einstellungen bzw. SaaS-Kontomenü.
- **Regel:** Das Wetter ist **deckend** (Inhalt), nur Mitteilungen und Bearbeiten sind Glas; Avatar ohne Hintergrund-Glas.
  Kopf auf **jeder** Seite; Bearbeiten nur auf Seiten mit Bearbeiten-Modus.
- **Mitteilungs-Popover:** 392 breit, `top 78`, rechtsbündig unter der Glocke, Radius 26, Tönung .88, Innenabstand 8; Kopf
  „Benachrichtigungen“ 17/600 + „Alle schließen“ (`accentInk`); Einträge Radius 18, Symbol-Kachel 30 (Radius 9, Soft +
  Ink), Titel 15/600, Text 13 `label2`, Zeit 12; × 36 (Kreis 26 `fill`); Wischen → Verwerfen; Hinweis 12 `glassLabel2`.

### 7.4 Kopf Handy

- **Titel der Übersicht (seit F127 wie in der App, Jannick, 26.12.2026, „Mit Tageslicht“; `HomeTitle`):** Datum 15/20 600
  `label2`, darunter die Begrüßung nach der Tageszeit mit dem Vornamen (Person am HA-Konto, sonst das Konto), h1 28 700; passt
  sie nicht in eine Zeile, wird sie erst kleiner und verliert dann den Namen. Beim Scrollen steht der Name des Zuhauses als
  kleiner Titel in der Kante. Auf jeder Breite gleich.
- **Tageslicht (`HomeSky`):** 440 px hoher Verlauf hinter dem Rahmen, von `--g-sky-<Tageszeit>-top` über `-middle` in
  `bg`; Morgen (5–12 Uhr) warm, Tag (12–17) blau, Abend und Nacht violettblau (Core `daylight.ts`, `DAY_SKY`). `label2`
  hält darauf 4,5:1. Das Glas darüber hebt die Sättigung nicht an, sonst würde das Hellblau türkis.
- **Wetterzeile** als Knopf (min. 44, Rand −6 0), seit F127 auf jeder Breite (die Wetter-Pille im Kopf entfällt auf der
  Übersicht): Wettersymbol + „**14 °C** · Teilweise bewölkt“ 17/22 `label2` + Chevron → Wetter-Fenster. Seit F129 steht der
  nächste Wechsel dahinter („Regen ab 17 Uhr“, Core `weather.ts`); reicht der Platz nicht, wird er zuerst gekürzt. Danach
  Chips, Hinweise, Rest.
- **Avatar:** Knopf 44 (`top 8`, `right 14`), Glas-Kreis 40 (Tönung .6), Initiale 17/22 600; **roter Punkt** 11 × 11
  `#D70015` mit 2-px-Ring in `bg` (`top 4`, `right 4`) bei Mitteilungen.
- **Avatar-Menü:** Glas-Menü 250 breit, `top 58`, `right 16`, Radius 22, `sheetFill`, Einträge min. 48, Body 17, Symbol 20
  davor, keine Trennlinien (iOS 27): „Mitteilungen“ mit „3 ungelesen“ darunter → Mitteilungs-Sheet · „Bearbeiten“ (nur wer darf; im Modus „Bearbeiten
  beenden“ + Haken) · „Einstellungen“ (bzw. SaaS-Kontomenü). Hintergrund `avDim` (.10 / .36) + `blur(10px) saturate(120%)`.
- **Bearbeiten an:** zusätzlich Kapsel „Fertig“ 40 hoch (Innenabstand 0 16, 17/22 600, prominent) links neben dem Avatar
  (`right 66`), erscheint per Materialisieren.
- **Zurück** (nur geschobene Seiten): Glas-Kreis 44 `top 8`, `left 16`, Tönung .5.
- **A11y:** Avatar `aria-haspopup="menu"`, `aria-expanded`, Label „Konto Anna, 3 neue Mitteilungen. Menü öffnen“.

**Start der Übersicht** (Jannick, 26.12.2026, wie in der App; Web seit F134): Solange Home Assistant noch nicht
geantwortet hat, stehen Datum und Begrüßung schon echt da (Name und Hauptraum vom letzten Mal, nur auf diesem Gerät
gemerkt, beim Abmelden gelöscht). Wetter, Chips und Karten sind graue Formen (`fill` auf `card`) an derselben Stelle
mit dem Lichtschimmer aus §7.37, bei reduzierter Bewegung stehen sie still. Nie alte Werte zeigen. Leiste und Seitenleiste sind echt.
`components/home/HomeStart.tsx`, `styles/glas/home-start.css`.

### 7.5 Chips (nur auf der Übersicht)

Personen · Licht · Klima · Türen & Fenster · Garage · Schlösser · Alarm · Pool · Medien – jeder öffnet sein Fenster als
Sheet/Dialog. Seit F127 wie in der App: eine Reihe unter der Wetterzeile, zum Wischen, auf keiner anderen Seite.

- **Anatomie:** Kapsel 56, `card`, Abstand 10, Kreis 40 mit Symbol 21, daneben zwei Zeilen: Titel 15/20 600, Wert 13/18 `label2`.
- **Farbe nur am Kreis:** Licht an Gelb, Heizen Orange, Kühlen Blau, Tür oder Fenster offen Orange, Garage oder Schloss
  offen Rot, Alarm scharf Grün, Pool läuft Türkis, Musik läuft Blau; sonst `fill` mit `label2`.
- **Klima:** vom kältesten bis zum wärmsten Raum („20 bis 21°“, Core `climateSpan`), öffnet das Fenster „Klima“. Fehlt ohne
  Thermostat und im Bearbeiten-Modus.
- **Bearbeiten:** Auge-Badge am Chip; ausgeblendet .4.
- **A11y:** Liste `role="list"`, `aria-label="Licht, 6 an"`.

### 7.6 Hinweise (neu, nur Abweichungen)

Seit F119 wie in der App, auf jeder Breite gleich (`HintsCard`, `styles/glas/home-lists.css`).

- **Bis 599 px:** Abschnitt „Hinweise“ (Titelzeile wie §4.3, Glocke einfarbig), Listenkarte Radius 26; Zeile min. 60, Kreis 32
  mit Symbol, Abstand 12, Titel 17 + Orte 13 `label2`, Chevron `label3`; Trennlinie ab Textbeginn (60).
- **Ab 600 px:** je Hinweis eine Kachel, nebeneinander ab 290 px Breite.
- **Farbe:** Kreis voll in der Farbe des Hinweises: Orange, **kritisch** (Garage offen, Schloss offen, Alarm ausgelöst,
  Wasser/Rauch) Rot, reine Information („Heizplan fehlt“) Blau.
- **Inhalt/Logik:** Plan §2.11 (Tabelle der Arten, Tür ≥ 10 min); leer → **keine** Karte; Tipp öffnet das passende Sheet
  („Tippen zum Schließen“). Beispiel: „2 Fenster offen · Schlafzimmer, Bad“, „Restmüll morgen · Di., 7. Okt.“.

### 7.7 Szenen-Kachel

Eine Kachel für Übersicht, Raum und die Seite „Szenen“, auf dem Handy wie am Desktop (`components/scenes/SceneTile.tsx`,
seit F110 wie in der App).

- **Kachel:** liegend, min. 64 hoch, Radius 22, Innenabstand 0 10 0 14, Abstand 10; Kreis 36, daneben Name 15/20 600
  (höchstens zwei Zeilen, ohne den Raumnamen) und darunter 13/18 `label2`: „Aktiv“, sonst „6 Geräte“ bzw. „Nicht
  verfügbar“ (dann ohne Aktion).
- **Raster:** 2 Spalten, Abstand 10, ab 630 px Kartenbreite 4. Auf der Seite „Szenen“ stehen die Räume in 1 Spalte bis
  719 px, sonst 2, ab 1030 px 3, ab 1380 px 4 (Breite des Inhalts), ohne Lücken untereinander. Der Raumname über den
  Kacheln öffnet den Raum.
- **Zustände:** **aktiv** = Fläche `tileOn` + `tileLift` (Desktop `tileOnDesktop`), Kreis in Vollfarbe der Szene mit Glyphe
  (`glyphDark` auf Gelb/Orange, Weiß auf Lila/Indigo), **Ring** 46 × 46 (r 20, Strich 2,5, `dasharray 126`) in Szenenfarbe,
  `aria-pressed="true"`; **inaktiv** = `tileOff`, Kreis `fill` mit Ink-Glyphe (≥ 3:1 – nie helles Lila/Grau).
- **Interaktion:** Tipp aktiviert (Sweep + Puls), Langdruck → Kontextmenü (Aktivieren, Details, Aus Favoriten, Raum öffnen,
  Ausblenden). Kopf-Link „Alle Szenen ›“; Leerzustand wie HAPulse.

### 7.8 Hauptraum-Karte

Entfällt seit F155 (Entscheid Jannick, 30.12.2026): Auf der Übersicht stehen keine Räume mehr.

### 7.9 Energie-Karte (exakt nach finaler Skizze, `g5e-*`)

- **Kopf:** „Energie heute“ + „Details ›“. Karte Innenabstand 6 16 16 (Desktop 6 20 16), `tabular-nums`.
- **Segment Tag | Woche | Monat:** Trefferfläche 44, sichtbare Spur 32 (`fill`, Radius 16, oben/unten 6 frei), Linse 28 hoch
  (Radius 14, `seg` + `segShadow`, Breite (100 % − 4)/3, gleitet `snappy`), Labels 13/18 600 `label`; `role="radiogroup"`.
- **Kennzahl (Apple Health):** Label 13/18 600 `label2` („Verbrauch heute“ / „Verbrauch, letzte 7 Tage“ / „… 30 Tage“);
  Zahl 34/41 600 + „kWh“ 17/22 600 `label2`; Zeile 15/20: Sonne (Solar-Ink) + „12,1 kWh“ 600 + „PV-Ertrag“ `label2`;
  Vergleich 13/18 `label2` („−12 % ggü. gestern“).
- **Diagramm:** Höhe 132 (Desktop flex, min. 124, max. 210), Abstand oben 22; Achse **rechts** (40 breit, 44 reserviert),
  Achswerte 12/16 `label2` (Tag 0 / 1 / 2 kWh, Woche/Monat 0 / 10 / 20 kWh; oberster mit Einheit); Raster: Grundlinie
  durchgezogen `sepStrong`, übrige gestrichelt (2 px Strich, 3 px Lücke); **Ø-Linie** gestrichelt (4/3) in `label` mit
  Deckkraft .7, Label „Ø“ 12/16 600 rechts; Achswert in < 10 % Abstand zur Ø-Linie ausblenden.
- **Balken:** gestapelt, **Netz unten `chartNetz`**, **Solar oben `chartSolar`** + hell `inset 0 0 0 1px #A67C00`, Fuge
  1,5 px zwischen beiden; nur oben gerundet. Je Zeitraum: Tag 24 Spalten, max. 14 breit, Radius 4, Abstand 3; Woche 7, max. 26,
  Radius 6, Abstand 4; Monat 30, max. 10, Radius 3, Abstand 3. Mindesthöhe 1,5 %. **Zukunft:** 3-px-Stummel `fill`.
  X-Achse 12/16 `label2` (Tag „0 · 6 · 12 · 18 Uhr“, Woche Wochentage zentriert, „Heute“, Monat Datumsmarken).
- **Info-Blase:** Tipp (bzw. Hover mit Maus) auf Balken → übrige Balken Deckkraft .35, senkrechte Linie 1 px `sepStrong`
  vom Balken bis 30 px unter Oberkante, Blase oben (`top −16`, Innenabstand 5 10, Radius 10, `card2`): Zeitraum 12/16 `label2`
  („14–15 Uhr“), Wert 15/20 600 „1,2 kWh“ + „ · 0,8 Solar“ 13 `label2`; horizontal geklemmt auf 82 px vom Rand. Erneuter
  Tipp oder Esc schließt.
- **Legende** (Abstand 12, 13/18 `label2`): Punkt 8 Netz, Punkt 8 Solar (mit Rand hell), rechts „Ø 0,5 kWh je Std.“.
- **A11y:** Balkengruppe mit Gesamtbeschreibung; ein Balken im Tab-Fokus, Pfeile ←/→, Pos1/Ende, Esc; jeder Balken
  `aria-label` „14–15 Uhr (läuft noch): 1,2 kWh, davon 0,8 kWh Solar“, `aria-pressed`.
- **Leer/nicht eingerichtet** (F124): Kopf „Energie“ ohne „Details ›“, darunter dieselbe Hinweis-Karte wie auf der Energie-Seite
  (`EnergyNotConfigured`, Leerzustand §7.31: Kreis 56, Titel, Text, Knopf 48 in Primärfarbe), mit dem kurzen Text der
  Übersicht und Innenabstand 22 20; ohne HA-Adresse kein Knopf.

### 7.10 Favoriten

Seit F119 wie in der App: Die Karte „Geräte“ heißt „Favoriten“ und zeigt alle Favoriten, auch die ausgeschalteten
(ausgenommen nicht erreichbare), auf jeder Breite als Kacheln (`DevicesCard`, `GlasDeviceItem`, `styles/glas/home-cards.css`).
Dieselbe Kachel steht in den Räumen (§7.17). Welche Geräte vorkommen und wie sie aussehen, regelt Core `overviewPage.ts`.

- **Raster:** ohne Karte dahinter, Abstand 10, so viele Spalten wie passen: ab 150 px je Kachel, ab 600 px Fenster ab 210.
- **Kachel:** min. 76 hoch, Radius 22, `card`. Links Schaltfläche 44 mit Kreis 36 = **Schalten**; daneben Name 15/20 600
  (höchstens zwei Zeilen, mit dem Raumnamen davor) und Zustand 13/18 `label2` („An · 80 %“) = **Detail**. An: `tileOn` + `tileLift`,
  Kreis in der Farbe der Art: Licht Gelb, Schalter und Saugroboter Grün, Lüfter Türkis, Medien Blau.
- **Zustände:** Puls beim Umschalten; Langdruck 550 ms → Kontextmenü. Ohne Favoriten die Anleitung mit dem Stern.
- Kopf: „Favoriten“ + „Alle Geräte ›“ (`label2`).

### 7.11 Klima-Karte

Seit F128 wie in der App, eine Gestalt für alle Breiten.

- **Ring** 164 (Karte unter 340: 144, unter 290: 128), Strich 14, 270°, unten offen; Spur `fill2`, Wert Orange beim Heizen, Blau
  beim Kühlen, sonst `label3`, mit weichem Schein nur beim Heizen und Kühlen. **Griff** 26 (weiß, Punkt 8 in der Farbe,
  Trefferfläche 52, beim Ziehen × 1,23): nur er nimmt den Finger, erst nach 5 px, gesendet wird einmal beim Loslassen;
  Pfeiltasten gehen einen Schritt. **Ist-Punkt** 7 `label` innen am Ring. Mitte Soll (20,5 % des Rings, 600) + „Soll“ 13.
- **Daneben** Raum 17/600, „Aktuell 20,5 °C“ 15 `label2`, Aktion 15/600 in Farbe mit Flamme oder Flocke, − / + 44 rund (`fill`).
- **Räume** als Leiste zum Wischen bis an den Kartenrand: Chips 56 hoch, Radius 18, `fill`, Name 13/600 + Temperatur 15;
  gewählt `accentSoft` + 2 px Akzent + Name in `accentInk` (`role="radiogroup"`). In Größe L brechen sie um. Mit der Maus
  erscheint ein schmaler Rollbalken.
- **Luftfeuchte** darunter: Titel 13/600, je Gerät eine Zeile (Name, was es tut, Wert) → Detail.
- **Fenster** (Titel): je Thermostat eine Kachel mit − / Wert / +, der Heizplan darunter, dann die Luftfeuchte; ab 720 zweispaltig.

### 7.12 Rollläden-Karte

Seit F128 wie in der App, eine Gestalt für alle Breiten.

- **Fenster** 128 × 148 (schmale Karte 100 × 132), Radius 22: Himmel in Türkis (nachts Indigo) mit Fensterkreuz, davor der
  Rollladen mit Lamellen alle 9 px und Unterkante 3; ganz offen bleibt eine Leiste von 8. **Griff** 36 × 6 unter der Kante
  (Trefferfläche 72 × 44), nur wenn eine Stellung gesetzt werden kann: ziehen und loslassen sendet einmal.
- **Daneben** Raum 17/600 mit Chevron (→ Fenster), Zustand 22/600 („Geschlossen“, „49 % offen“, „In Bewegung“), Anzahl 13,
  Knöpfe **Auf / Stopp / Zu** 44 rund (`fill`); was nichts mehr bewirkt, ist blass.
- **Räume** als Leiste wie beim Klima, mit kleinem Rollladenbild 36; Rollläden in nur einem Raum: die Leiste zeigt die
  einzelnen → Detail.
- **Fenster** (Titel): „Alle öffnen“ / „Alle schließen“, je Raum mit einem Rollladen eine Zeile (Bild 48, Name, Zustand,
  Knöpfe), Räume mit mehreren als Gruppe („2 von 3 offen“); ab 720 zweispaltig.
- Garagentore sind ausgeschlossen.

### 7.13 Sicherheit-Liste

Seit F119 wie in der App, auf jeder Breite dieselbe Liste.

- **Inhalt (7 Zeilen):** Alarm, Schlösser, Garage, Fenster, Türen, Bewegung, Kameras. Schlösser, Garage, Fenster und Türen
  öffnen ihr Fenster und haben einen Chevron, die übrigen zeigen nur ihren Wert.
- **Zeile:** min. 52, Symbol 22 (Spalte 24, Abstand 16), Titel und Wert 17/22, Chevron `label3`; passt der Wert nicht neben den
  Titel, steht er darunter. Normal: Symbol und Wert `label2`. **Warnung** (Fenster oder Tür offen, wird scharf, Schloss
  oder Tor nicht erreichbar, Kamera nimmt nicht auf): `warnInk`, Wert 600. **Alarm** (Schloss oder Tor offen, Alarm
  ausgelöst): `redInk`, Wert 600. **Bewegung:** `blueInk`. Keine farbigen Flächen.
- Alles OK → Fußnote „Alle Sensoren normal“ 13 `label2` unter der Karte. Link „Details ›“ → Sicherheit.

### 7.14 Müll-Karte

- **Liste (seit F119 auf jeder Breite gleich):** Zeile min. 60: Tonnenpunkt 14 (Tonnenfarbe, Ring `inset 0 0 0 .5px sep`)
  in Spalte 24 + 16, Name 17 + Datum 15 `label2`, rechts Countdown 17 `label2`, Chevron. Die nächste Tonne steht oben, ihr
  Name und Countdown 600 in `label`. Passt der Countdown nicht neben den Namen, steht er unter dem Datum.
- **Tonnen-Sheet:** Kopf-Gruppe (Kachel 56 Radius 18 in Tonnen-Soft + Ink, Countdown 28/34 700 – heute/morgen `warnInk`
  –, Datum 15), „Nächste Termine“ (Liste min. 48, Datum + „ (verlegt)“ 600 `warnInk`, Countdown `label2`).

### 7.15 NVR-Karte (Sentinel)

- **Handy:** Kamerabild 220 hoch, Radius 26, `object-fit: cover`, Verläufe oben/unten (§3.6); oben links **clear**-Kapsel
  32 hoch (Radius 16, Innenabstand 0 14 0 12): Live-Punkt 8 (pulsierend) + „Einfahrt · Live“ 15/600 Weiß; unten links
  „63 heute · vor 19 Min.“ 15/600 Weiß mit Textschatten. Tipp → Kameraseite (Zoom aus der Kachel). Darunter
  **Ereignisse** horizontal (Abstand 10, bis zum Rand): Karte 150 breit, Bild 150 × 112 Radius 16, Zeit 15/600,
  Klasse 13 `label2` → Kamera **an diesem Moment**.
- **Desktop (seit F46, Entscheid Jannick 12.10.2026: wie das Handy):** derselbe Aufbau ohne Kartenfläche; die Streifen
  enden am Rand der Karte, eine Kamera ist höchstens 360 breit (bei mehreren schaut die nächste herein). Mit Zeiger, der
  schweben kann, liegt an jedem Ende, das weiter scrollen kann, ein Glas-Kreis 36 mit Pfeil (seit Paket 0.21.0 im Paket `@sentinel-nvr/web`, `GlassNvr`), sichtbar,
  solange der Zeiger über dem Streifen ist, mittig auf den Bildern; er blättert 80 % der Breite (bei reduzierter
  Bewegung ohne Animation). Er ist nur für den Zeiger (`tabIndex -1`, `aria-hidden`), per Tastatur scrollt der Fokus.
  Vorher: Kachel 16:10 mit Name 20/700 + Badge und Ereigniszeilen mit Bild 92 × 69.
- Link „Alle anzeigen ›“ → NVR. Offline/Fallback/REC wie HAPulse (Inventar J).
- **NVR-Übersicht (seit F44):** dieselben Kacheln und Ereignisse als Abschnitte „Kameras“ und „Ereignisse“, alle Kameras
  und alle letzten Ereignisse. Handy: Kacheln 16:10 statt 220 hoch (zwei Spalten ab 300 px je Kachel), Ereignisse als
  Streifen bis zum Bildschirmrand; ab 900 px (seit F46) Kacheln mit Kapsel in zwei Spalten, darunter die Ereignisse als
  Streifen bis zum Inhaltsrand mit den Pfeil-Knöpfen. Vor heute steht der Tag vor der Uhrzeit („gestern 22:10“,
  `label2` 400), auch auf der Karte.

### 7.16 Aktivität

Seit F119 die Liste der System-Seite (§7.30, `ChangeList` aus `components/system/SystemActivity.tsx`), auf jeder Breite gleich:
Symbol der Geräteart einfarbig im Kreis, Name (umbricht, wird nie gekürzt), darunter was passiert ist, Zeit rechts. Eine
neue Änderung leuchtet kurz auf. Ein Tipp öffnet das Gerät. Fünf Zeilen, „Details ›“ → System.

### 7.17 Räume

Seit F155 nicht mehr auf der Übersicht (Entscheid Jannick, 30.12.2026: „ich kann doch über Räume“). Man erreicht sie über
„Räume“ in der Leiste; die Anordnung der Raumseite steht in §5.4.

### 7.18 Sheet (Handy, alle Modals)

- **Mittel:** schwebend, Einzug `left/right/bottom 8`, Radius **40** rundum, Höhe = Inhalt, höchstens
  `100dvh − 144px` (Skizze: bis 700 von 844), Material `sheetFill` + `sheetFilter`, Glas-Schatten; `label2` → `glassLabel2`
  (auch das eigene `--g-label-2` der Glas-Teile, seit Etappe 7).
- **Groß:** volle Breite, Höhe `100dvh − 52px` (Skizze 792 von 844), Radius 40 40 0 0, **deckend** `sheetSolid`, ohne
  Filter, Schatten `sheetLarge`. *Am 25.10.2026 kurz `100dvh − 8px` (damit der Raumkopf über dem Heizplan-Editor
  verschwindet); für die meisten Fenster zu hoch (Jannick, „Neu in …“), deshalb wieder 52 für alle.*
- Start-Detent: passt der Inhalt → mittel, sonst groß. *Plan §2.1 nannte `min(62dvh, Inhalt)`; die freigegebene Skizze
  nutzt Inhaltshöhe bis 700/844 – `sheetMath.pickDetent` danach ausrichten.*
- **Kopf:** Raster `44px 1fr 44px`, Innenabstand 16 14 6: links **Schließen** (Trefferfläche 44, Kreis 32 `fill`, ×
  `label2`), Mitte Titel 17/22 600 + Untertitel 13/18 `label2` (z. B. „Licht · 5 an“), rechts frei.
- **Grabber:** Trefferfläche 120 × 30 oben mittig (`touch-action: none`, `cursor: grab`), sichtbar 36 × 5, Radius 3,
  `grabber`, 6 von oben; Tipp wechselt mittel ↔ groß; `aria-label` „Blatt vergrößern/verkleinern“.
- **Inhalt:** scrollt (Innenabstand 8 16 28); Gruppen `group`, Radius 22; Gruppentitel 15/20 600 `label2` mit Zählung rechts.
- **Ziehen (Skizze 844 px):** mittel → groß bei dy < −50; mittel schließt bei dy > 110; groß → mittel bei dy > 80; groß
  schließt bei dy > 360. Allgemein (`sheetMath`): Schließen ab 25 % der Sheet-Höhe oder Wurf > 0,8 px/ms.
- **Morph** aus dem angetippten Element und zurück (§6.3); **Scrim** `scrim` (.25 / .45), Tipp schließt.
- **Gestapelte Bestätigung (D14):** Rückfrage erscheint **im** Sheet: als Bestätigungsblock in der Zeile (Fläche `fill`,
  Radius 18, Titel 17/600 zentriert, Hinweis 13 „Öffnen fragt immer nach.“, Knöpfe 44: „Abbrechen“ `group` + „Öffnen“/
  „Entriegeln“ `actDel` + Weiß) bzw. als von rechts eingeschobene Seite mit **Zurück** führend (Plan §2.2): seit
  25.10.2026 derselbe Kreis wie das × (Trefferfläche 44, Kreis 32 `fill`), darin ein Pfeil nach links, ohne Text
  (`aria-label` „Zurück“), wie der runde Glas-Knopf in iOS 26; der Kopf behält `44px 1fr 44px`.
  *Skizze zeigt den Zurück-Knopf rechts im Kopf; verbindlich ist führend (links), weil × dann entfällt.*
- `swipeToClose={false}` für den Alarm-Ziffernblock.
- **A11y:** `role="dialog"`, `aria-modal`, Fokus ins Sheet und zurück, Esc schließt das oberste; Wischen ist nie der einzige Weg.
- **Sheet-Inhalte (Chips):** Personen (Zeilen 62, Avatar 40 + Zonen-Punkt 12, Zone `greenInk` 600, „seit“), Licht („Alle
  ausschalten“ prominent 48, Gruppen je Raum, Zeilen 56 mit Kreis 32 + Schalter, Wischen → Aus), Türen & Fenster (zwei
  Gruppen, offen zuerst, Pille 26 „Offen“ `redSoft`/`redInk` 600 bzw. „Geschlossen“ `fill`/`label2` mit Punkt 7),
  Garage (Kachel 40 Kreis Soft, Zustand 15/600 Ink, Knöpfe 44 Stopp nur beim Fahren / Schließen / Öffnen),
  Schlösser (Knopf 40 „Verriegeln“/„Entriegeln“), Alarm (seit F129 wie in der App: großes Schild mit dem Zustand, darunter die Arten als Liste mit Häkchen – die Markierung
  gleitet, rot nur bei ausgelöstem Alarm –, dieselbe Liste auf der Sicherheitsseite; Ziffernblock 3 × 76 rund, Punkte 14,
  Fehler schütteln),
  Pool (Status 22/28 700 `tealInk`, Segment Aus/Automatik/Manuell 44, Liste Solar/Laufzeit/Restzeit, Dauerwahl mit Presets
  44 + Stepper 28/34 700 + „Starten“ prominent 50), Medien (Gruppen aktiv/inaktiv mit Zähler, Karte je Player: Cover 52
  Radius 12, Play 44 – spielt: Blau + Weiß –, Lautstärke-Regler 28 hoch `fill2`/`label2`, Wert 13), Wetter (seit F129 wie in
  der App: Zustand und nächster Wechsel in Worten, Stunden als Kurve mit Regen in `blueInk`, Tage als Balken, dann Sonnenbogen,
  Windrose, UV, Luftdruck; Quelle mit Uhrzeit am Ende, Wahl der Quelle für Admins im Menü „⋯“), Mehr (Liste 52, Symbole
  einfarbig `label2`, Wert rechts, Fuß „Version 1.3.2 · F…“), Räume (Liste 54, Kreis 32 mit Status-Override).

### 7.19 Desktop-Dialog (900–1099 auch für Detail)

- Zentriert, Breite je Inhalt (Personen 440, Wetter 720, Licht 480, Türen 460, Garage/Schlösser 560, Alarm 460, Pool 480,
  Medien 480, Klima alle 760, Rollläden alle 780, Müll 440), max. Höhe 900, Radius **34**, Füllung wie das Sheet
  (`sheetFill`, seit Etappe 7, K109: auf dem Glas t .68 fiel farbige Schrift über dem Scrim auf 3,9:1), Weichzeichner
  des Glases (Tönung .68), Schatten `dialog`; Scrim `scrimDesktop` (.22 / .45).
- Kopf `44px 1fr 44px`, Innenabstand 12 12 6: Schließen 44/32, Titel 17/600 mit Symbol + Untertitel 13 `glassLabel2`;
  Inhalt Innenabstand 8 20 22; Gruppen `group` (Desktop-Skizze `rgba(255,255,255,.74)` / `rgba(58,58,60,.55)` auf Glas,
  deckend `#FFF`/`#2C2C2E` in Zeilen mit Wischen), Radius 18–20.
- Morph aus Chip/Zeile und zurück (§6.3). Esc schließt. Bestätigungen in der Zeile (Fläche `redSoft`, „Abbrechen“ `fill`,
  „Öffnen“ `actDel` + Weiß – *Skizze: Vollton-Rot mit Weiß 3,55:1 → durch `#D70015` ersetzen*).

### 7.20 Inspector (Desktop/iPad ≥ 1100)

- Rechts `top/right/bottom 12`, Breite **420**, Radius 30, Glas Tönung .68, Schatten `inspector`; **nicht modal**
  (`aria-modal="false"`, kein Scrim, Übersicht bleibt bedienbar); Inhalt rückt rechts auf 452.
- Kopf (Innenabstand 14 14 10 18): Zustands-Kachel 40 (Radius 12, Zustandsfarbe bzw. Soft + Ink), Name 17/600 +
  Raum 13 `glassLabel2`, Stern 44/32 (`fill`, Favorit `yellowInk` gefüllt), Schließen 44/32.
- Inhalt (Innenabstand 4 18 24): Zustand 28/34 700 (.36 px) + „Zuletzt geändert …“ 13 rechts; dann Licht-Regler (§7.22),
  Verlauf, Aktivität, Attribute (§7.21). Klick auf andere Kachel tauscht den Inhalt.

### 7.21 Detail (Entity-Detail, Sheet am Handy)

- **Kopf-Gruppe** (Handy): Kachel `group` Radius 22, Innenabstand 12 8 12 12: Kreis 44 (Zustandsfarbe), Zustand 22/28 700
  („An · 80 %“), „An seit 09:38“ 13 `label2`, Stern 44.
- **Verlauf:** Titel 20/25 600 (Desktop 17/600) + **Segment 24H / 7D / 30D** 168 breit (Handy 36 hoch, Linse 54 × 30,
  Radius 18/15; Desktop 32) – Auswahl je Nutzer gespeichert (`detailHistoryRange`). Diagramm-Gruppe Radius 22 (Desktop 20),
  Innenabstand 14 14 10:
  - **Wert** (Sensor): Fläche + Linie in der Zustandsfarbe (Temperatur Orange, Feuchte Blau), Fläche Deckkraft .22,
    Linie 2,5; „max./min.“ 12/16 `label2`; Höhe 140 (Desktop).
  - **An/Aus-Zeitleiste** (Licht/Binär): Band 34–36 hoch, Radius 9–10, Segmente an = Gelb + `glyphDark`, aus = `fill` +
    `label2` (Desktop: Legende Quadrate 10 + Beschriftung); Beschriftung im Segment, wenn > 14 % breit.
  - Achse 12/16 `label2` („10:00 · 16:00 · 22:00 · 04:00 · Jetzt“). Wechsel blendet .36 s.
  - Leer: „Kein aufgezeichneter Verlauf für diesen Zeitraum“ 15 `label2`.
- **Aktivität (Logbuch):** Tagesköpfe 13/18 600 `label2` („Heute · Mo., 6. Okt.“), Gruppe Radius 22/18: Zeilen min. 44
  (Desktop 42), Punkt 8 (an/aktiv Gelb, sonst `label3`), Zustand 15, Zeit 15/13 `label2`; „Mehr anzeigen“ `accentInk`
  (ab > 6 Einträgen).
- **Attribute:** Zeile 52 (Desktop 44) aufklappbar mit Chevron, Liste min. 44, Schlüssel 15 / Wert 15 `label2`.
- Alles aus Inventar F bleibt (eingebettete Steuerkarte, Kamera-Hinweis, Gruppen-Mitglieder, Lade-/Leerzustände).

### 7.22 Licht-Regler (senkrecht, Control Center)

- **Handy:** Kapsel **120 × 280**, Radius 32, Spur `fill2`, Füllung Gelb von unten (`translateY(100 − level %)`), Sonne
  unten (20 von unten, Farbe `glyphDark` ab 14 %, sonst `label2`); darunter **Ein/Aus** rund 60 (an Gelb + `glyphDark`,
  aus `fill` + `label`). Rechts: Prozent 34/41 700 (rollend), „Eingeschaltet seit 09:38“ 15 `label2`, „Farbtemperatur“ 13,
  vier Punkte 30 in 44 (gewählt Ring `inset 0 0 0 2px group, 0 0 0 2px label`), Text „Warmweiß · 2.700 K“ 13.
- **Desktop (Inspector):** Gruppe Innenabstand 18, Radius 22: Kapsel **104 × 232**, Radius 28; Prozent 34/41 700, Knopf
  „Ausschalten“ 52 hoch (Kreis 38 Gelb), „Eingeschaltet seit …“ 13.
- **Verhalten:** Klick setzt Stufe aus Position (Feder), Ziehen folgt exakt, Kapsel `scale(1.04)` beim Ziehen; < 3 % = aus;
  nicht dimmbar → nur an/aus; Senden beim Loslassen (`useCommitRange`). Tasten ↑/→ +10, ↓/← −10, Bild↑/↓ ±20, Pos1 = 0,
  Ende = 100. `role="slider"`, `aria-orientation="vertical"`, `aria-valuetext` „80 Prozent“/„Aus“.
- Farbtemperatur und Farbton der eingebetteten `LightCard` bleiben sichtbar (nur deren Helligkeitsregler entfällt in Glas).

### 7.23 Kontextmenü (Langdruck 550 ms, Rechtsklick)

- **Handy:** Hintergrund `ctxDim` (.18 / .40) + `blur(14px) saturate(140%)`; **Vorschau** = Kachel an ihrem Platz, `cardSolid`,
  Radius 22, `scale(1.04)` + `liftContext`; **Menü** 250 breit, Radius 22, `sheetFill`, unter der Kachel (+14) oder darüber,
  seitlich 16 Rand; Einträge min. 46, Innenabstand 0 16, Body 17, Symbol 20 davor, keine Trennlinien (iOS 27), **Ausblenden** in
  `redInk` (letzter Eintrag).
- **Desktop:** Scrim `ctxScrimDesktop` (`rgba(242,242,247,.35)` / `rgba(0,0,0,.35)`) + `blur(10px) saturate(120%)`; Zeile
  angehoben (`card`, `scale(1.04)`, `0 18px 50px rgba(0,0,0,.28)`); Menü 256 breit, Innenabstand 6, Radius 22, Tönung .88,
  Einträge 44 (Radius 14, 17/22); vor „Ausblenden“ 6-px-Gruppenband `fill`.
- **Aktionen:** Details · Aus-/Einschalten (entitätsspezifisch) · Zu/Aus Favoriten · Raum öffnen · Ausblenden (nur wer
  bearbeiten darf). Szenen: Aktivieren zuerst. Schloss/Garage: nie Entriegeln/Öffnen ohne Bestätigung.
- **A11y:** `role="menu"`/`menuitem`, Pfeiltasten, Esc, Fokus zurück; Tipp auf reine Anzeige-Karten öffnet weiterhin direkt das Detail.

### 7.24 Wisch-Zeile

| Liste | Aktion | Breite (Handy) | Farbe |
|---|---|---|---|
| Mitteilungen | Verwerfen | 104 | `actDel` #D70015 |
| Licht-Sheet | Aus | 88 | `actNeutral` #636366 |
| Garage | Schließen | 104 | `actOk` #1F7A35 |
| Schlösser | Verriegeln | 112 | `actOk` #1F7A35 |

- Aktion liegt rechts unter der Zeile, Text 15/20 600 Weiß, blendet ein, sobald die Zeile sich bewegt.
- Gesten: Richtungsentscheid nach 8 px (horizontal → `setPointerCapture`), Zeile folgt bis −(Breite + 36); offen, wenn
  < −45 % der Aktionsbreite; Tipp auf offene Zeile schließt; Scrollen schließt. Desktop-Skizze: Breite 96, offen ab −48,
  Anschlag −128. `touch-action: pan-y`.
- **Nie** Entriegeln/Öffnen per Wischen. Jede Wisch-Aktion hat einen sichtbaren Knopf-Zwilling in der Zeile (×, Schalter,
  Verriegeln) – Tastatur/Desktop. Hinweistext 13 `label2`: „Tipp: Zeile nach links wischen zum Verwerfen.“

### 7.25 Toast

- **Handy:** über der Tab-Leiste (`bottom 96`, ohne Tab-Leiste 22), `left/right 16`, min. 52, Radius 20, `toastBg`
  (`rgba(28,28,30,.92)` / `rgba(58,58,60,.94)`) + `blur(20px) saturate(180%)`, Schatten `0 10px 30px rgba(0,0,0,.25)`;
  Kreis 26 Rot mit Weiß, Text 15/20 Weiß, × 40.
- **Desktop:** unten rechts (`right = padR`, `bottom 24`), Glas-Kapsel (Tönung .68) max. 460, min. 52, Symbol in `redInk`
  (Fehler) bzw. `blueInk` (Info), Text 15/500, × 40 (Kreis 28 `fill`).
- Regeln: höchstens 3, keine Dubletten, 6 s, × schließt; `aria-live="polite"`, Fehler `role="alert"`.

### 7.26 Verbindungs-Banner

- **Handy:** `top 58`, `left/right 16`, min. 40, Radius 20, Innenabstand 8 14 8 12, Footnote 13/18 600 `label`, Symbol
  links, Schatten `banner`; Fläche „wird wiederhergestellt“ `bannerReconnecting` (Gelb 26 % auf `cardSolid`), „verloren“
  `bannerLost` (Rot 16 % auf `cardSolid`). Inhalt rückt nach unten (`padTop` 120).
- **Desktop:** zentrierte Kapsel `top 80`, min. 40, Subhead 15/600, gleiche Mischflächen (*Skizze: Vollton-Rot mit Weiß
  3,55:1 → ersetzt*); Symbol dreht beim Wiederverbinden (1 s linear, nicht bei reduzierter Bewegung).
- `role="status"`, `aria-live="polite"`; Aktionen ohne Verbindung → Toast „Keine Verbindung zu Home Assistant“.

### 7.27 Segmented Control

| Einsatz | Spur | Linse | Label |
|---|---|---|---|
| Energie Tag/Woche/Monat | 44 Treffer / 32 sichtbar, Radius 16 | 28, Radius 14 | 13/18 600 `label` |
| Detail 24H/7D/30D | 168 × 36 (Desktop 32), Radius 18 | 54 × 30, Radius 15 | 13/18 600; gewählt `label`, sonst `label2` |
| Kamera Zeitleiste/Ereignisse | 40, Radius 20, Innenabstand 3 | 34, Radius 17 | 15/20 600 |
| Pool Aus/Automatik/Manuell | 44, Radius 22, Innenabstand 3 | 38, Radius 19 | 15/20; gewählt 600 `label`, sonst 400 `label2` |

Spur `fill`, Linse `seg` (#FFF / #636366) + `segShadow`; gleich breite Segmente, nur Text oder nur Symbole, ≤ 5;
`role="radiogroup"` + `role="radio"`/`aria-checked`; Linse gleitet `snappy`.

### 7.28 Switch (iOS-Grün)

51 × 31, Radius 16 (Kapsel); Knopf 27 Weiß (`top/left 2`), Schatten `0 3px 8px rgba(0,0,0,.15), 0 1px 1px rgba(0,0,0,.16)`,
an `translateX(20px)`. Spur an `switchOn` (#34C759 / #30D158), aus `switchOff` (.24 / .32). Nur in **Listenzeilen**
(HIG); auf Kacheln schaltet der Symbol-Kreis. `role="switch"`, `aria-checked`, Trefferfläche ≥ 44 (Desktop 64 × 44).
Zustand nie nur über Farbe: Knopfposition + Text („an/aus“, „80 %“).

### 7.29 Buttons

| Stil | Aussehen | Beispiel |
|---|---|---|
| **prominent** (eine Primäraktion je Ansicht) | Fläche `prominent`, Text `onProminent`, Kapsel; 48–50 hoch, 17/22 600, Symbol 18 | „Alle ausschalten“, „Starten“, „Fertig“ (40 Handy / 48 Desktop) |
| **plain / grau** | Fläche `fill`, Text `label`, Kapsel 44, 15/20 600 | Zu/Stopp/Auf, Schließen, Abbrechen |
| **rund** | 44 Kreis `fill` (Glyphe `label`) | −/+, ›, Play |
| **Text/Link** | ohne Fläche, Handy `label2` + Chevron, Desktop/Sheet `accentInk`; min. 44 hoch | „Alle anzeigen ›“, „Mehr anzeigen“, „Poolseite öffnen ›“ |
| **destruktiv** | Bestätigung: `actDel` #D70015 + Weiß; im Menü/als Text `redInk` | „Öffnen“, „Entriegeln“, „Ausblenden“, „Verwerfen“ |
| **Glas** (Funktionsebene) | §3.3 mit Flex + Glanz | Avatar, Zurück, Kopf-Kapseln, Kamera-Steuerung |

Zustände: disabled .4; loading = Spinner im Knopf; Auswahl-Pillen (Modus, Dauer) gewählt `accentSoft` + `accentInk` +
Ring `inset 0 0 0 2px accent` (Klima-Modi 1,5 px). Labels: Verb, Satzschreibung. Destruktiv nie als Primärrolle.

### 7.30 Listen (inset grouped)

- Karte/Gruppe deckend, Radius 26 (Seite) / 22 (Sheet) / 18–20 (Desktop-Dialog), keine Ränder.
- Zeilen min. 44–60 (Standard: einfach 48–52, zweizeilig 56–62); Einzug 16 (Desktop-Karten 20); führendes Symbol 22–24
  in eigener Spalte (Abstand 12–16) bzw. Kreis 32–40.
- Trennlinie **0,5 px `sep`**, beginnt am Textanfang (z. B. 16, 56, 60, 66), endet 16 vor dem rechten Kartenrand wie in
  iOS (Jannick, 26.12.2026; App `HPSeparator`, das Web folgt), keine nach der letzten Zeile, keine neben
  getönten Problemzeilen.
- Rechts: Wert `label2`, Chevron 14–18 `label3`; Auswahl = Häkchen `accentInk`; Navigation = Chevron.
- Ring um ein Symbol (`.g-ring`, Bauteil `components/glas/Ring.tsx`): 36 mit Strich 3 in einer Zeile, 52 mit Strich 4 im
  Fensterkopf. Er füllt sich oben beginnend im Uhrzeigersinn, zeichnet sich beim Erscheinen und steht bei reduzierter
  Bewegung sofort da. Die Zahl steht immer daneben.
- Gruppentitel über der Gruppe: 15/20 600 `label2` (Sheets) bzw. 13/18 600 (Desktop-Dialog), Satzschreibung.

### 7.31 Leere Zustände

- In einer Karte: zentriert, Innenabstand 22 20 (Handy), Symbol `label2` (Kreis 44–60 `fill`), Titel 17/22 600,
  Text 15/20 `label2`; Einblenden `swap-in` 300 ms.
- Sheet/Popover: Kreis 52–56 `fill` + Symbol `label2`, Titel 15–17/600, Erklärung 15 `label2` („Neue Meldungen von Home
  Assistant erscheinen hier.“).
- Alle HAPulse-Leerzustände (Inventar X) bleiben inhaltlich gleich; Hinweise ohne Abweichung = **keine** Karte.

### 7.32 Bearbeiten-Modus

- **Einstieg:** Desktop Kopf-Kapsel „Bearbeiten“ ↔ „Fertig“ (prominent); Handy Avatar-Menü → „Bearbeiten“, Kapsel „Fertig“
  oben rechts.
- **Je Karte (Desktop, Leiste über der Karte, Abstand −2 0 10):** rechtsbündig ‹ › Verschieben (36 rund `fill`; Code 44) · **Auge** (Ausblenden; aktiv invertiert: `label` Fläche, `bg` Glyphe) ·
  **Handy-Ausblenden** (gleich). Ausgeblendete Karten Deckkraft .4. Ziehen zum Sortieren bleibt (6 px / 200 ms Touch / Tastatur).
- **Größen sind fest** (Entscheid Jannick 29.12.2026, F148; löst S/M/L und „⋯ Anpassen“ ab): Hinweise, Lieblingsszenen,
  Favoriten, mehrere Kameras und die Tafeln von Szenen und Automationen gehen über die ganze Breite; eine einzelne Kamera, die Tafeln
  von Sicherheit und Energie, Haustür, Alarm, Schlösser, Garagentore, „Jetzt“ und Verbrauch über zwei Spalten; jede andere
  Karte eine. Die Höhe ist die des Inhalts. Welche Spalte eine Karte bekommt, entscheidet HAPulse (§5.4).
- **Chips/Nav:** Auge-Badges an Chips (26) und Nav-Einträgen (32); Übersicht/Einstellungen nicht ausblendbar.
- Badges erscheinen mit `bouncy`-Skalieren, versetzt; **kein Wackeln**; Links in Kartenköpfen sind im Modus ausgeblendet.

### 7.33 Kameraseite (immer dunkel)

Teilbaum mit `data-glas-scheme="dark"`; Tab- und Chip-Leiste aus (E13). Fenster, Mitteilungen, Avatar-Menü und Toasts,
die über der Kameraseite aufgehen, sind ebenfalls dunkel (seit Etappe 7, K109: das helle Datumsfenster über dem dunklen
Scrim hatte 2,7:1 am ×). Fokus über dem Bild: Ring innen auf dem Glas des Knopfs in dessen Schriftfarbe (§2.5 Regel 7).

**Ab 900 px (seit F49, Entscheid Jannick 15.10.2026):** keine Seitenleiste, solange die Kameraseite offen ist (die helle
Leiste neben der dunklen Seite war ein zweifarbiges Fenster; Apples Home öffnet eine Kamera auf iPad und Mac ebenso
ohne). Die Kopfzeile mit Wetter, Glocke und Avatar bleibt (die Chips stehen seit F127 nur auf der Übersicht), beginnt am linken
Fensterrand; die Seite endet am unteren Rand (Bildhöhe = Fenster − 224, `nvr.css`). Zurück führt wie bisher zur
Übersicht. Der Name unter dem Bild bleibt ebenfalls (User: „der doppelte Name stört nicht“).

- **Bühne** randlos, Höhe = Breite × 3/4 (293 bei 390; Vollbild 100 %), Verläufe oben 104 / unten 120 (§3.6).
- **Statusleiste** (Home-Bildschirm-App am Handy): sie liegt auf dem Schwarz hinter dem Bild, ohne Unschärfe, wie in
  der Fotos-App. iOS 26 legt sonst eine weiche Unschärfe über den oberen Rand der Seite, hier über Bild, Knöpfe und Namen.
  WebKit schaut an der Mitte des oberen Rands nur auf feste und haftende Flächen, nimmt die oberste und von ihr aus die
  erste umgebende, die mindestens 90 % so breit ist wie der Bildschirm. Findet es eine, zeigt iOS die Statusleiste auf
  dem ersten Hintergrund auf diesem Weg und lässt die Unschärfe weg. Hier ist das die Karte des Bilds (Paket 0.19.1,
  `position: sticky`, ohne Platz zum Bewegen); sie selbst ist durchsichtig, die Farbe kommt von der schwarzen Bühne
  darin. Darüber liegt auf der Kameraseite nichts Festes von HAPulse (keine `.g-edge`). Die Prüfung `nvrImmersive` misst
  das wie WebKit, auch im Clip-Modus. Grenzen: ein Bild schmaler als 90 % (eine quadratische oder hochkant stehende
  Kamera am kleinen Handy) behält die Unschärfe; und iOS braucht dafür oben einen verdeckten Rand (die Statusleiste). Ob
  die Home-Bildschirm-App ihn meldet, steht nicht im offenen Quelltext, das zeigt nur das Gerät. Am iPad legt iOS keine
  weiche Unschärfe über die Seite, es nutzt dort eine harte Kante.
- Oben: Zurück + Extern als **clear**-Kreise 44 (`top 8`, `left/right 12`), Mitte Titel 17/22 600 Weiß + LIVE-Badge
  20 hoch (Radius 10, `#D70015`, 11/13 700, .6 px, Schatten `live`) bzw. Uhrzeit 15/600.
- Unten mittig **Steuerkapsel clear** 52 hoch (Innenabstand 4, Radius 26): −15 s · Play/Pause · +15 s (bei Live .4) ·
  Tempo „1×“ (15/600), Knöpfe 44, die Sprünge als runde Pfeile mit der 15 darin; rechts unten Ton-Kreis 44 (`bottom 16`).
  Die Glasfüllung ist die für Text (`--g-glass-clear-text-fill`, Schwarz .5): auf hellem Bild blieb die 15 sonst unter 4,5:1.
- Info-Leiste 48: Punkt 8 + Zustand 13 `label2`; rechts Schnappschuss, Clip, Bild-in-Bild, Vollbild je 44, Symbole 20 in
  `label`, ein gewähltes nur in der Akzentfarbe.
- Segment Zeitleiste/Ereignisse (§7.27), Klassen-Filter 32 hoch (gewählt `label` Fläche + `bg` Text 600, sonst `fill`).
- **Zeitleiste (seit Paket 0.25.0 wie in der App):** graues Aufnahmeband, je Ereignis ein Balken in der Klassenfarbe, so lang
  wie das Ereignis, dicht stehende als ein Balken mit Anzahl; Bewegung schmal in Grün daneben, sobald ihre Länge zu sehen
  ist. Abzeichen, Verbindungslinie und Bild eines Ereignisses liegen auf einer Höhe. Die Zeit an der Linie ist eine weiße
  Kapsel, an anderen Tagen mit „gestern“ oder Datum. Zoom mit zwei Fingern; „+“ und „−“ nur für Maus, Tastatur und
  Vorlesen.
- Unten links **Datum-Chip** regular-Glas 44 (Tönung .55), unten rechts die **Live-Kapsel** 44 (roter Punkt + „Live“), nur
  außerhalb von Live.
- **Clip-Modus:** Die Leiste steht an der Stelle von Segment und Filtern über der Zeitleiste (Karte, Radius 26): Von und
  Bis als zwei Felder (52, Radius 14, das gewählte mit Akzentrand), Länge oder Hinweis, Abbrechen und Clip erstellen als
  Kapseln 48. Er beginnt am gezeigten Bild ohne Länge, die Zeitleiste kommt näher und zieht das Ende; am Live-Rand zieht
  sie den Anfang.
- **Datumsfenster:** Kopf mit × und ✓, Monat links, beide Pfeile rechts, nur die nötigen Wochen, heute getönt, der gewählte
  Tag gefüllt, Uhrzeit in großen Ziffern, darunter „Live“.
- **Tablet hochkant** (ab 700 px, Hochformat): Bild oben, darunter Zeitleiste und Ereignisse nebeneinander als zwei Karten,
  ohne Segment; die Seite ist so hoch wie das Fenster (`--nvr-host-rows`). Das Wandtablet (601 px) hat die Handy-Ansicht.
- Nicht-verlieren-Liste: Inventar J / Plan §4.

### 7.34 Kopf-Tafel (die Karte oben auf einer Seite)

Geräte, System, Energie, Sicherheit, NVR, Automationen und Szenen tragen oben dieselbe Tafel (User-Entscheid
2026-10-11, GLAS-PLAN §7.3 E18; Code `components/glas/tafel/`, `styles/glas/tafel.css`). Die Pool-Karte blieb, wie sie
war (User 2026-10-12; seit F117 wie in der App, siehe unten). Die Tafel zeigt dieselben Fakten wie der klassische Hero, nur anders angeordnet. Die Karte ist schlicht `card` (kein Verlauf, kein Schleier, kein Hover),
Innenabstand 16, Abstand der Teile 16.

- **Kopf:** Symbol 28 in einem Kreis 56 (Zustand: `<ton>Soft` + Ink, sonst `fill` + `label2`), daneben eine Zeile 13/18
  `label2` (z. B. „Zuletzt ausgeführt“, Alarmname), der Zustand 22/28 700 in seiner Ink (ok grün, Warnung `warnInk`,
  Fehler `redInk`, ohne Zustand `label`), optional eine Zeile 15/20 `label2` darunter. Der Seitentitel
  wird nicht wiederholt. Energie hat statt des Kopfs das Zeitraum-Segment und darunter den Hausverbrauch wie die
  Energie-Karte der Übersicht (34/41 600, „kWh“ 17/22 600 `label2`).
- **Raster:** eine Beschreibungsliste. Je Zelle Symbol 15 + Beschriftung 13/18 600 `label2`, darunter der Wert: Zahlen
  28/34 600 (Einheit 17 600 `label2`), Zustände als Wort 17/22 600. Haarlinien 0,5 `sep` nur zwischen den Zellen, die
  Spalten nach Platz (Mindestbreite, höchstens 3 bzw. 4). Bleibt bei zwei Spalten eine Zelle allein in der letzten
  Reihe (Energie, Sicherheit ohne Garagentore), nimmt sie die ganze Reihe. Keine Kacheln, keine Kapseln. Szenen: drei
  Zählwerte in einer Reihe ohne Symbol, neben dem Namen der letzten Szene die Marke „Aktiv“, solange sie gilt.
- **Farbe nur, wo etwas abweicht** (§2.2, wie die Status-Chips K87): Zählwerte, Geschlossenes, Verriegeltes und Ruhe
  `label2`; offene Türen und Fenster, Bewegung, Störungen und die nicht erreichbare Aufbewahrung (NVR) `warnInk`, offene
  Schlösser und Garagentore `redInk`, jeweils an Symbol und Wert; Solar behält seine Diagrammfarbe am Symbol (§2.4).
- **Automationen** (seit F114 wie in der App): neben dem Kopf (ab 560 der Tafel, sonst darunter) die Läufe von heute als 24
  Balken in `--g-chart-netz`, Marken 0, 6, 12, 18, 24 Uhr in 12/16 `label2`, darüber „Heute“ und die Summe. Die gewählte
  Stunde ist `prominent` (Tipp, Wischen oder Pfeiltasten), die Zeile darüber nennt sie, die häufigste Automation und die
  Zahl in der Akzent-Ink. Dieselben Balken stehen im Fenster einer Automation und klein (62 × 15) in ihrer Zeile
  (`components/glas/HourBars.tsx`).
- **System** (seit F112 wie in der App): über dem Zustand die Version von Home Assistant; CPU, RAM und Speicher als Ringe
  72 (Spur `fill`, Bogen 7 in der Vollfarbe der Schwelle: grün, gelb, rot; Wert 17/22 600 in der Mitte, Name 13/18 600
  `label2` darunter), jeder ein Knopf zum Verlauf; darunter Hinweiszeilen min. 52 mit Haarlinie, die 16 vor dem Kartenrand endet
  (Symbol 20, bei schwachen Batterien `orangeInk`, sonst `label2`; Text 17/22, zweite Zeile 13/18 `label2`, Chevron), die zu
  ihrer Seite führen. Der gelbe Bogen hat wenig Kontrast; er ist nicht die einzige Angabe (die Zahl steht im Ring). Ab zwei
  Spalten beginnt die Fläche der Tafel auf der Linie der Karte daneben.
- **Geräte** (seit F115 wie in der App): unter der Tafel je Raum ein Titel 20/25 600 mit Anzahl und eine Liste; Zeile min.
  56 mit Kreis 32, Name 17/22, Zusatz 13/18 `label2`. Der Kreis trägt die Vollfarbe dessen, was das Gerät gerade tut
  (`--g-tone`: Gelb, Orange, Blau, Türkis, Grün, Rot), sonst `fill`. Kacheln: Radius 22, min. 72, Name 15/20 600, am Telefon
  zwei je Zeile, sonst ab 210. Im Fenster eines Geräts sein Symbol 52 (Radius 14) im Kopf; Zeilen min. 48 mit Bedienung
  rechts: Symbole ohne Kreis (Trefferfläche 44), − und + in einer Kapsel um den Wert, Aktionen als Kapsel 36, Zustände
  `label2` mit Chevron. Was nicht passt, bricht der Wert um, nie der Name mitten im Wort.
- **Pool** (seit F117 wie in der App; `components/pool/`, `styles/glas/pool.css`): der Kreis 56 der Pumpe, solange sie
  läuft in Türkis mit ziehendem Wasser (eine Welle in 3 s, bei reduzierter Bewegung still), rechts „Heute“ 13/18 und die
  Laufzeit 22/28 600, darunter das Segment. Karten mit Titel über der Fläche; Zeilen min. 60 mit − Wert + in einer Kapsel 44
  (`fill`, Radius 22), Listen 52 mit Symbol, Wert `label2` und Chevron, breite Knöpfe 50 in `fill`; Erklärungen 13/18
  `label2` unter der Fläche, 16 eingerückt. Ringe mit Strich 11 (Filterzeit 128, manueller Lauf 148, Akku 96), Spur
  `fill2`: Türkis ist der Pool, Grün ein erreichtes Ziel und der Ladestand. Balken 112 hoch (breit 130), der gezeigte Tag
  voll, die anderen .35. Ab zwei Spalten links Filterzeit und Verbrauch, rechts manueller Betrieb und Admin, das
  Balkenbild darunter über die ganze Breite.
- **Musik** (seit F118 wie in der App; `components/music/`, `styles/glas/music.css`): der Kopf ist eine Karte mit dem
  unscharfen Cover als Grund, höchstens 34 % hell und 50 % dunkel und nur so stark, dass Nebentext 4,5:1 behält
  (`backdropOpacity`). Cover zentriert, in der Pause kleiner; ab 700 px Platz 264 neben der Bedienung. Der einzige
  Akzent ist der Knopf 68 (`--g-prominent`), daneben Zurück und Weiter 48, Zufall und Wiederholen 44 (an: `accentInk` mit
  Punkt). Linien 6 hoch in `label` .62 auf .14, Trefferfläche 32, beim Ziehen 12; gesendet wird beim Loslassen. Darunter
  zwei Kapseln: Lautsprecher und „Quelle“. Ohne Titel der kleine Kopf mit Symbol. Zonen als Kacheln zu zweit, Listen mit
  Cover 40 und bewegten Balken bei allem, was spielt; Bibliothek als Regale, Künstler rund. Eine Spalte unter 700 px Platz,
  dann Kopf über zwei Spalten, auf dem Desktop die Lautsprecher rechts (höchstens 360).
- **Sicherheit:** unter dem Kopf die Personen als überlappende Kreise 32 (zu Hause `accentSoft` mit Buchstabe `accentInk`,
  sonst `fillSolid`) und ein Satz 15/20 `label2`, dann das Raster aus Wörtern. Seit F120 folgen die Karten der App: jede
  Karte so hoch wie ihr Inhalt; die Kameras haben eine Überschrift, der Raum steht unter dem Kameranamen; „Alle
  verriegeln“ und „Alle schließen / öffnen“ stehen zwischen Kartentitel und Fläche auf der Seite; Zähler im Kartenkopf
  15/20 600, `warnInk` bei offenem Fenster, Bewegung oder fehlender Verbindung, `redInk` bei offener Tür; Sensorzeilen
  mit Kreis 40, Namen über höchstens zwei Zeilen.
- **Energie:** Seit F125 folgen die Karten der App: jede Karte so hoch wie ihr Inhalt; Anteile 13/18 `label2`; bei den
  Geräten Name, Balken und Wert in gemeinsamen Spalten. Der Wert unter Finger oder Maus (`ChartScrub`): Sprechblase wie in
  §7.9 (Zeitpunkt 12/16 `label2`, Wert 15/20 600, Grund `card2`, Radius 10), die 22 über dem Diagramm beginnt und seitlich
  darin bleibt; die übrigen Balken Deckkraft .35, bei Kurven Linie 1 `--line` und Punkt 10 am nächsten Messwert. Der
  Finger zeigt ihn erst beim seitlichen Ziehen, senkrecht scrollt die Seite.
- **Raumseite** (seit F126 wie in der App, ohne Tafel; `components/glas/room/`, `styles/glas/room.css`): Zurück-Knopf und
  der Raumname 17/22 600 in der Mitte, darunter Temperatur und Feuchte als Chips. Abschnittstitel 20/25 600, bei „Licht“
  daneben „Licht aus-/einschalten“. Je Gerät eine Kachel (§7.10): `card`, Radius 22, min. 76, Kreis 36, Name 15/20 600, Zustand
  13/18 `label2`; die ganze Kachel ist ein Knopf. Vollfarbe im Kreis für Geräte, die an sind, der weiche Ton für Schloss,
  Tor und Sensor; nicht erreichbar gedimmt. Klima über zwei Spalten mit − Zielwert + rechts. Am Telefon zwei Kacheln je
  Zeile; ab 632 px Platz stehen kurze Abschnitte nebeneinander und rücken nach (eine Spalte je Kachel, zwei je breiter,
  höchstens vier; eine im Bearbeiten-Modus gewählte Breite gilt weiter). Rollläden und HA-Kameras bleiben Karten.
- **Kontrast erzwungen:** Abweichungen in `Highlight`, Ringe in Systemfarben, der Kreis mit Rand.

### 7.35 Einstellungen (kurze Liste, jede Zeile eine Seite)

User-Entscheid 2026-12-22 (Entwurf Fassung 2 mit „Feinheiten“): Aufbau und Verhalten wie Apples Einstellungen, Aussehen
von HAPulse. Code `pages/Settings.tsx`, `components/settings/` (Baum und Suche rein in `settingsNav.ts`), CSS
`styles/glas/settings.css`.

- **Startseite:** oben die Tafel „Dein Zuhause“ (Avatar, Verbindung, Kennzahlen; die Zahlen zählen beim ersten Öffnen
  hoch), darunter die Gruppen als Listen nach §7.30: Zeile min. 52, Linien-Symbol 22 in `label2`, Text ab 52, Wert rechts
  in `label2`, Chevron `label3`. Gruppentitel wie Kartentitel (20/25 600 mit Symbol 18).
- **Navigation:** jede Zeile öffnet eine eigene Adresse (`/settings/<seite>`), Zurück stellt die Scroll-Lage wieder her.
  Ab 1100 px (wie der Inspector) steht die Liste links und die Seite rechts. Die Liste füllt das Fenster von oben bis
  unten, bleibt beim Scrollen der Seite stehen und scrollt für sich; ihr Titel liegt über der Scroll-Kante. Darunter,
  also auch auf dem iPad im Hochformat, zeigt HAPulse immer nur eins von beiden.
- **Suche:** Handy Knopf neben dem Avatar, ab 900 px ein Feld über der Liste. Ein Treffer nennt darunter seine Seite.
- **Darstellung:** drei kleine Übersichten (Hell, Dunkel, Automatisch) zur Auswahl, Glas-Stärke als Segment. Die Vorschau springt sofort um. Ihre Tab-Leiste ist gemalt (Verlauf des Materials ohne `backdrop-filter`),
  damit die Seite bei höchstens drei Glasflächen bleibt.
- **Hell/Dunkel gilt nur für das Gerät** (Standard Automatisch, keine Vorgabe des Admins). Einen Schalter „Bearbeiten“
  gibt es nicht: Bearbeitet wird über den Knopf der Seite, die Einstellungen beenden den Bearbeiten-Modus.
- **Verwaltung** (F130, wie die App; CSS `styles/glas/settings-admin.css`): „Verbindungen“ und „Einstellungen für alle“
  tragen oben dieselbe Zeichnung (`LinksDrawing`, 364 × 186): Logo 56, Linien zu höchstens vier Kreisen 50, grün mit Haken
  für „verbunden“, gepunktet für „fehlt“; die Linien laufen nacheinander los, bei reduzierter Bewegung stehen sie sofort.
  Darunter ein Satz 22/28 700 und eine Zeile 15/20. Zeilen mit zweiter Zeile sind 62 hoch. Eine Verbindung ist eine Seite
  unter der Seite (`/settings/connections/<teil>`).
- **Name und Farbe:** kleine Vorschau 150 × 112, Name, Akzent als Farbpunkte, Symbole als Kreise 46 zu fünft in einer Reihe.
- **Räume und Geräte** (F131, wie die App): „Geräte“ beginnt mit Suche (Kapsel 44 auf Karte), „Ausgeblendet“ und
  „Favoriten“, darunter die Räume; jede Zeile ist eine Seite (`/settings/devices/room.<id>`) mit „Angezeigt“ und
  „Ausgeblendet“. In der Zeile steht nur das Auge: Kreis 36 `fill`, bei Ausgeblendetem umgekehrt (`label` mit Symbol in
  `bg`), Trefferfläche 44. Name und Stern ändert das Fenster „Gerät anpassen“, oben die Kachel, wie sie aussehen wird,
  ✓ sichert. Räume sortiert man am Griff (drei Striche).
- **Sicherung laden** fragt in einem Fenster, das jede Änderung als Zeile zeigt („0 → 2“), erst danach ändert sich etwas.
- **Erklärtexte** stehen als Fußnote 13/18 `label2` unter der Gruppe, gesperrte Bereiche tragen den Hinweis des Admins.

---

### 7.36 Geführte Einrichtung (eine Sache pro Seite)

Für Anmelden und „Konto extra schützen“, in App und Web gleich (Jannick, 31.12.2026: „ganz einfach gehalten“, auch für ältere Leute).

- **Seite:** randlos auf `bg`, oben links der runde Knopf (Zurück, auf der ersten Seite ×), in der Mitte „Schritt 1 von 2“
  (15/20 600 `label2`). Titel 34/41 700, Text 20/25 `label2`. Ab 600 px eine Spalte von 480 (mit QR-Code 640) in der Mitte.
- **Knöpfe:** unten fest, ein prominenter 50 hoch, darunter immer ein zweiter Platz von 50 (grau „Später“ oder Text im Akzent),
  auch wenn er leer ist: Der Hauptknopf steht dadurch auf jeder Seite an derselben Stelle.
- **Schritte:** Zahl in einem Kreis 36 auf `card` in `label` (Orange gibt es nur für Knöpfe, Links und Auswahl), Text 20/25, die
  Wörter vom Bildschirm fett. Beispiele grau auf `fill`, damit sie nicht wie Knöpfe aussehen.
- **Begrüßung und „Alles fertig“:** zentriert mit Zeichen 104 vor dem Himmel der Übersicht (§7.4). Alle anderen Seiten bleiben ruhig.
- **Bewegung:** Die neue Seite kommt aus der Richtung, in die man geht, der Knopf bleibt stehen; reduziert wird überblendet.

### 7.37 Laden (F161)

- **Die Seite steht sofort.** Was schon bekannt ist (Titel, Namen, Live-Werte), steht richtig da; nur was noch kommt, ist ein
  grauer Platz (`fill`, Radius 6) in der Größe des echten Werts. Danach bewegt sich nichts. Ladekreise, Ladetexte und
  Ladebalken gibt es auf Seiten nicht mehr, der Ladetext bleibt für die Sprachausgabe.
- **Die Form des Inhalts** (Jannick, 01.01.2027, „Skeleton Loader, so wie man es kennt“): Zeilen mit Kreis und Strichen,
  Säulen, Flächen unter einer Linie, Ringe, Bilder, nie eine leere graue Fläche. Durch alle läuft gleichzeitig derselbe
  **Lichtschimmer**: ein helleres Band (hell 60 % `card`, dunkel noch einmal `fill`) von links nach rechts, 1,8 s, davon 70 %
  Lauf und 30 % Pause. Bei reduzierter Bewegung stehen die Formen still.
- **Kaltstart und langsame Verbindung:** Hat Home Assistant noch nicht geantwortet oder fehlt der Code der Seite, zeigt jede Seite
  und Unterseite ihren echten Titel und Zurück-Knopf und darunter ihre Karten in Grau. Eine neue Seite bekommt ihre Form in
  beiden Listen (Web `app/PageWaiting.tsx`, App `PagePlaceholder.swift`), gebaut aus den Teilen der echten Karte (Tafel,
  Spaltenregel, Kachelraster), nicht aus geschätzten Maßen: Kopf und Spalten stehen danach auf 2 pt genau dort. In der App
  prüft das `testPagesBeforeTheHome`.
- **Wie beim letzten Öffnen** (Jannick, 01.01.2027, „lässt sich das alles nicht fixen?“): Die Formen aus den Listen sind nur für
  das allererste Öffnen. Danach merkt sich das Gerät von jeder Seite, wie sie fertig aussah, je Breite (App auch je Schriftgröße):
  Kartenflächen und graue Formen, keinen Text und kein Bild, dazu Raumname und Name der Haustür. Die wartende Seite wird daraus
  gezeichnet, Anzahl, Anordnung und Höhe stimmen also. Gemerkt wird rund 3 s nachdem alles da ist, nie beim Bearbeiten oder
  Suchen; beim Abmelden wird alles gelöscht. Hat sich das Haus seitdem geändert, stimmt das Grau einmal nicht. Web:
  `lib/pageMemory.ts`, `app/glas/pageShapes.ts` (liest den Seitenbaum), `app/PageKept.tsx`; App: `Shell/PageMemory.swift`,
  `PageShapes` im Kit (liest ein Bild der Seite), Test `testPagesAsTheyLookedLast`.
  Text wird dabei immer zum Balken und ist nie lesbar; Säulen, Ringe und Schalter behalten ihre Form.
- **Nichts Falsches zeigen, solange etwas fehlt:** lieber grau als eine halbe Wahrheit (Klingeln ohne „Geöffnet von …“, „0-mal“).
- **Ein Kreis bleibt** nur, wo jemand etwas ausgelöst hat und auf das Ergebnis wartet (Anmelden, Einrichten, Finger
  anlernen) und im Livebild.
- **Zweites Öffnen:** die letzten Werte stehen sofort da und werden still erneuert (je Verbindung, nur solange HAPulse offen ist).
- **Keine Karte auf Verdacht:** Was es nur manchmal gibt (Laufzeit des Pools im Winter, Ereignisse der Kameras), bekommt einen
  Platz nur, wenn es beim letzten Mal da war. „Als Nächstes“ der Musik: so viele Zeilen wie beim letzten Mal, beim ersten Mal
  so viele, wie passen.
- Web: `components/glas/waits.ts` (Wert), `components/glas/Grey.tsx` (Formen), `styles/glas/waits.css`; App: `Placeholder.swift`
  (`valueToCome`, `waits`, `GreyLine`), `HPGrey`, `HPGreyColumns`, `HPGreyArea` in HAPulseUI.

## 8. Do & Don’t

| Do | Don’t |
|---|---|
| Jede HAPulse-Funktion, Karte, Reihenfolge und Information behalten | Inhalte reduzieren oder Abschnitte „aufräumen“ (Iteration Glas 2/3: verworfen) |
| Glas nur auf Navigation/Steuerung; Karten deckend und randlos | Glas auf Karten, Kacheln, Listen; Glas auf Glas; mehr als 3 Glasflächen in Ruhe |
| Kartentitel über der Karte, Title 3, Symbol einfarbig `label2` | Getönte Symbol-Chips/Quadrate in Titeln, Chips oder Hinweisen (Glas 4 → in Glas 5 entfernt) |
| Farbe nur für Zustände; Glyphen/Text in Ink-Varianten | Akzent als Zustandsfarbe, Orange als Textfarbe, Weiß auf Orange |
| Akzent für Auswahl, Fokus, **eine** Primäraktion | mehrere farbige Knöpfe nebeneinander |
| Systemschrift + `tabular-nums` | Monospace, Webfonts, ui-rounded |
| Scroll-Kante weich, kleiner Titel | harte Navigationsleisten mit Hintergrund/Trennlinie |
| `glassLabel2` für Sekundärtext auf Glas; Kontrast messen (hell, iPad, Tageslicht) | `label3` (#7C7C80) als Text; helles Lila/Grau als Symbol auf hellem Glas |
| Ruhiger Handy-Kopf: nur Avatar | Glocke + Stift + Wetter-Pille oben am Handy (Glas 4) |
| Schalter iOS-Grün, nur in Listen; Kacheln schalten über den Symbolkreis | Akzentfarbene Schalter; Schalter auf Kacheln |
| Riskante Aktionen bestätigen im Sheet | Öffnen/Entriegeln per Wischen oder ohne Rückfrage |
| Federn, Morph aus dem Element, abbrechbar; reduzierte Bewegung = Überblendung | `transition: all`, `backdrop-filter` animieren, Wackeln im Bearbeiten-Modus |
| Solar-Gelb im Hellen mit 1-px-Rand `#A67C00` | Gelbe Balken ohne Rand auf Weiß (1,5:1) |
| Kamera immer dunkel, clear-Glas + Verläufe | clear-Glas ohne Abdunklung über hellem Bild; regular und clear mischen |
| Konzentrische Radien, Kapseln für Steuerelemente | beliebige Einzelradien, „gekniffene“ Ecken |
| 44-px-Trefferflächen auch am Desktop (iPad) | 36–40-px-Knöpfe aus der Desktop-Skizze unverändert übernehmen |
| Hauptraum schlicht | Raumtyp-Verlauf oder HA-Raumbild in Glas (E8) |
| Hex nur in `glasTokens.ts`, CSS nur `var(--…)` | Hex-Werte in Glas-CSS oder Komponenten |

---

## 9. Apple-Grundlagen (mit Quellen)

Recherche-Stand 04.10.2026, gegen Primärquellen geprüft. Apple nennt für das Material selbst **nur eine Zahl** (35 %
Abdunklung bei clear); Blur, Sättigung, Rand und Schatten sind unsere Ableitung (Skizze).

### 9.1 Regeln, die Glas übernimmt

| Regel | Quelle |
|---|---|
| Liquid Glass nur in der **Funktionsebene** (Tab-Bar, Sidebar, Toolbars, Sheets, Popover, Menüs), nie im Inhalt; Ausnahme: Slider/Toggle-Knopf nur während der Bedienung | [HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials) |
| **Kein Glas auf Glas**; Elemente darauf mit Füllung/Transparenz/Vibrancy | [WWDC25 „Meet Liquid Glass“](https://developer.apple.com/videos/play/wwdc2025/219/) |
| Sparsam einsetzen, nur wichtigste Funktionselemente | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| **regular** Standard; **clear** nur über medienreichem Inhalt, nie mischen; bei hellem Inhalt **35 % Abdunklung** | [HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [WWDC25-219](https://developer.apple.com/videos/play/wwdc2025/219/) |
| Glas hat keine Eigenfarbe; Farbe sparsam; Primäraktion über **getönten Hintergrund**, nicht farbiges Symbol; nie mehrere Controls farbig | [HIG Color](https://developer.apple.com/design/human-interface-guidelines/color) |
| Bunter Inhalt → Leisten-Beschriftungen monochrom; im Ruhezustand kein Inhalt unter Glas | [HIG Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [WWDC25-219](https://developer.apple.com/videos/play/wwdc2025/219/) |
| **Scroll-Edge-Effekt** statt Leisten-Hintergrund; nur unter schwebender UI; einer pro Ansicht; keine Deko | [HIG Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views), [HIG Layout](https://developer.apple.com/design/human-interface-guidelines/layout) |
| iOS 27: einheitliche Fläche oben, wenn Inhalt unter Bars scrollt; stärkere Diffusion; **dunkler Rand + hellere Glanzkante** | [WWDC26 Platforms State of the Union](https://developer.apple.com/videos/play/wwdc2026/102/) |
| Spiegelnde Kanten, Leuchten ab Berührpunkt, elastisches Nachgeben; eigene Controls brauchen Druckzustand | [WWDC25-219](https://developer.apple.com/videos/play/wwdc2025/219/), [HIG Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) |
| Glas erscheint per **materialize**, nicht per Fade; größeres Glas = dickeres Material | [WWDC25-219](https://developer.apple.com/videos/play/wwdc2025/219/) |
| Menüs, Popover, Sheets, Dialoge **wachsen aus ihrem Auslöser** | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| **Konzentrische Formen**, nur fest / Kapsel / konzentrisch; Kapseln für Touch | [WWDC25 „Get to know the new design system“](https://developer.apple.com/videos/play/wwdc2025/356/) |
| Tab-Bar schwebt unten, nur Navigation, Ein-Wort-Labels, ≤ 5; **Minimieren beim Scrollen optional** | [HIG Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars) |
| Sidebar schwebt als Glas, Inhalt läuft darunter; ausblendbar, nicht standardmäßig versteckt | [HIG Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) |
| Toolbar-Gruppen ≤ 3 je eigene Kapsel; **eine** Primäraktion trailing; Text- und Symbolknöpfe nicht in einer Kapsel | [HIG Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) |
| Sheets: Detents mittel/groß, Grabber, Wischen schließt; halbe Sheets eingerückt (Glas), voll deckend; Schließen leading | [HIG Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets) |
| Listen inset grouped, mehr Luft, größere Radien; Abschnittsköpfe **nicht in Versalien** | [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) |
| Switch nur in Listenzeilen, Standard Grün; außerhalb Button-Toggle | [HIG Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles) |
| Segmented: eng verwandte Optionen, ≤ 5, gleich breit, nur Text oder nur Symbole | [HIG Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls) |
| Menü-Icons: alle oder keine je Gruppe | [HIG Menus](https://developer.apple.com/design/human-interface-guidelines/menus) |
| Textstile (Large Title 34/41 … Caption 2 11/13), Standard 17, Minimum 11; Systemschrift nicht einbetten | [HIG Typography](https://developer.apple.com/design/human-interface-guidelines/typography), [Apple Fonts](https://developer.apple.com/fonts/) |
| Trefferfläche 44 × 44 (min. 28); Abstand 12 mit / 24 ohne Fläche | [HIG Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| Kontrast ≥ 4,5:1 (≤ 17 pt), ≥ 3:1 (≥ 18 pt/fett); hell **und** dunkel prüfen; jede Farbe mit Kontrast-erhöht-Variante | [HIG Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [HIG Color](https://developer.apple.com/design/human-interface-guidelines/color) |
| Transparenz reduzieren → frostiger/deckender; Kontrast erhöhen → schwarz/weiß mit Rand; Bewegung reduzieren → keine elastischen Effekte, Überblendungen | [WWDC25-219](https://developer.apple.com/videos/play/wwdc2025/219/), [HIG Motion](https://developer.apple.com/design/human-interface-guidelines/motion) |
| Federn (Dauer + Bounce) statt Bezier; Bounce 0 als Normalfall; Bewegung unterbrechbar, folgt der Geste | [WWDC23 „Animate with springs“](https://developer.apple.com/videos/play/wwdc2023/10158/) |
| Dunkelmodus: gedämpfte Hintergründe, Ebenen base/elevated (#1C1C1E/#2C2C2E) | [HIG Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode) |
| iOS 26.1: Liquid Glass **Klar/Getönt**; iOS 27: stufenloser Regler → unser `--g-glass-tint` 0…1 | [Apple Support 123075](https://support.apple.com/en-us/123075), [Newsroom 09/2026](https://www.apple.com/newsroom/2026/09/major-updates-for-apples-software-platforms-are-now-available/) |
| Home-App: Kachel geteilt – **Symbol schaltet, Name öffnet Steuerung**, Halten → Menü; Kategorie-Buttons mit Kurzstatus | [Apple Support – Zubehör steuern](https://support.apple.com/guide/iphone/control-accessories-iph0a717a8fd/ios) |

### 9.2 Korrekturen aus dem Faktencheck

| Annahme | Richtig |
|---|---|
| „HIG-Prinzipien = Hierarchy/Harmony/Consistency“ bzw. „Clarity/Deference/Depth“ | Seit 08.06.2026 nennt die HIG acht Prinzipien: Purpose, Agency, Responsibility, Familiarity, Flexibility, Simplicity, Craft, Delight ([Design principles](https://developer.apple.com/design/human-interface-guidelines/design-principles)); das Dreigespann stammt aus der Liquid-Glass-Übersicht 2025 |
| `prefers-reduced-transparency` reicht | Safari/iOS (bis 27) unterstützen die Abfrage **nicht** (MDN/WebKit-Bug 175497) → App-Schalter „Transparenz reduzieren“; Apples Glas-Regler ist aus dem Web nicht lesbar |
| „Höchstens 2–3 Glasflächen“ ist Apple-Vorgabe | Eigene Richtzahl; Apple sagt nur „sparsam“ |
| `r_innen = r_außen − padding` steht so bei Apple | Prinzip belegt, Formel ist unsere Ableitung |
| Tab-Bar muss minimieren | Optional; bei uns User-Entscheidung D5 |
| Echte Lichtbrechung per CSS | `backdrop-filter: url(#svg)` nur Chromium; iPhone/iPad nicht (WebKit-PR offen) → nur Blur/Sättigung/Rand |
| iOS 27: Sidebar-Symbole wieder im Akzent | Stimmt – Glas weicht bewusst ab (weniger Farbe, D30); nur der aktive Eintrag trägt Akzent |
| An/Aus-Optik der Home-Kacheln | Nicht offiziell belegt; unsere Optik (an hell + Zustandskreis) folgt der Skizze |
| Seitenränder 16/20 pt sind HIG | UIKit-Standard, nicht mehr als Zahl in der HIG |
| shadcn/ui, Vercel Geist, v0 helfen beim Glas-Look | Nein (Tailwind-gebunden bzw. kein Apple-Stil). Brauchbar: Base UI Drawer als Rückfall für Sheets, Vercels Web-Interface-Guidelines als Prüfliste ([vercel.com/design/guidelines](https://vercel.com/design/guidelines)); Vaul ist ungepflegt |

### 9.3 Web-Umsetzung (Prüfliste)

- `-webkit-backdrop-filter` + `backdrop-filter` immer zusammen; Backdrop-Root-Falle beachten (§3.7).
- Systemschrift per Keyword, nie SF Pro ausliefern; Lucide-Symbole statt SF Symbols (gefüllt nur für den aktiven Tab).
- Safe Area: HAPulse-PWA nutzt `black-translucent` **ohne** `viewport-fit=cover` (Insets 0) – Tab-Leiste trotzdem mit
  `env(safe-area-inset-bottom)` rechnen; Sheet-Höhen in `dvh`.
- Eingabefelder ≥ 16 px Schrift (kein iOS-Auto-Zoom), `overscroll-behavior: contain` in Sheets, `touch-action` gezielt.
- Testmatrix: hell/dunkel × klar/getönt/deckend × über hellem Foto/dunklem Video × Kontrast erhöhen × Bewegung reduzieren.

---

## 10. Verweise

### 10.1 Skizze (Referenz für Look und Bewegung, kein Code zum Kopieren)

| Datei | Inhalt |
|---|---|
| `glas/skizze/Glas5Handy.dc.html` | Handy 390 × 844; Props `dark`, `sheet` (weather, notifications, rooms, more, people, lights, doors, garage, locks, alarm, pool, media, detail-light, detail-sensor, climate-all, blinds-all, waste, context, avatar), `glass` (klar/getönt/deckend), `accent`, `hintergrund`, `banner`, `screen` (home/kamera) |
| `glas/skizze/Glas5Desktop.dc.html` | Desktop 1440 × 1000; Props `dark`, `dialog`, `inspector` (light/sensor), `glass`, `accent`, `hintergrund`, `banner`, `collapsed` |
| `Glas5Handy-Dunkel`, `Glas5-Avatar`, `Glas5-Detail`, `Glas5-Licht`, `Glas5-Wetter`, `Glas5Desktop-Dunkel`, `Glas5Desktop-Inspector` (`.dc.html`) | Wrapper-Artboards mit gesetzten Props (brauchen `support.js` des Skizzen-Renderers) |

Token-Fundstellen (Zeilennummern der Dateien): Handy-Helmet `.g5-root` 13–55, dunkel 57–82, Stärken/Bild 83–92,
`.g5-glass` 94–125, Bewegung/Keyframes 126–186, reduzierte Bewegung/Kontrast 187–201; Desktop-Helmet `.gd5-root` 13–48,
dunkel 49–73, `.gd5-mat` 85–114; Skript: Akzent (`accentFor`), Sheet-Geometrie (`SH_H`, `geo`, `dragUp`),
Tab-Leiste (`tb`, `tabs`), Energie (`en`), Kontext (`ctx`), Avatar (`av`).

### 10.2 Screenshots (`glas/screens/`, WebP)

| Komponente | Datei |
|---|---|
| Übersicht Handy hell/dunkel, gescrollt | `g5h-none-l.webp`, `g5h-none-d.webp`, `g5h-none-l-s700.webp`, `-s1500`, `-s2300` |
| Übersicht Desktop hell/dunkel, gescrollt | `g5d-hell.webp`, `g5d-dunkel.webp`, `g5d-scroll-hell.webp` |
| Energie-Karte (Tag, Blase, dunkel, Desktop) | `g5e-h-light.webp`, `g5e-h-callout-light.webp`, `g5e-h-dark.webp`, `g5e-d-light.webp` |
| Avatar-Menü | `g5h-avatar-l.webp` |
| Mitteilungen, Wetter | `g5h-notifications-l.webp`, `g5h-weather-l.webp` |
| Licht-Sheet | `g5h-lights-l.webp`, `g5h-lights-d.webp`; Desktop-Dialog `g5d-dialog-lights.webp` |
| Detail (Licht-Regler, Verlauf) | `g5h-detail-light-l.webp`; Inspector `g5d-inspector-light.webp` |
| Kontextmenü | `g5h-context-l.webp`, `g5d-kontextmenue-langdruck.webp` |
| Bearbeiten (Größen überholt, F148) | `g5d-bearbeiten.webp` |
| Kameraseite | `g5h-kamera-d.webp` |
| Sheet-Inhalte (Glas 4, Kopf überholt, Inhalt gültig) | `g4h-alarm-l`, `g4h-doors-l`, `g4h-garage-l`, `g4h-media-l`, `g4h-people-l`, `g4h-pool-l`, `g4d-dialog-alarm`, `g4d-dialog-weather` (`.webp`) |

### 10.3 Plan und Specs

| Thema | Ort |
|---|---|
| Stil-Achse, Einstellungen, Scopes | GLAS-PLAN §1.1 (+ §7.3 E1/E2: kein Geräte-Override, „Transparenz reduzieren“ GLOBAL) |
| `applyAppearance`, Inline-Tokens, dunkler Teilbaum | GLAS-PLAN §1.2 |
| `glasTokens.ts`, `glasAccent`, Kontrast-Hilfen | GLAS-PLAN §1.3 |
| CSS-Ordner `styles/glas/`, Selektor-Regeln | GLAS-PLAN §1.4 |
| Sheets/Dialog/Inspector/Kontext/Wischen/Avatar | GLAS-PLAN §2.1–2.6 |
| Titel-Kollaps, Tab-Leiste, Seitenleiste, Kopf | GLAS-PLAN §2.7–2.10 |
| Hinweise, aktive Szene, Kartentitel, Energie, Licht | GLAS-PLAN §2.11–2.15 |
| Tests (Kontrast, Selektor-Wächter, Screenshots, Leistung, Safari) | GLAS-PLAN §5 |
| Umsetzung Etappe 0 und 1, Abweichungen K1–K19, Laborliste | `glas/PLAN-ETAPPE-0-1.md` |
| Umsetzung Etappe 2 (Rahmen), Festlegungen K20–K45, Abweichungen U1–U13, Laborpunkte | `glas/PLAN-ETAPPE-2.md` |
| Umsetzung Etappe 3 (Fenster, Gesten, Inspector), Festlegungen K46–K73, Review, Umsetzung | `glas/PLAN-ETAPPE-3.md` |
| NVR-Paket-Hooks, immersive Kameraseite | GLAS-PLAN §4 |
| Checkliste „nicht verlieren“ | `glas/HAPULSE-INVENTORY.md` |
| Glas-Rezept / Bewegung / Grundsatz / Glas-5-Änderungen | `glas/spec/SPEC3.md` §1–2, `SPEC4.md`, `SPEC5.md`; Beispieldaten `SPEC.md` §3 |
