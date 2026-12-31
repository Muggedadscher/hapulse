# CLAUDE.md — Arbeitsanweisungen für diesen Fork

Dies ist ein **Fork** von [jlnbln/HAPulse](https://github.com/jlnbln/HAPulse).
Ziel des Users: eigene Erweiterungen einbauen. **Seit 19.11.2026 wird Upstream nicht mehr übernommen** (User: „ich
brauche upstream nicht mehr“); Regeln, die nur Upstream-Merges erleichtern (`[fork]`-Marken, neue Dateien statt
Änderungen), bleiben vorerst bestehen, dürfen aber einer sauberen Lösung nicht mehr im Weg stehen.

## Fork-Konventionen (immer einhalten)

- Upstream-Updates & Merge-Workflow: siehe **`docs/SYNC.md`**.
- Betrieb/Neuaufbau (CT 210, nginx, Autoupdate vom Proxmox-Host): **`deploy/proxmox-lxc/README.md`**. Die Dateien dort
  sind Kopien der laufenden Konfiguration; wer sie auf Host oder CT ändert, zieht sie im selben PR nach.
- **Neue Funktionen möglichst als neue Dateien** — minimiert Merge-Konflikte.
- Jede Änderung an einer **bestehenden Upstream-Datei** mit `// [fork]`
  (bzw. `/* [fork] */` in CSS) markieren. Finden: `git grep "\[fork\]"`.
- Keine Umformatierungen von Upstream-Dateien. Nur Design-Tokens (kein Hex),
  vorhandene Bausteine wiederverwenden (`Modal`, `Card`, `EmptyState`, `.btn …`).
- `@hapulse/core` bleibt React-/DOM-frei (HA-Logik dort, Components sind dünn).
- **Nur noch Glas (Entscheid des Users, 2026-12-17):** Klassisch wird entfernt (Plan in Stufen, Zustand im
  Projektgedächtnis). Bis der Code weg ist, gilt: Klassisch ist eingefroren — neue Funktionen und Änderungen nur für
  Glas bauen und prüfen, keine Klassisch-Zweige (`useIsGlas() ? … : …`) mehr anlegen, keine Klassisch-Prüfungen
  (Pixelvergleich, `--style classic`, Klick-Fuzz ohne `glas`) mehr laufen lassen, Klassisch-Fehler nicht mehr beheben.
  Neue Settings-Felder für Glas durchdenken (Scope-Tabelle, Darstellung). Glas-CSS nur in
  `apps/dashboard/src/styles/glas/` und nur unter `:root[data-style='glas']` (das Attribut bleibt, die Grund-CSS der
  Komponenten ist das Fundament, auf dem Glas aufsetzt).
- **Leistung (Wandtablet, F90):** Kein `:has(…)` vor einem Ziel ohne Klasse (`:has(.x) > :first-child`) und kein `:has()`
  auf `[style]` — Chromium berechnet sonst bei jeder Kleinigkeit die ganze Seite neu (500 ms auf dem Fire HD 8); stattdessen
  eine Klasse in der Komponente setzen. Wächter: `apps/dashboard/test/hasCost.test.ts`. Variablen, die
  sich beim Scrollen ändern, direkt auf das Element setzen, das sie liest, nie auf `.app-main` oder `:root` (sie vererben).
- Vor jedem Push: `npm run typecheck && npm run build && npm test -w @hapulse/core`.
- **Web-PR ändert Logik, die der App-Generator liest:** den Generator mitlaufen lassen
  (`TZ=UTC npx vitest run --config apps/ios/tools/export/vitest.config.mts`, danach `git status -- apps/ios`). Er liest
  `packages/core` und auch Bauteile aus `apps/dashboard/src`; welche, zeigt
  `git grep "dashboard/src" -- apps/ios/tools/export`. Ändert er Dateien, sind die Prüffälle der App veraltet: entweder sie
  samt Swift-Anpassung in diesen PR nehmen (dann braucht er „Mac: iOS 27“) oder die Dateien verwerfen, es in den PR
  schreiben und dem App-Thread vor dem Merge sagen, was er nachziehen muss. **Die CI hält das nicht auf:** „Generated files
  up to date“ bleibt bei einem PR ohne `apps/ios` grün und warnt nur, die Kit-Tests laufen gegen die alten Prüffälle, und
  ändert ein PR weder `packages/core` noch `apps/ios`, startet `ios.yml` gar nicht. Rot wird es dann erst im nächsten
  App-PR (so bei PR 258, `pool.json`).
- **Neues immer für App und Web, zuerst die App (Jannick, 2026-12-27):** „immer beides bauen. Und immer erst nativ und dann
  web nachziehen“. Das gilt für jede neue Funktion und jeden Umbau, sobald Web und App auf einem Stand sind: Entwurf und Bau
  beginnen in `apps/ios`, das Web folgt mit demselben Aufbau, und fertig ist etwas erst, wenn beide es haben. Nur im Web
  geändert wird, was dort ein Fehler ist oder nur das Web betrifft (z. B. Wandtablet, Neuladen im Browser).
- **Web und App gleich halten (Jannick, 2026-12-22):** `docs/GLEICHSTAND.md` ist die eine Liste, was Web und App können
  und warum etwas anders ist. Wer im Web oder in der App etwas ändert, zieht die Zeile im selben PR nach. Jede Einstellung
  steht zusätzlich in `packages/core/src/settingsApp.ts` (was die App damit macht); fehlt sie, schlägt
  `npm run typecheck` fehl. `apps/dashboard/test/appParity.test.ts` vergleicht Changelog, Einstellungen, Swift-Code und Liste.
- **Changelog:** Jede für Nutzer sichtbare Fork-Änderung bekommt im selben PR einen Eintrag in
  `packages/core/src/forkChangelog.ts` (DE + EN, neuer Release `F<n+1>` mit Merge-Datum oder der neueste, solange er
  noch nicht ausgerollt ist), danach `npm run build -w @hapulse/core && node packages/core/scripts/gen-fork-changelog.mjs`
  (`CHANGELOG.fork.md`; der Test `forkChangelog.test.ts` prüft, dass die Datei aktuell ist). Pflichtfeld `app`:
  `same` (die App kann es auch), `later` (fehlt dort noch) oder `web` (betrifft nur das Web), siehe voriger Punkt. Upstreams
  `changelog.ts`/`CHANGELOG.md` und die `version` in den `package.json` bleiben unberührt.
  **Reihenfolge bei F-Nummern:** Ein App-PR (`apps/ios`) braucht nach jedem neuen Stand einen vollen Mac-Lauf (rund
  25 Minuten), ein Web-PR nicht. Vor dem Merge eines Web-PRs mit neuer F-Nummer deshalb beim Thread, der die
  Mac-Prüfungen führt, nachfragen, ob ein App-PR kurz vor dem Merge steht. Hat einer seinen Mac-Lauf schon grün und
  wartet nur noch auf das Bild-OK, wird er zuerst gemergt, und der Web-PR zählt danach hoch. Dringende Fehlerkorrekturen
  im Web dürfen trotzdem sofort.
  (Stand nach Upstream-Merge: alle Tests grün. Die früher roten
  `air-vent`/`roomIcons`-Tests hat der Upstream selbst gefixt.)

## Design-Regelwerk (Pflicht für alles, was man sieht: Web, App, Sentinel-Paket)

Grund (Jannick, 22.12.2026): Design-Fragen wurden immer wieder neu iteriert, weil jeder Thread bei null anfing, zu früh
gebaut und am Ende nicht verglichen hat. Dieser Abschnitt ist die Kurzfassung. Maße, Farben und Bausteine stehen in
**`docs/GLAS-DESIGN.md`** (Entscheidungen §1.1, Do & Don't §8, Apple-Quellen §9), weitere Entscheidungen in
`docs/GLAS-PLAN.md` §7.3, App-Regeln in `apps/ios/README.md` → „Regeln“. `docs/DESIGN.md` beschreibt den Upstream-Stil;
bei Widerspruch gilt GLAS-DESIGN.

### Ablauf: vier Schritte, keiner wird übersprungen

1. **Zweck und Platz mit Jannick klären, bevor etwas gezeichnet wird.** Schriftlich und kurz: Wofür ist es? Wer nutzt
   es (Bewohner, Admin, Wandtablet, Gäste)? Wo gehört es hin (eigene Seite, Abschnitt einer Seite, Fenster, Hinweis,
   Einstellungen)? Was gibt es dazu schon (Fork-Features unten, Code durchsuchen)? Dieselbe Funktion steht an genau
   einer Stelle, andere Stellen verweisen dorthin. Welche Apple-App löst es wie (App und Stelle nennen, z. B. Home →
   Zubehör-Detail)? Häuser ohne die passenden Geräte sehen nichts davon. Gibt es mehr als eine sinnvolle Antwort:
   Optionen mit Risiko und Empfehlung. Sagt Jannick „wie Apple“ oder „wie es richtig ist“, gilt die Empfehlung.
2. **Entwurf mit Bildern.** Handy 390 × 844, iPad (Hoch- und Querformat), Desktop 1440 und ≥ 1600 px, hell und dunkel.
   Dazu echte Daten: lange deutsche Namen, leer, viele Einträge, nicht erreichbar. Daneben liegt die nächste
   vergleichbare HAPulse-Seite. Der Entwurf benutzt vorhandene Bausteine und Tokens und nennt alles Neue. Was er nicht
   zeigt oder was ungeprüft ist, steht dabei.
3. **Gebaut wird erst nach Jannicks OK, und zwar genau dieser Entwurf.** Passt ein vorhandener Baustein nicht genau,
   ist das kein Grund, still abzuweichen: den Baustein angleichen oder vorher fragen.
4. **Vor dem Zeigen alles nebeneinanderlegen:** gebaut, Entwurf, eine echte HAPulse-Seite derselben Art und das
   Apple-Vorbild. Gleiche Größe, gleiche Daten, alle Breiten aus Schritt 2. Jede Abweichung nennt der Thread selbst und
   zuerst, mit Grund, auch kleine (Symbol, Titelgröße, Text, Abstand, Farbe, Reihenfolge). Das Vergleichsbild kommt in
   den PR und in die Antwort. Erst danach heißt es „fertig“.

Bei einer reinen Fehlerkorrektur, die nichts neu gestaltet, reicht Schritt 4.

### Feste Entscheidungen (nicht neu verhandeln)

- **Nicht langweilig** (Jannick, 22.12.2026, für alle App-Seiten): „ein paar ui feinheiten bzw. coole dinge [dürfen]
  nicht fehlen. es darf nicht langweilig sein. wenn es zu apple passt dann auch sowas machen“. Jeder Entwurf einer
  App-Seite nennt seine Feinheiten: was das Web an Besonderem hat (z. B. der Ring für Zeiten) kommt mit, dazu das, was
  iOS dafür anbietet (Bewegung mit Bedeutung, Haptik, lebendige Symbole und Zahlen). Eine Feinheit zeigt einen Zustand
  oder antwortet auf eine Berührung, sie ist kein Schmuck, und bei reduzierter Bewegung bleibt sie ruhig.
- **Nur Glas** (17.12.2026). **HAPulse führt**, Sentinels eigene UI bleibt 1:1 gleich. Sichtbare Änderungen an
  Kameraseite, Kacheln, Zeitleiste und Player gehören ins Paket `@sentinel-nvr/web`, nie nur in einen der beiden.
- **Glas ändert nur Aussehen und Bewegung.** Keine Funktion, Information oder Reihenfolge von HAPulse fällt weg
  (`docs/glas/HAPULSE-INVENTORY.md`).
- **Verhalten und Aufbau von Apple, Aussehen von HAPulse** (22.12.2026, Einstellungs-Entwurf „wie Apple-Einstellungen,
  kopiert dahin geklatscht“). Von Apple kommen Navigation (Unterseiten, Zurück-Wischen), Listen, Auswahl, echte
  Schalter, Ziehen zum Sortieren, Haptik, große Schrift und VoiceOver. Das Aussehen kommt aus HAPulse:
  Glas-Tokens, Seitenhintergrund, Kartentitel über der Karte, Kopf-Tafel, Avatar und Status-Pille. Symbole sind
  einfarbige Linien-Symbole, Farbe hat nur ein echter Zustand. Ein nachgemaltes Apple-Bild ist kein Entwurf: keine
  bunten, gefüllten Symbol-Quadrate, kein Apple-Grau mit weißen Karten und kein Standard-Avatar.
- **App: Funktionen vollständig wie im Web, Form nach iOS** (08.12.). Alles aus dem Web übernehmen oder besser machen,
  nichts weglassen (20.11.). Was iOS regelt (Hell/Dunkel, Sprache, Transparenz, Kontrast), hat in der App keinen
  eigenen Schalter. Chips stehen nur auf der Übersicht (App, seit F127 auch Web).
- **iPad in der App** (08.12.): im Hochformat stehen die Seiten einzeln in der Leiste oben, im Querformat steht die
  Seitenleiste mit den Gruppen Zuhause, Bereiche und System. Im Hochformat gibt es keine eingeblendete Seitenleiste. Im Web
  gibt es die Seitenleiste ab 900 px, den Inspector ab 1100 px und von 600 bis 899 px (iPad hochkant, Wandtablet) seit F136
  dieselbe Leiste oben (`app/glas/GlasTopTabs.tsx`, GLAS-DESIGN §7.1).
- **Desktop sieht aus wie das Handy, nur breiter** (F46). Eine eigene Desktop-Gestalt gibt es nur mit Grund.
- **Alles endet auf einer Linie** (30.12.2026, F155, alle Seiten und Räume ab zwei Spalten): Die Karten sehen aus wie immer und
  sind so hoch wie ihr Inhalt, HAPulse wählt die Spalte so, dass alle Spalten eines Blocks unten gemeinsam enden. Den Rest
  gleichen Listen (so viele Zeilen, wie passen), Bilder und Diagramme aus, eine Zeile wird höchstens 14 px höher. Nie Karten
  strecken oder für ein Raster neu zeichnen; ein gleich hohes Raster ist abgelehnt (12.10.). Beim Verschieben legt man nur die
  Reihenfolge fest. Regeln: GLAS-DESIGN §5.4.
- **Übersicht:** keine Räume (30.12.2026, „ich kann doch über Räume“), auch kein Hauptraum; Kameras direkt unter den Hinweisen.
  Leere Bereiche sind ausgeblendet, im Bearbeiten-Modus sichtbar.
- **Kopf-Tafeln** nach Entwurf A (E18), die Pool-Karte bleibt wie sie ist. Die Kameraseite ist immer dunkel und randlos (E13, F49).
- **Farbe zeigt nur Zustände:** Licht Gelb, Heizen Orange, Kühlen Blau, Pool Türkis, OK Grün, Alarm Rot. Der Akzent ist
  für Auswahl und eine einzige Primäraktion da. Rot gibt es nur für Löschen und Ausschalten mit Folgen. Schalter sind
  iOS-Grün. Es gilt nur die Systemschrift.
- **Riskante Aktionen** (Öffnen, Entriegeln, Alarm) fragen im Sheet nach und gehen nie per Wischen.
- **Kartengrößen sind fest** (29.12.2026, F148): kein S/M/L, keine Spalten- oder Höhenwahl, auch nicht in Räumen. Eine neue
  Karte bekommt ihre Breite im Code (eine, zwei Spalten oder ganze Zeile), ihre Höhe ist die ihres Inhalts.
- **Nicht wieder vorschlagen:** einstellbare Kartengrößen, gleich hohes Raster, Zoom-„+“ über der Vorschaubild-Zeit, Pool-Kamerakachel,
  Animation bei Sprung oder Suchlauf (Überblenden, Gleiten). Der schnelle Vorlauf des Videos bis zum Ziel ist dagegen
  gewollt (27.12.2026).

### Prüfliste vor dem Zeigen (Apple, iOS 27 und iPadOS 27; Quellen GLAS-DESIGN §9)

- [ ] Das Apple-Vorbild ist benannt und liegt im Vergleich daneben.
- [ ] Glas gibt es nur auf Leisten, Sheets und Menüs, der Inhalt ist deckend. Kein Glas auf Glas.
- [ ] Jeder Wert hat genau eine Beschriftung. Kein doppelter Name (Gerätename vor Sensorname, Alarm in Kopf und Karte
  zugleich). Keine Kachel in einer Kachel in einer Karte. Eine Liste ist eine Liste und kein Kachelraster.
- [ ] Gleiche Dinge sehen überall gleich aus: Zustände (gleiche Form, deutsche Wörter), Knopf-Reihenfolge,
  Fensterköpfe (× links, Titel in der Mitte, ✓ rechts), Erklärtexte als Fußnote unter der Gruppe.
- [ ] Neben einer vorhandenen HAPulse-Seite wirkt das Neue nicht fremd: gleicher Hintergrund, gleiche Kartentitel,
  gleiche Symbole, gleiche Farben.
- [ ] Listen folgen GLAS-DESIGN §7.30: Gruppentitel in Satzschreibung, Wert rechts in `label2`, Chevron für
  Navigation und Häkchen für Auswahl. Das führende Symbol ist einfarbig (`label2`), außer es zeigt einen Zustand.
- [ ] Einstellungen sind eine kurze Liste mit Unterseiten, jede Zeile zeigt einen Wert.
- [ ] Ein leerer Bereich wird ausgeblendet statt mit einer großen Hinweis-Karte gezeigt.
- [ ] Bei 390 px, auf dem iPad, bei 1440 und ≥ 1600 px ist keine Karte gequetscht oder halb leer. Lesetext ist höchstens
  etwa 700 px breit.
- [ ] Kein Wort wird mitten im Wort getrennt, große Schrift wächst mit (App: Textstile, keine festen Größen). Zahlen
  laufen über `formatNumber`, Texte sind richtig geschrieben.
- [ ] Trefferflächen sind 44 px groß, der Kontrast ist ≥ 4,5:1, hell und dunkel geprüft.
- [ ] Wo iOS einen Baustein hat (Liste, Segment, Regler, Menü, Blatt), wird er benutzt und nicht nachgebaut.
- [ ] Bewegung: Federn, das Element wächst aus seinem Auslöser, bei reduzierter Bewegung wird überblendet.

## Bereits umgesetzte Fork-Features

- **Sensor-Verlauf**: Ein Tap auf eine Sensor-Kachel (bzw. eine Pool-Kachel)
  öffnet Upstreams **Entity-Detail-Modal** (Chart + Logbook, für *alle*
  Entities). Das frühere eigene History-Modal des Forks ist damit abgelöst und
  wurde entfernt (`components/history/*`, `ha/useHistory.ts`). **Fork-Anpassung
  am Detail-Modal:** Upstreams schlichter 24h/7d-Umschalter wurde durch eine
  **Pill-Auswahl (24H/7D/30D)** ersetzt — `[fork]`-markiert in
  `apps/dashboard/src/components/home/EntityDetailModal.{tsx,css}`; die Auswahl
  wird pro User gespeichert (`customization.detailHistoryRange`). Was vom
  Fork-History bleibt: `packages/core/src/sensorHistory.ts` (DOM-frei; nur noch
  `parseNumericHistory` + `demoHistory`) und `apps/dashboard/src/ha/history.ts`
  (`getHistory` via `HAConnection.fetchSensorHistory`) — beides ausschließlich
  für den Pool-Laufzeit-Chart (`PoolChartCard`).
- **Sentinel NVR (nativ)**: Sentinel NVR (Scrypted-Plugin, Repo
  `Muggedadscher/sentinel-nvr`, Schnittstelle dessen `docs/API.md`) wird
  **nativ im HAPulse-Stil** gerendert — kein iframe mehr. Route `/nvr/*`
  (`pages/Nvr.tsx` = Routen-Einstieg), alles Weitere im abgegrenzten Modul
  `apps/dashboard/src/nvr/**` (Store, `VerticalTimeline`, Komponenten, Seiten,
  Home-Karte `'nvr'`, Sicherheits-Sektion `'nvr'` in `Security.tsx`, `nvr.css`).
  Datenmodell, API-Client, Player UND die komplette Kameraseite (`CameraPage`) kommen aus dem
  gemeinsamen npm-Paket **`@sentinel-nvr/web`** (`/api`, `/player`, `/ui`; Repo
  `Muggedadscher/sentinel-nvr-web`, dort getestet) — `nvr/api.ts` re-exportiert nur,
  `NvrCameraPage.tsx` ist ein Wrapper. UI-Fixes an der Kameraseite gehören ins Paket (beide Konsumenten
  sehen dann dasselbe). **Texte:** HAPulse übersetzt die `nvr.*`-Schlüssel des Pakets mit seinen EIGENEN Locales (`nvr/ui.tsx`) —
  neue Paket-Schlüssel bei jedem Paket-Update in alle 7 `packages/core/locales/*.json` übernehmen (`test/nvrLocales.test.ts`
  schlägt sonst fehl). `scryptedToken`/`maToken` sind GERÄTELOKAL: `exportSettings()` strippt sie,
  `importSettings()` (auch HA-Settings-Sync) behält den lokalen Wert, wenn der Snapshot keinen trägt. Settings `customization.scryptedUrl` +
  `scryptedToken` (Browser spricht den `/public/`-Endpoint direkt — HAPulse hat
  kein Backend). **Sentinel selbst nur lesend nutzen; Änderungen dort erst mit
  dem User klären.** Architektur, CORS-Regeln und die Anleitung zum kompletten
  Rausnehmen/Neu-Integrieren: **`docs/NVR-INTEGRATION.md`**.
- **App-Icons / PWA**: „Name und Farbe“ in den Einstellungen steuert auch Favicon, iOS-Touch-Icon und Web-App-Manifest
  (`app/appIcon.ts` → `syncAppIcon`, in `DashboardApp` neben dem Titel-Sync): Symbol und Akzentfarbe wie beim Icon der
  nativen App (ohne Wahl das Haus: `STANDARD_ICON`, in der App `AppBrand.standardIcon`), eine freie Farbe vom früheren Regler nimmt die nächste der acht (Core `nearestAccentPreset`). Je Symbol und
  Farbe liegt ein Satz unter `apps/dashboard/public/icons/` (`<symbol>.…` in Orange, sonst `<farbe>-<symbol>.…`: svg,
  webmanifest, PNG in 180/192/512), erzeugt mit `apps/dashboard/scripts/gen-app-icons.mjs`, eingecheckt. Neues Symbol in
  `APP_ICON_ALTERNATES` → auch in `SYMBOLS` des Skripts eintragen und es laufen lassen (`test/appIcon.test.ts` prüft, dass
  alle Dateien da sind).
- **Pool-Seite**: native Poolpumpen-Steuerung im HAPulse-Stil (ersetzt das
  Lovelace-`dashboard-pool`). Route `/pool`, `apps/dashboard/src/pages/Pool.tsx`,
  Karten und Grund-CSS unter `apps/dashboard/src/components/pool/*` (seit F117 wie in der App), Entity-Wiring in
  `poolConfig.ts`, Service-Facade `apps/dashboard/src/ha/pool.ts`. Enthält
  Hero-Pumpenstatus + Modus-Umschalter, Filterzeit-Karte (Tagesziel, „Details ›“ öffnet Sonne & Akku und den Zeitplan),
  Manuell-Timer-Ring, Laufzeit/Verbrauch (Kacheln öffnen Upstreams
  Entity-Detail-Modal), einen
  **Zeitplan-Editor** (`PoolTimesPage.tsx`: Tages-Chips, 24-h-Ring und Zeitfelder aus dem gemeinsamen Bauteil
  `components/schedule/` wie beim Heizplan, Ton `sched--pool`; ein Satz Laufzeiten für alle gewählten Tage, schreibt via
  `scheduler.edit`), einen **Laufzeit-Chart** (`PoolChartCard`: Balken der
  Pumpen-Laufzeit pro Tag aus der State-History, Tages-Max) und eine
  Admin-Sektion (nur HA-Admins). Scheduler-/Slot-Konvertierung (Timeslots ↔
  On-Fenster ↔ Laufzeiten `poolWindowsToPeriods`/`poolPeriodsToWindows`) und das Tages-Bucketing (`dailyRuntimeBars`) liegen
  DOM-frei in `packages/core/src/pool.ts` (getestet in
  `packages/core/scripts/smoke.mjs`). Die Seite ist ein **festes Layout**
  (Pumpe, dann eine oder zwei Spalten, nicht editierbar). Pool erscheint zudem als **Chip** in der Home-Summary-Leiste
  (`PoolModal`, `home.summaryChips.pool*`). Alles blendet sich aus, wenn die
  Pool-Entities fehlen.
- **Müll-Übersicht**: eine **Karte im Home-Grid** („Waste collection" /
  „Müllabholung"), die die Sensoren der `waste_collection_schedule`-Integration
  **automatisch erkennt** — eine Kachel je Tonne (nächster Termin zuerst) mit
  typgetöntem Icon, Name, Datum und Countdown („Heute" / „in 3 Tagen"). Ein Tap
  öffnet ein Modal mit den nächsten Terminen (aus dem `upcoming`-Attribut, inkl.
  „(verlegt)"-Kennzeichnung). Erkennung/Dedup (mehrere Sensoren je Tonne:
  Basis/`_komplett`/`_verlegt` werden per Kollektionstyp gruppiert, der reichste
  gewinnt) liegt DOM-frei in `packages/core/src/waste.ts` (`detectWasteBins`,
  getestet in `packages/core/scripts/smoke.mjs`). UI: `components/waste/*`
  (`WasteCard`, `WasteBinModal`, `wasteDisplay.ts` mit Ton-Heuristik +
  Datumsformat). In `Home.tsx` als Section `'waste'` verdrahtet (Reorder/Resize/
  Hide wie andere Karten); `settingsStore` `wasteSectionMigrated` gibt der Karte
  bei bestehenden Section-Ordnungen einmalig einen Platz nach „Security". I18n:
  `waste.*` + `home.section.*.waste` in allen sieben Locales. Respektiert
  `customization.hiddenEntities` (einzelne Tonne ausblenden) und blendet sich
  komplett aus, wenn keine Müll-Sensoren existieren.

- **Einstellungen für alle (globale Verwaltung)**: Ein HA-Admin übernimmt seine Einstellungen
  einmalig für alle HA-User (dauerhaft, kein Ausschalter). Ablage HA `frontend/system_data`
  `hapulse:global` (alle lesen, nur Admins schreiben); Scope-Tabelle `stores/settingsScope.ts`
  (GLOBAL / USER: Favoriten, Sprache, Lautsprecher, Verlaufsbereich /
  DEVICE: Seitenleiste eingeklappt, „Was ist neu“, Hell/Dunkel / SECRET: NVR-/MA-Token,
  optional vom Admin geteilt). Start-Reihenfolge in `wireConnection`: erst `ha/globalSettings.ts`,
  dann `settingsSync` (im verwalteten Modus nur `ha/userSettingsSync.ts`, Key
  `hapulse:user-settings`). Admin-Schreiben = Dreiwege-Diff gegen den zuletzt angewendeten
  Stand. **Neue Settings-Felder immer in der Scope-Tabelle einordnen** — der Test
  `test/globalSettings.test.ts` schlägt sonst fehl — und in `settingsApp.ts` (App, siehe Konventionen).
- **Einstellungen als Liste mit Unterseiten** (F99, Entwurf Fassung 2): `/settings` ist eine kurze Liste mit Tafel und Suche,
  jede Zeile eine Seite `/settings/<seite>` (`components/settings/*Page.tsx`), ab 1100 px zweispaltig. Neue Einstellungen
  in `settingsNav.ts` eintragen, sonst findet die Suche sie nicht (Test `test/settingsNav.test.ts`). Es gibt keinen Schalter
  „Bearbeiten“ mehr (`editingEnabled` bleibt nur im Datenmodell, im Web ohne Wirkung), und Hell/Dunkel wählt jedes Gerät
  selbst (Standard Automatisch). Aussehen: GLAS-DESIGN §7.35. Seit F130 folgt die Verwaltung der App: „Verbindungen“
  (`ConnectionsPage`, Regeln in `connections.ts`, je Teil eine Unterseite `/settings/connections/<teil>`), „Einstellungen für
  alle“ samt Sicherung (`EveryonePage`, `useBackup`; Regeln in Core `settingsBackup.ts`, Speichern in `ha/settingsBackup.ts`)
  und „Name und Farbe“ (`NamePage`). Seit F131 auch „Geräte“
  (`DevicesPage`, je Raum eine Seite, Fenster `DeviceEditModal`, Regeln in `deviceList.ts`).

- **Kameraquelle Sentinel**: Ist Sentinel nutzbar (URL + Token), kommen alle Kameras aus
  Sentinel, HA-`camera.*` sind überall ausgeblendet (`nvr/cameraSource.ts`); Räume zeigen die
  vom Admin zugeordneten Sentinel-Kameras (`customization.nvrCameraRooms`). Details:
  `docs/NVR-INTEGRATION.md` → „Kameraquelle“.

- **Garagentore wie Schlösser**: `cover.*` mit `device_class` `garage`/`gate` gelten nicht mehr als
  Rollladen, sondern als sicherheitsrelevant. Reine Regeln in `packages/core/src/garage.ts`
  (`isGarageDoor`, `garageStatus` closed/open/moving/unavailable, `garageCanAct`/`garageTargets` — nur
  Tore, die gerade handeln können; `garageSummary` — „alle zu“ nur wenn JEDES Tor `closed` ist,
  nicht erreichbar = gelb; getestet in `smoke.mjs`). UI in `components/garage/*`: `GarageCard`
  (Entity-Karte, via `EntityCard`), `GarageList`, `GarageSectionCard` (Sicherheits-Sektion `'garage'`
  nach `locks`), `useGarageAction` (**Öffnen fragt immer nach, Schließen sofort**; Stopp nur beim
  Fahren und wenn unterstützt), `garageText.ts` (gemeinsame Ton-/Textregel für Chip, Home-Karte,
  Hero). Überall eingebunden: Home-Chip `'garage'` + `GarageModal`, Home-`SecurityCard`-Zeile,
  Sicherheits-Tafel (`SecurityTafel`), Raum-Sektion `'garage'` (Tore raus aus „Rollläden“, `BlindsCard`/
  `BlindsAllModal` filtern sie), Raum-Status-Symbol `car` bei offenem Tor, Favoriten rot, Geräte-Zeile,
  Aktivität. Neue Sektionen bekommen bei älteren gespeicherten Reihenfolgen ihren Platz über
  `lib/defaultSlot.ts`. Chip-Marker `garageChipMigrated` (wie `poolChipMigrated`); `applyGlobal`
  behandelt einen fehlenden Marker im Admin-Dokument als `false`. `binary_sensor` `garage_door`
  bleibt ein Tür-Sensor (Türen-Chip/-Sektion). Labor-Probe CT 213: `/root/lab/hp-garage-test.cjs`.
- **Schloss-Chip** (wie Garage): Home-Chip `'locks'` + `LocksModal` (Zeilen aus `LocksList`: Entriegeln fragt immer,
  Verriegeln nur bei Code-Schlössern). Gemeinsame Regel `lockSummary`/`lockTone`/`lockSummaryText` in
  `components/security/lockLogic.ts` für Chip, Home-`SecurityCard` und `SecurityTafel`: offen (auch fahrend) = rot,
  `jammed`/`unavailable`/`unknown` = gelb „Störung“, nie „alle verriegelt“. Marker `locksChipMigrated` (wie Garage),
  Standardplatz nach dem Garagen-Chip (sonst nach Türen). Labor-Probe CT 213: `/root/lab/hp-locks-chip.cjs`.

- **Zahlen immer sprachabhängig**: Angezeigte Zahlen nur über `formatNumber` (`@hapulse/core`,
  `numberFormat.ts`) bzw. `formatEntityState(entity, locale)` — nie `toFixed`/`${n}` in UI-Text
  (Upstream zeigte überall „5.5“ statt „5,5“). Ausnahmen: Werte an HA, SVG/CSS, Uhrzeiten, Versionsnummern.

- **Texte richtig geschrieben**: Satzanfang groß, deutsche Nomen groß, Namen wie „Home Assistant“, in beiden Stilen und
  allen 7 Sprachen. Upstream-Texte in `packages/core/locales/*.json` bleiben unverändert; ihre Schreibweise korrigiert je
  Sprache `packages/core/locales/case/<lang>.json` (nur Groß/Klein, `withCase` in `I18nProvider.tsx`), Fork-Texte werden
  direkt richtig geschrieben, `nvr.*` bleibt beim Paket. Nie per CSS heben (`::first-letter`, `capitalize`). Der Test
  `apps/dashboard/test/textCase.test.ts` meldet klein beginnende Texte; Ausnahmen mit Grund in `test/keep-lower.json`
  (`docs/glas/PLAN-TEXTE.md`, `docs/SYNC.md`).

- **Fork-Changelog („Was ist neu“)**: Eigene Releases F1, F2, … in `packages/core/src/forkChangelog.ts` (DE + EN,
  `pickText` wählt nach UI-Sprache, sonst Englisch) — getrennt von Upstreams semver-`RELEASES`, damit Upstream-Merges nie
  kollidieren. `components/changelog/ForkChangelogModal.tsx` + `forkEntries.ts` mischen beide Listen nach Datum
  (Abzeichen „Fork“); „Was ist neu“ zeigt ab 3 ungesehenen Einträgen den neuesten voll und die übrigen als Titelliste
  („Alle Details“ klappt auf). Upstreams `ChangelogModal` exportiert dafür nur `ReleaseEntry` (+ `badge`).
  Gesehen-Stand `lastSeenFork` ist DEVICE (nie exportiert/synchronisiert); frische Installation = aktueller Stand,
  ältere gespeicherte Daten = 0. Über: „Version 1.3.2 · F11“. Labor-Probe CT 213: `/root/lab/hp-changelog-test.cjs`.

- **Stil „Glas“ (fertig seit Etappe 7; die Stil-Zeile sehen alle, ändern dürfen sie nur Admins)**: zweiter Stil neben Klassisch, Apple-/iOS-26-artig —
  **nur Aussehen und Bewegung, gleiche Komponenten, Funktionen und Seiten**. Felder `customization.uiStyle`
  (`classic`/`glas`), `glassStrength` (klar/getönt/deckend) und `reduceTransparency`, alle GLOBAL: der Admin stellt den Stil
  für alle ein, pro Gerät gibt es nur Hell/Dunkel. Zeilen unter Einstellungen → Darstellung
  (seit F99 `components/settings/AppearancePage.tsx`). `applyAppearance` (`theme/glasAppearance.ts`, umhüllt `applyTheme`, auch im
  First Paint in `main.tsx`) schreibt in Glas die 24 HAPulse-Tokens mit Glas-Werten und alle `--g-*`-Variablen inline auf
  `:root` und setzt `data-style="glas"`; die Werte kommen DOM-frei aus `packages/core/src/glasTokens.ts` (Farben,
  `glasAccent`, Federn; Kontrast aller Text-Paare in `smoke.mjs`). `--accent` ist in Glas die lesbare Akzent-Ink,
  Akzent-Flächen holen sich das helle Orange in `styles/glas/accent.css`. Der Selektor-Wächter
  `test/glasSelectors.test.ts` hält die Glas-CSS auf `:root[data-style='glas']` und meldet Klassen, die Upstream
  umbenannt hat (siehe `docs/SYNC.md` → „Feature: Stil Glas“). Screenshots beider Stile + Laufzeitprüfungen:
  `apps/dashboard/scripts/glas-shots.cjs` (deterministisch, `compare` verlangt 0 Pixel). Design **`docs/GLAS-DESIGN.md`**
  (+ `docs/glas/glas-tokens.json`), Etappen und verbindliche User-Entscheidungen (§7.3) **`docs/GLAS-PLAN.md`**, Stand,
  Abweichungen und Laborliste **`docs/glas/PLAN-ETAPPE-0-1.md`**, **`docs/glas/PLAN-ETAPPE-2.md`** und
  **`docs/glas/PLAN-ETAPPE-3.md`**, Skizze und
  Funktions-Checkliste **`docs/glas/`**. **Rahmen (Etappe 2):** Glas-Laufzeit in `app/glas/` (`GlasRuntime` schreibt
  Scroll-Lage `--g-y`/`--g-edge`, `data-tabs-min`, `data-g-scrolled`; `GlasTabBar` legt Glas, Linse und „Tab-Leiste
  einblenden“ in Upstreams `.app-tabs`; `GlasNavGroups` gruppiert die Seitenleiste; `menuKeys` gibt Räume- und
  Mehr-Menü Pfeiltasten), Handy-Teile in `components/glas/` (Avatar-Menü, „Fertig“, Wetterzeile), CSS in
  `styles/glas/{shell,tabbar,menus,titles,feedback}.css`. Glas-Flächen stehen in EINER `:where()`-Liste in
  `styles/glas/material.css` (der Wächter prüft, dass alle Blöcke dieselbe Liste tragen); eine Fläche setzt nur Lage,
  Größe, Radius und `--g-surface-*`. Nie `opacity`, `filter`, `mask`, `clip-path` oder `backdrop-filter` auf Vorfahren
  einer Glasfläche (sonst sieht das Glas die Seite nicht mehr); `!important` nur für die 200-ms-Überblendungen bei
  reduzierter Bewegung (K38). **Fenster (Etappe 3a):** jedes `Modal` ist in Glas unter 900 px ein Sheet (mittel/groß,
  Griff, Ziehen), ab 900 px ein Glas-Dialog, ein Fenster aus einem Fenster eine Seite darauf; Laufzeit in
  `components/glas/sheet/` (`useGlasSheet` im `Modal`-Fork, `sheetHost` = Stapel mit `inert`, ein Esc, `data-g-sheets` als
  Scroll-Sperre; `origin` = Auslöser, aus dem das Fenster wächst; `ghost` = Schließen-Bewegung ohne Rolle), CSS in
  `styles/glas/{sheets,sheet-content}.css`. In Glas setzt die Laufzeit Fokus, Esc und Scroll-Sperre, Klassisch bleibt
  beim Upstream-`Modal`. Prüfungen `glas-shots.cjs checks --part sheets` (Szenen `win-…` in
  `scripts/glas-checks-sheets.cjs`). **Gesten und Inspector (Etappe 3b):** Langdruck (550 ms), Rechtsklick oder
  Kontextmenü-Taste auf einer Karte im Raum öffnet in Glas das Kontextmenü (`components/glas/ContextMenu.tsx`, Host in
  `GlasRuntime`, Zustand `stores/glasUiStore.ts`, Aktionen je Entität und Rechten rein in `contextActions.ts`; im
  Bearbeiten-Modus wie Klassisch); `SwipeRow` macht Listenzeilen wischbar (Benachrichtigung verwerfen, Licht aus,
  Garage schließen, Verriegeln; nie Öffnen oder Entriegeln, die Aktion läuft erst per Tipp, ihr Zwilling bleibt in der
  Zeile); das Detail ist ab 1100 px der Inspector (rechts, nicht modal, die Seite rückt zur Seite; `Modal`-Props
  `presentation`/`requestKey`, ein Routenwechsel schließt ihn). CSS in `styles/glas/gestures.css`, Prüfungen
  `checks --part gestures` (`scripts/glas-checks-gestures.cjs`). **Übersicht (Etappe 4, `docs/glas/PLAN-ETAPPE-4.md`):**
  in beiden Stilen die Karte „Hinweise“ (Sektion `'hints'`, nur mit Abweichung, im Bearbeiten-Modus leer; Regeln in
  Core `hints.ts`, Fenster `HintWindows` außerhalb des Rasters), „Aktiv“ an Szenen (Core `activeScene.ts`, Heuristik:
  aktiv, bis sich ein Mitglied ändert) und Netz/Solar gestapelt in der Energie-Karte. Nur Glas: eigene Körper der Karten
  in `components/glas/home/` (Geräte als Kachel/Zeile, Klima und Rollläden mit Raumauswahl,
  `EnergyGlas` mit Tag/Woche/Monat über `ha/useEnergyWindow.ts`), Detail mit `LightBrightnessControl` und `Segment`,
  Bearbeiten ab 900 px mit `EditBar` (ordnen, ausblenden, auf Telefonen ausblenden; `components/glas/edit/`, Hook
  `useGlasSectionEdit`; **keine Größen**, seit F148 fest: `DEFAULT_SPANS` je Seite im Web, `PageLayout.swift` in der App;
  `*SectionSpans`, `*SectionHeights` und `tallSections` bleiben gespeichert, ohne Wirkung), Kontextmenü auch an Szenen und Geräten (`GlasMenuTarget`). CSS in
  `styles/glas/{home,home-cards,home-lists,controls,detail,edit,nvr}.css`. Prüfungen `checks --part home`
  (`scripts/glas-checks-home.cjs`, steuert die Demo über `window.__hapulseDemo` aus `ha/demoControl.ts`). Seit F155
  (30.12.2026) enden auf jeder Seite alle Spalten eines Blocks auf einer Linie (GLAS-DESIGN §5.4): Regeln rein in
  `lib/levelGrid.ts`, der Hook `app/glas/useLevelGrid.ts` misst die Karten und stellt die Zellen absolut in den Prozenten des
  Rasters (`data-g-level`, CSS `styles/glas/level.css`); was eine Karte hergeben kann, steht an ihrem eigenen Element
  (`data-level="rows|spread|area"`, Kopf des Hooks), eine neue Karte mit Liste, Bild oder Diagramm bekommt diese Marke. Seiten
  ohne Bearbeiten (Geräte, Pool, Musik) legen ihre Karten mit `components/glas/LevelCards.tsx`. Räume folgen `lib/roomGrid.ts`
  mit `app/glas/useRoomGrid.ts` (`data-g-room`): jede Kachelreihe reicht von Rand zu Rand. Im Bearbeiten-Modus und auf dem
  Handy gilt das einfache Raster. Dieselben Regeln stehen in der App (`LevelGrid.swift`, `RoomGrid.swift`), beide mit denselben
  Prüffällen: Wer eine Seite ändert, ändert beide; leere Szenen/Geräte sind
  in Glas ausgeblendet (CSS `:has(…__empty)`, nicht im Bearbeiten-Modus). Gleich hohe Karten hat der User am 12.10.
  abgelehnt, nicht wieder einführen. **Übrige
  Seiten (Etappe 5, `docs/glas/PLAN-ETAPPE-5.md`):** nur Glas, fast nur CSS an den klassischen Klassen: Kartentitel über
  der Fläche, ruhige Heroes, Spalten nach Inhaltsbreite (`pages.css`), iOS-Schalter, Stepper, Pillen, Regler und Play
  (`controls.css`), Listen und Felder (`lists.css`), Karten im Raum und in „Klima/Rollläden alle“ (`cards.css`), je Seite
  eine Datei (`security`, `pool`, `energy`, `music`, `devices`, `system`, `settings`); neues Markup nur für
  `Segment` (Zeitraum, Raster/Liste, Hell/Dunkel, Pool-Modus `PoolModeSegment`), die Bearbeiten-Leiste auf Sicherheit,
  Energie, Automationen, Szenen und System, die Menü-Werte (`MoreValue.tsx`, `roomsMenuStatus.ts`) und die Untertitel der
  Chip-Fenster (`chipLabels.ts`; die Zählung steht für beide Stile in Core `chipCounts.ts`). Prüfungen
  `checks --part pages` (`scripts/glas-checks-pages.cjs`; Demo-Hilfen `demoCalls.ts`, `demoEnergy.ts`). **NVR
  (Etappe 6, `docs/glas/PLAN-ETAPPE-6.md`):** die Kameraseite ist das Paket `@sentinel-nvr/web` (immersiv, seit
  0.23.0 ohne Prop); sie meldet sich über `app/glas/useGlasImmersive.ts`, `GlasRuntime`
  setzt `data-g-immersive` (unter 900 px ohne Tab- und Chip-Leiste, `shell.css`), `AppLayout` macht die Inhaltsspalte
  zum dunklen Teilbaum (`data-glas-scheme="dark"`, Variablen aus `applyAppearance`, `<style id="glas-dark-scope">`);
  die Werte der Paket-Hooks (`--nvr-ctl-*`, `--nvr-float-*`, …), der Datumsdialog und der Look der Paket-Teile stehen
  seit Paket 0.21.0 in dessen `@sentinel-nvr/web/ui/glas.css`, `styles/glas/nvr.css` hält nur HAPulses eigene
  NVR-Ansichten. Prüfungen `checks --part nvr` (`scripts/glas-checks-nvr.cjs`, nachgestelltes Sentinel, braucht
  ffmpeg), gegen ein echtes Sentinel `scripts/nvr-sweep-test.cjs … glas`; Details `docs/NVR-INTEGRATION.md` → „Glas-Stil“.
  **Feinschliff (Etappe 7, `docs/glas/PLAN-ETAPPE-7.md`):** Seitenwechsel als View Transition nur in Glas
  (`app/glas/glasNavigate.ts`, `routeChunks.ts`, `motion.css`; Tab-Leiste, Seitenleiste, Mehr-Menü, Kamerakacheln mit
  Morph `g-cam` ins Standbild, Zurück der Kameraseite; alles andere navigiert wie Klassisch), Hover nur mit Zeiger
  (Glas-Hover unter `@media (hover: hover)`, Ruhe-Regeln unter `(hover: none)`, Wächter `styleRules` in
  `test/glasSelectors.test.ts`), Kontrast am Bildschirm (Regeln GLAS-DESIGN §2.5; Fenster über der Kameraseite dunkel,
  `IMMERSIVE_FLOATING` in `glasAppearance.ts`). Sentinel-Übersicht in Glas: ruhiger Kopf (seit Paket 0.21.0 `Hero` als Tafel, Kacheln und Ereignisse
  `GlassNvr`/`GlassSections` aus `@sentinel-nvr/web`, CSS `@sentinel-nvr/web/ui/glas.css`, Gleichstand der Tafel
  `test/glasParity.test.ts`),
  Aktionen hinter „⋯“ (`components/glas/HeaderMenu.tsx`; Tasten, Fokus und Schließen teilt es mit dem Avatar-Menü über
  `app/glas/useGlasMenu.ts`). **Bewegte Zustände (F149):** Zeilen und Karten, die kommen, gehen oder tauschen = `RowsMotion`, wechselnde Wörter
  und Symbole = `StateSpan`, Zahlen = `Counting`, Verläufe erst in Sicht = `ref={seen}` (alle `components/glas/`), Regeln in
  `styles/glas/state.css`; neue Listen und Zustände damit bauen statt mit eigenen Animationen. Prüfungen `checks --part polish` (`scripts/glas-checks-polish.cjs`:
  Übergänge, Hover, Kontrast, Leistung, Stil-Zeile, reduzierte Bewegung); `--engine webkit` für Playwright-WebKit im
  Labor (Blöcke mit CDP werden übersprungen und gelistet). Glas ist nicht Standard; ob es das für alle wird, entscheidet
  der User.

- **Heizplan je Raum (Etappen 1, 2a, 2b, 4 fertig; offen: Thermostat aufnehmen/tauschen)**: je Raum mit Thermostat Plan an/aus, Komfort/Eco und Zeiten, für
  jeden HA-Benutzer ohne Admin-Rechte (Speichern über die Automation `automation.heizplan_speichern`, danach
  Nachlesen). Core (`packages/core/src/heatingPlan.ts`, Tests in `smoke.mjs`), Aufrufe
  (`apps/dashboard/src/ha/heatingPlan.ts`), Demo im Wohnzimmer; Einträge mit dem Label `heizplan` erscheinen nicht unter
  den Geräten eines Raums. Seit Etappe 2a die Karte in „Klima“ (`components/heating/HeatingPlanCard.tsx`, eine
  `[fork]`-Stelle in `Room.tsx`) und ihr Fenster (`HeatingPlanSheet.tsx`, Speicherreihenfolge in `heatingSave.ts`,
  Test `test/heatingCard.test.ts`), Glas in `styles/glas/heating.css`. Seit Etappe 2b die Seite mit den Zeiten
  (`HeatingTimesPage.tsx` als Fenster auf dem Fenster; ihr Körper ist das gemeinsame Bauteil
  `components/schedule/` — `ScheduleTimes`, Ring `ScheduleRing`, CSS `schedule.css` + `styles/glas/schedule.css`, Klassen
  `sched*`, Ton per `sched--heat`/`sched--pool` —, Regeln DOM-frei in Core `timePeriods.ts` (Heizungs-Namen in
  `heatingEdit.ts`), Seiten-Logik in `heatingTimes.ts`); Prüfung `checks --part sheets --only sheetsHeatingTimes`.
  Seit Etappe 4 „Einrichten per Knopf“ für Admins: Räume mit Thermostat ohne Plan (Core `heatingSetup.ts`,
  `search/related` auf den Blueprint), Karte `HeatingSetupCard` (zweite `[fork]`-Stelle in `Room.tsx`), Fenster
  `HeatingSetupSheet`, Hinweis `heating-missing` (Core `hints.ts`), Aufrufe `ha/heatingSetup.ts` (WebSocket für Helfer,
  Zeitplan, Register; die Automation über REST, braucht die HAPulse-Adresse in den CORS-Ursprüngen von HA, seit 2026.8 unter
  Einstellungen → System → Netzwerk; dafür
  `HAConnection.sendMessage`/`restAuth`), Test `test/heatingSetup.test.ts` (nachgebautes HA), Prüfung
  `--only sheetsHeatingSetup` (Demo-Schlafzimmer). Einrichtung in Home Assistant, Aufrufe und Regeln der Karte:
  **`docs/HEIZPLAN.md`**.

- **Geführte Einrichtung** (F158): Anmelden (`pages/Onboarding.tsx`) und „Konto extra schützen“ (Zwei-Faktor, `src/account/`)
  in App und Web mit einer Sache pro Seite, ohne Fachwörter, für Menschen ohne Technik-Wissen (Jannick, 31.12.2026). Bausteine:
  Web `components/guide/` (`GuidePage`, `GuideWindow`, Glas `styles/glas/guide.css`), App `App/Sources/Guide`. Der orange
  Hauptknopf steht auf jeder Seite an derselben Stelle, darunter ist immer Platz für einen zweiten. Fett in Texten = `**…**` im
  Schlüssel. Wörter von iOS („Fortfahren“, „Sichern“, „Vorgeschlagen“, „Code kopieren“) sind am Simulator abgelesen, nicht
  frei wählbar.

- **Native iOS-App** (`apps/ios`, seit 19.11.2026 im Bau): SwiftUI, nur iOS 27, nur Stil Glas. Logik ohne UI in
  `Packages/HAPulseKit` (läuft unter Linux), Bausteine in `Packages/HAPulseUI`, Projekt per XcodeGen (`project.yml`).
  Die Web-Logik ist die Quelle: der Generator `npx vitest run --config apps/ios/tools/export/vitest.config.mts` kopiert
  Texte, Demo-Haus, Glas-Farben und Symbole und schreibt Prüffälle, gegen die `swift test` prüft. Wer Core-Logik ändert,
  die die App nachbaut (Zahlen, Texte, `glasTokens.ts`, …), lässt den Generator laufen. CI `.github/workflows/ios.yml`
  nur Linux (Kit-Tests, Generator aktuell); Build, UI-Tests und Bildschirmfotos auf Jannicks Mac mit
  `apps/ios/scripts/mac-check.sh --post` (Commit-Status „Mac: iOS 27“, Pflicht vor dem Merge eines PRs mit `apps/ios`). Details `apps/ios/README.md`. Feste Regel: alles aus HAPulse-Web (Glas) übernehmen
  oder besser machen, nichts weglassen; jeder PR endet mit einem Abgleich gegen das Web. Zweite feste Regel (08.12.2026):
  Funktionen vollständig wie im Web, Form nach iOS (Apples Vorgaben); was iOS selbst regelt (Hell/Dunkel, Sprache,
  Transparenz, Kontrast), hat in der App keinen eigenen Schalter. Texte, die es nur in der App gibt, stehen trotzdem in
  `packages/core/locales` (alle sieben Sprachen, danach den Generator laufen lassen).

- **Mitteilungen der App** (`apps/push`, seit 27.12.2026 im Bau; Entscheidung: eigener kleiner Dienst, keine fremde
  Cloud dazwischen): hört auf Home Assistant und Sentinel und schickt Mitteilungen direkt an Apple. Workspace-Paket, weil es
  `@hapulse/core` und `@sentinel-nvr/web/api` benutzt; gebaut wird eine einzige Datei `dist/serve.js`. Wann wer was bekommt,
  steht nur in `src/rules.ts` (ohne Netz und Uhr, getestet), was jemand abschalten darf in `src/prefs.ts`: Rauch, Gas, Wasser
  und Alarm haben bewusst keinen Schalter. Texte sind `push.*`-Schlüssel in `packages/core/locales` (alle sieben Sprachen, der
  Dienst übersetzt je Gerät). Der Dienst schaltet nie etwas: Öffnen und Antworten macht die App mit dem Zugang des Menschen,
  Öffnen nur nach Face ID. Bilder gehen nie über Apple, das Gerät holt sie über eine zufällige Adresse vom Dienst. Aufbau,
  Einrichtung und Schnittstelle: `apps/push/README.md`. Die Seiten zum Einstellen haben App (`App/Sources/Push`) und Web
  (`apps/dashboard/src/push`) gleich; ohne Dienst zeigt sie keiner von beiden. Nachrichten vom Haus-Assistenten hebt der
  Dienst auf (höchstens 100, nur für den Empfänger); beide zeigen sie oben in den Benachrichtigungen (`MessagesSection`).

- **Haus-Assistent** (`apps/assistant`, seit 02.12.2026, Etappe 3 von 4: lesen, Änderungen nur als Vorschlag mit Freigabe; HTTP-Dienst mit Anmeldung über das HA-Token
  der HAPulse-Sitzung, nginx leitet `/assistant/api/` weiter). Seite „Assistent“ (`/assistant`, `pages/Assistant.tsx`; Aufrufe
  und Strom-Parser in `apps/dashboard/src/assistant/`, Gespräch in `stores/assistantStore.ts`, läuft beim Seitenwechsel
  weiter; Glas `styles/glas/assistant.css`); ohne Dienst zeigt sie „nicht eingerichtet“: Dienst mit dem
  Claude Agent SDK (API-Schlüssel, nie ein Abo-Login), Home Assistant nur über ha-mcp mit einem eigenen HA-Benutzer.
  Eigenes npm-Paket außerhalb der Workspaces, eigener CI-Job `assistant`. Keine eingebauten Werkzeuge; welche
  HA-Werkzeuge erlaubt oder gesperrt sind, steht allein in `apps/assistant/src/tools.ts` (neue ha-mcp-Werkzeuge
  werden abgelehnt, bis sie dort eingeordnet sind); welche Änderungen ein Vorschlag sein darf, in `src/changes.ts`.
  Claude führt nie selbst etwas aus: der Dienst führt einen freigegebenen Vorschlag nach einer Sicherung aus
  (`src/proposals.ts`, nur mit `HA_MCP_WRITE_URL`). Seit F150 kann er eine Nachricht an Jannick vorschlagen
  (`src/message.ts`, Karte mit „Senden“, `PUSH_URL`); sie geht über `POST /push/api/message` in `apps/push`, der Empfänger
  steht nur dort (`PUSH_MESSAGE_TO`). Kosten je Frage und je Tag begrenzt. Sicherheitsmodell, Aufbau und
  Einrichtung: `apps/assistant/README.md`.

## Optionales Folge-Feature — HA-Kameras live

`docs/NVR-NATIVE-PLAN.md` beschreibt einen **anderen**, noch nicht gebauten
Ausbau: Live-Streams für **beliebige HA-`camera.*`-Entities** (HLS/WebRTC über
Home Assistant) in der Security-`CameraGrid`. Die Sentinel-Integration oben ist
davon unabhängig und bereits umgesetzt.
