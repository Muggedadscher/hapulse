# Fork pflegen: Upstream-Updates + eigene Erweiterungen

Dieses Repo ist ein Fork von **[jlnbln/HAPulse](https://github.com/jlnbln/HAPulse)**.
Ziel: eigene Erweiterungen einbauen **und** die Updates aus dem Original
regelmäßig sauber übernehmen — ohne Merge-Albträume.

Das Grundprinzip: **eigene Änderungen strikt von Upstream trennen.**

---

## 1. Remotes einrichten (einmalig)

```bash
git remote add upstream https://github.com/jlnbln/HAPulse.git
git fetch upstream
git remote -v
# origin    https://github.com/Muggedadscher/hapulse (dein Fork)
# upstream  https://github.com/jlnbln/HAPulse        (das Original)
```

---

## 2. `main` = deine eigene Linie (Fork **+** Upstream)

`main` enthält **deine Erweiterungen**. Neue Arbeit passiert in Feature-Branches
und kommt per PR in `main` (Schritt 3). Upstream-Updates holst du per **echtem
Merge** in `main`:

```bash
git checkout main
git pull origin main            # deinen aktuellen Fork-Stand holen
git fetch upstream
git merge upstream/main         # Original-Updates einmischen
# Konflikte lösen (dank [fork]-Marker leicht zu finden), dann prüfen:
npm run typecheck && npm run build && npm test -w @hapulse/core
git push origin main
```

Konflikte entstehen praktisch nur in den wenigen mit `// [fork]` markierten
Upstream-Dateien (Inventar unten) — wegen der Datei-Isolation bleibt das klein.

> Merke: seit dem Merge der Fork-Features ist `main` **kein** reiner
> Upstream-Spiegel mehr, deshalb `git merge` statt `--ff-only`.

---

## 3. Eigene Erweiterungen in Feature-Branches

Neue Features nicht direkt auf `main`, sondern in einem Branch — dann per PR
zurück nach `main`:

```bash
git checkout main && git pull origin main
git checkout -b feature/mein-feature
# ... entwickeln, committen ...
git push -u origin feature/mein-feature
# danach PR  feature/mein-feature -> main  öffnen und mergen
```

So bleibt `main` immer buildbar und die History nachvollziehbar. Läuft parallel
ein Upstream-Merge in `main`, hol ihn danach mit `git merge main` in deinen
offenen Feature-Branch (behält die History; `rebase main` nur auf noch nicht
geteilten Branches).

---

## 4. Konflikte minimieren — die wichtigste Regel

Je weniger du an **bestehenden** Upstream-Dateien änderst, desto reibungsloser
der Merge. Konkret in diesem Projekt:

1. **Neue Funktionen = neue Dateien.** Neue Komponenten/Module kollidieren
   praktisch nie beim Merge.
2. **Bestehende Dateien nur minimal und markiert anfassen.** Jede Fork-Zeile in
   einer Upstream-Datei trägt den Marker `// [fork]` (bzw. `/* [fork] */` in
   CSS). So findest du deine Änderungen sofort wieder — auch nach einem Merge:
   ```bash
   git grep -n "\[fork\]"
   ```
3. **Keine Umformatierungen** von Upstream-Dateien (kein Reindent, keine
   Import-Sortierung) — das erzeugt Konflikte ohne Nutzen.
4. **Design-Tokens statt Hex-Werte** und die vorhandenen Bausteine (`Modal`,
   `Card`, `EmptyState`, `.btn …`) wiederverwenden — dann bleibt alles im Stil
   und du änderst weniger.

---

## 5. Inventar der Fork-Änderungen

Damit bei einem Upstream-Merge klar ist, wo Konflikte entstehen können.

### Neue Dateien (konfliktfrei)

| Datei | Zweck |
|---|---|
| `packages/core/src/sensorHistory.ts` | Numerisches Sample-Parsing + Demo-Daten für den Pool-Laufzeit-Chart (umbenannt von `history.ts`, um mit Upstreams eigener `history.ts` zu koexistieren) |
| `apps/dashboard/src/ha/history.ts` | History-Facade (`getHistory`, live/demo) — nur noch für `PoolChartCard` |
| `apps/dashboard/src/pages/Nvr.tsx` | NVR-Routen-Einstieg (`/nvr/*`) der nativen Sentinel-Integration |
| `apps/dashboard/src/nvr/**` | Native Sentinel-NVR-Integration (API-Client, Store, Player-Port, Komponenten, Seiten, Home-Karte, CSS) — siehe `docs/NVR-INTEGRATION.md` |
| `packages/core/src/sentinel.ts` | DOM-freies Sentinel-Datenmodell + Helfer (Setup-Parsing, Speicherprognose, Zeitleisten-Runs) |
| `docs/NVR-INTEGRATION.md` | Architektur + Rausnehmen/Neu-Integrieren der NVR-Integration |
| `apps/dashboard/src/stores/navOrderMigration.ts` | Einmalige Seitenleisten-Migration (Übersicht, Räume, NVR, Pool vorn) für gespeicherte `navOrder` |
| `apps/dashboard/test/navOrder.test.ts` | Tests dazu |
| `apps/dashboard/src/stores/settingsScope.ts` | Globale Verwaltung: Scope-Tabelle GLOBAL/USER/DEVICE/SECRET, Extrakt/Diff/Merge, Dokumentformat |
| `apps/dashboard/src/stores/settingsApplyGuard.ts` | Gemeinsamer „Remote wird angewendet“-Schutz beider Sync-Module |
| `apps/dashboard/src/stores/globalSettingsStore.ts` | UI-Zustand der globalen Verwaltung (`hapulse:global-meta` in localStorage) |
| `apps/dashboard/src/ha/globalSettings.ts` | Lesen/Anwenden/Schreiben von `hapulse:global` (HA `system_data`), Einrichten, Teilen |
| `apps/dashboard/src/ha/userSettingsSync.ts` | USER-Felder unter `hapulse:user-settings` (nur im verwalteten Modus) |
| `apps/dashboard/src/ha/managedHooks.ts` | `useIsManaged`, `useSettingsLocked`, `useEditingEnabled` |
| `apps/dashboard/src/components/settings/{EveryonePage,LinksDrawing,useBackup}.tsx`, `GlobalSettings.css`, `src/ha/settingsBackup.ts`, `packages/core/src/settingsBackup.ts` | „Einstellungen für alle“ mit Übernehmen und Sicherung (laden zeigt vorher, was sich ändert, und geht zurück) |
| `apps/dashboard/src/components/settings/{ConnectionsPage,MusicServerModal}.tsx`, `{connections,connectionsStore}.ts` | „Verbindungen“: Zustand von Zuhause, Kameras, Musik und Assistent, Einrichten, Teilen der Zugänge |
| `apps/dashboard/src/components/home/FavoriteToggle.tsx` | Stern im Entity-Detailfenster (eigene Favoriten) |
| `apps/dashboard/test/globalSettings.test.ts` | Tests mit nachgebautem HA (user_data/system_data) |
| `apps/dashboard/test/cameraSource.test.ts` | Kameraquelle, Filter, Raumzuordnung, Namensvorschlag |
| `apps/dashboard/src/components/pool/poolFormat.ts`, `test/poolFormat.test.ts` | Pool: Ring-Restzeit (h:mm ab 1 h), „bis morgen/Wochentag“ |
| `packages/core/src/numberFormat.ts` | `formatNumber` — sprachabhängige Zahlen (Dezimalkomma, Tausendergruppierung), Standard `'en'` |
| `apps/dashboard/src/ha/temperatureUnit.ts`, `apps/dashboard/src/components/home/climateLogic.ts`, `apps/dashboard/test/climate.test.ts` | Klima: Temperatureinheit von HA (`unit_system.temperature` über `subscribeConfig`, live; Demo °C), Sollwert-Regeln (Schritt, Grenzen, Skala je Einheit) und Tests |
| `packages/core/src/garage.ts`, `apps/dashboard/test/garage.test.ts` | Garagentore/Tore (`cover` garage/gate): Erkennung, Status, Aktionen, Zusammenfassung |
| `apps/dashboard/src/components/garage/*` | Garagen-Karte, -Liste, Sicherheits-Sektion, Bestätigung, Symbole, gemeinsame Ton-/Textregel (`garageText.ts`) |
| `apps/dashboard/src/components/home/chipmodals/{GarageModal,LocksModal}.tsx` | Fenster der Home-Chips „Garage“ und „Schlösser“ |
| `apps/dashboard/src/lib/defaultSlot.ts` | Standardplatz neuer Sektionen in älteren gespeicherten Reihenfolgen |
| `packages/core/src/forkChangelog.ts`, `packages/core/scripts/gen-fork-changelog.mjs`, `CHANGELOG.fork.md` | Eigene Releases F1, F2, … (DE + EN) + generierte Markdown-Fassung |
| `apps/dashboard/src/components/changelog/{ForkChangelogModal.tsx,forkEntries.ts}`, `test/forkChangelog.test.ts` | Changelog-Anzeige mit Upstream- und Fork-Releases, Kompaktansicht |
| `apps/dashboard/test/nvrLocales.test.ts` | Jeder `nvr.*`-Schlüssel des Pakets `@sentinel-nvr/web` existiert in HAPulses Locales (sonst erscheint er roh) |
| `packages/core/src/glasTokens.ts` | Stil Glas: Farben, Akzent (`glasAccent`), Federn, Kontrast-Hilfen, Abbildung auf die 24 HAPulse-Tokens + `--g-*` (DOM-frei) |
| `apps/dashboard/src/theme/glasAppearance.ts` | Stil Glas: `applyAppearance` (umhüllt `applyTheme`, schreibt Tokens + `--g-*` + Attribute auf `:root`), `resolveAppearance`, `readPersistedStyle` (Pre-Paint), `watchAppearance`; seit Etappe 6 der dunkle Teilbaum (`<style id="glas-dark-scope">` für `[data-glas-scheme='dark']`) und `setImmersiveThemeColor` |
| `apps/dashboard/src/styles/glas/*.css` | Glas-CSS (`index`, `base`, `accent`, `material`, `motion`; Rahmen seit Etappe 2: `shell`, `tabbar`, `menus`, `titles`, `feedback`; Fenster seit Etappe 3: `sheets`, `sheet-content`; Gesten und Inspector seit Etappe 3b: `gestures`; Übersicht und Detail seit Etappe 4: `home`, `home-cards`, `home-lists`, `controls`, `detail`, `edit`, `nvr`; übrige Seiten seit Etappe 5: `pages`, `cards`, `lists`, `security`, `pool`, `energy`, `music`, `devices`, `system`, `settings`, `onboarding`; Heizplan: `heating`); jeder Selektor beginnt mit `:root[data-style='glas']` |
| `apps/dashboard/src/app/glas/{GlasRuntime,GlasTabBar,GlasNavGroups}.tsx`, `{glasScroll,menuKeys,navGroups,shellStore,useLens}.ts` | Glas-Rahmen (Etappe 2): Scroll-Kante und kleiner Titel, Tab-Leiste minimieren, Linse, Pfeiltasten in Räume-/Mehr-Menü, Gruppen der Seitenleiste, Bearbeiten-Angebot je Seite; seit Etappe 6 `data-g-immersive` an `:root` und die dunkle Browserfarbe, solange die Kameraseite offen ist |
| `apps/dashboard/src/components/glas/{AvatarMenu,DoneCapsule,WeatherLine}.tsx`, `weatherIcon.ts` | Glas am Handy: Avatar-Menü (Benachrichtigungen, Bearbeiten, Einstellungen), „Fertig“, Wetterzeile; Wettersymbol je Zustand |
| `apps/dashboard/test/{glasScroll,menuKeys,navGroups}.test.ts` | Tests des Glas-Rahmens |
| `apps/dashboard/src/components/glas/sheet/{useGlasSheet,sheetHost,sheetStack,sheetMath,sheetMotion,origin,ghost,shake}.ts`, `{SheetHeader,SheetGrabber}.tsx`, `SheetContext.ts` | Glas-Fenster (Etappe 3): Sheet, Dialog oder Seite je Breite und Stapel, Stapel mit `inert` und einem Esc für alle, Wachsen aus dem Auslöser und zurück (Geist), Ziehen am Griff, Übergabe an das nächste Fenster, Fokus hinein und zurück, Schütteln bei falschem Code; seit Etappe 3b der Inspector (Detail ab 1100 px rechts neben der Seite, nicht modal) |
| `apps/dashboard/src/components/glas/{NotificationsSheet.tsx,notificationOrder.ts}` | Glas am Handy: Benachrichtigungen als Fenster (neueste zuerst, Verwerfen, „Alle verwerfen“) |
| `apps/dashboard/test/{sheetMath,sheetStack,notificationOrder}.test.ts` | Tests der Fenster |
| `apps/dashboard/scripts/glas-checks-blocks.cjs`, `apps/dashboard/test/glasCheckBlocks.test.ts` | Blöcke der Browser-Prüfungen: `glas-shots.cjs checks` lässt sie gleichzeitig laufen (`--jobs`, Vorgabe drei je zwei Prozessoren) und legt die Ergebnisse zusammen; ein Block ohne Ergebnis macht den Lauf rot |
| `apps/dashboard/scripts/glas-checks-sheets.cjs` | Fenster-Szenen (`win-…`) und `checks --part sheets` für `glas-shots.cjs` |
| `apps/dashboard/src/components/glas/{ContextMenu,SwipeRow}.tsx`, `{contextActions,swipeMath}.ts`, `apps/dashboard/src/stores/glasUiStore.ts` | Glas-Gesten (Etappe 3b): Kontextmenü der Karten in den Räumen (Langdruck, Rechtsklick, Kontextmenü-Taste; Aktionen je Entität und Rechten), Wisch-Zeilen (Verwerfen, Aus, Schließen, Verriegeln; nie Öffnen oder Entriegeln); `glasUiStore.immersive` seit Etappe 6 (Kameraseite) |
| `apps/dashboard/test/{contextActions,swipeMath}.test.ts` | Tests der Gesten |
| `apps/dashboard/scripts/glas-checks-gestures.cjs` | Gesten-Szenen (`ctx-card`, `swipe-…`) und `checks --part gestures` für `glas-shots.cjs` |
| `packages/core/src/{hints,locks,activeScene,glasEnergy,roomGlance}.ts` | Etappe 4 (DOM-frei, Tests in `smoke.mjs`): Hinweise, Schloss-Regel (aus `lockLogic.ts` nach Core gezogen), aktive Szene (Heuristik), Glas-Energiediagramm (Zeiträume, Balken, Achse, Ø, Vergleich), Werte des Hauptraums und der Geräte |
| `apps/dashboard/src/components/home/{HintsCard.tsx,HintsCard.css,useHints.ts}` | Karte „Hinweise“ in beiden Stilen, ihre Fenster (`HintWindows`, außerhalb des Rasters) und das Sammeln der Eingaben (Tür nach 10 min, Tonne um Mitternacht neu) |
| `apps/dashboard/src/ha/useEnergyWindow.ts` | Glas-Energie: Zeitraum und Vergleich laden, je Zeitraum gemerkt, beim Wechsel das vorige Ergebnis gedimmt; ein gemerktes Ergebnis gilt nur für das Fenster, in dem es liegt (nach Mitternacht ist „heute“ neu) |
| `apps/dashboard/src/ha/demoControl.ts`, `{demoCalls,demoEnergy}.ts` | Nur im Demo-Modus `window.__hapulseDemo` (`patch`, `patchArea`, `placeEntity`, `openDetail`, `entity`; seit Etappe 5 `calls`/`clearCalls` = Protokoll der Dienstaufrufe, `energyConfigured`, `energyHold`, `energyLoads` = Energie nicht eingerichtet, zurückgehalten, gezählte Abrufe, `setUrl`; seit Etappe 7 `admin` = die Einstellungen, wie ein Nicht-Admin sie sieht) für die Prüfungen |
| `apps/dashboard/src/stores/keptOffStore.ts` | Glas: in der Geräte-Karte ausgeschaltete Geräte bleiben bis zum Neuladen als „Aus“ stehen |
| `apps/dashboard/src/components/glas/{Segment,RollingValue,GlasMenuTarget}.tsx`, `useGlasContextMenu.ts` | Glas-Bausteine (Etappe 4): Segment mit Linse (`role="radiogroup"`), rollende Zahl, Kontextmenü an beliebigen Elementen (Szenen, Geräte) |
| `apps/dashboard/src/components/glas/home/*` | Glas-Übersicht: `EnergyGlas` (Zahl `energyFigure.ts`, auch im Mehr-Menü), Hauptraum (`HeroLights`, `HeroGlance`), Geräte (`GlasDeviceItem`), Klima/Rollläden (`SetpointDial`, `BlindPicture`, `BlindButtons`, `RoomStrip`), Räume (`GlasRoomTile`), Szenen (`SceneRing`; Symbol und Farbe je Name in Core `sceneLook.ts`) |
| `apps/dashboard/src/components/glas/edit/*` | Glas-Bearbeiten (Etappe 4, ab Etappe 5 für alle Seiten mit Raster): Leiste `EditBar` (‹ ›, Auge, Handy; keine Größen seit F148), `noDrag.ts`, Hook `useGlasSectionEdit` (die klassischen Handler bleiben in den Seiten) |
| `apps/dashboard/src/components/glas/detail/{GlasDetailHead,LightBrightnessControl}.tsx`, `lightLevel.ts`, `apps/dashboard/test/lightLevel.test.ts` | Glas-Detail: Zustands-Kachel, Zustandszeile, Diagrammfarbe, senkrechter Helligkeitsregler (gesendet beim Loslassen) |
| `apps/dashboard/scripts/glas-checks-home.cjs` | Übersichts-Szenen (`home-hints`, `home-edit`, `energy-bubble`, `detail-light`) und `checks --part home` für `glas-shots.cjs` |
| `apps/dashboard/scripts/glas-checks-pages.cjs` | Etappe 5 (übrige Seiten): `checks --part pages` für `glas-shots.cjs` (Schalter, Regler/Stepper/Pillen/Play, Felder, Abschnitts- und Kartentitel, Rahmen, Bearbeiten, Segmente, das Verhalten jeder Seite `pagesKeep`, Leerzustände, Menüs `pagesMenus`) und die Szenen `<seite>-edit` |
| `apps/dashboard/src/app/glas/useGlasImmersive.ts` | Etappe 6 (E13): die Kameraseite meldet sich als immersiv (`glasUiStore.immersive`); daraus setzt `GlasRuntime` `data-g-immersive` an `:root` (unter 900 px ohne Rahmen, `shell.css`) und `AppLayout` den dunklen Teilbaum |
| `apps/dashboard/scripts/glas-checks-nvr.cjs` | Etappe 6 (NVR): nachgestelltes Sentinel (`192.0.2.10`, Playwright-Route, Aufnahme-Segmente mit ffmpeg), Szenen `nvr-*` und `checks --part nvr` (`nvrImmersive`, `nvrKeep`, `nvrPages`, reduzierte Bewegung, erzwungene Farben, deckend) |
| `apps/dashboard/src/app/glas/{glasNavigate,routeChunks}.ts`, `apps/dashboard/test/glasNavigate.test.ts` | Etappe 7 (K107): Seitenwechsel in Glas als View Transition (Tab-Leiste, Seitenleiste, Mehr-Menü, Kamera öffnen und ihr Zurück; die Entscheidung „welcher Übergang“ ist getestet); das Chunk der Zielseite lädt beim Drücken (dieselben Module wie `Router.tsx`, der Test vergleicht beide Listen) |
| `apps/dashboard/scripts/glas-checks-polish.cjs` | Etappe 7: `checks --part polish` für `glas-shots.cjs` (Übergänge, Hover nur mit Zeiger, Kontrast am Bildschirm, Leistung gegen Klassisch, Stil-Zeile, reduzierte Bewegung) |
| `packages/core/src/chipCounts.ts` | Etappe 5 (K97, DOM-frei, Test in `smoke.mjs`): die Zählung der Home-Chips (Personen, Licht, Türen/Fenster, Alarm, Medien, Pool, Garagen, Schlösser) für die Chips in beiden Stilen und die Untertitel ihrer Fenster |
| `apps/dashboard/src/components/home/chipLabels.ts` | Texte der Chips aus `chipCounts` (beide Stile); `useChipWindow` = Untertitel der Chip-Fenster (nur solange offen), nur in Glas |
| `packages/core/locales/case/*.json`, `packages/core/src/textCase.ts` | Schreibweise der Upstream-Texte (`docs/glas/PLAN-TEXTE.md`): je Sprache nur die Schlüssel, deren Text Upstream klein beginnt, einen Satz oder (Deutsch) ein Nomen klein schreibt oder einen Namen falsch schreibt, gleicher Text bis auf große Buchstaben; `withCase` legt sie über das Wörterbuch (beide Stile) |
| `apps/dashboard/test/{textCase.test.ts,keep-lower.json}` | Wächter der Schreibweise: Überlagerung ändert nur Groß/Klein und Platzhalter nicht; mit ihr beginnt kein Text und kein Satz klein, Namen stehen richtig; Ausnahmen mit Sprache und Grund in `keep-lower.json` |
| `apps/dashboard/src/components/glas/{MoreValue.tsx,roomsMenuStatus.ts}`, `components/glas/home/roomTone.ts` | Glas-Menüs (Etappe 5, K97): Werte und Fuß im Mehr-Menü (Energie heute, Szenen, Systemzustand), Zustand je Raum im Räume-Menü; beide lesen nur bei offenem Menü und behalten beim Schließen den letzten Text; Ton- und Textregel gemeinsam mit den Raumkacheln (`GlasRoomTile`) |
| `apps/dashboard/src/components/glas/PoolModeSegment.tsx` | Glas (Etappe 5): Pool-Modus als Segment (Seite und Fenster; „Manuell“ fragt bei jedem Tipp nach der Dauer) |
| `apps/dashboard/src/components/settings/{AboutPage,AccountPage,AppearancePage,BackupPage,DevicesPage,LanguagePage,NamePage,RoomsPage}.tsx`, `{SettingsList,SettingsLink,SettingsTafel,parts}.tsx`, `settingsNav.ts` | Einstellungen als kurze Liste mit einer Seite je Zeile, Tafel und Suche (F99, GLAS-DESIGN §7.35); `settingsNav.ts` = Baum und Suche, `deviceList.ts` = Regeln der Geräteliste, getestet. Upstreams `EntityRow.tsx` und das Fenster „Entitäten bearbeiten“ sind entfernt (F131) |
| `apps/dashboard/test/{glasAppearance,glasSelectors}.test.ts` | Erscheinung (Umschalten ohne Reste, Pre-Paint-Lesen) und Selektor-Wächter der Glas-CSS (kennt auch die Klassen aus `@sentinel-nvr/web/ui/glas.css`) |
| `apps/dashboard/test/glasParity.test.ts` | Gleichstand mit der Glas-Kopie im Paket `@sentinel-nvr/web`: Werte von `@sentinel-nvr/web/glas` gegen `glasTokens.ts`, Regeln der Paket-Tafel (`.nvr-tafel`, `.nvr-glass`) gegen `material.css`/`pages.css`/`tafel.css`, in beide Richtungen (auch eine neue HAPulse-Regel auf Tafel-Teilen, die das Paket hat). Rot nach einer Änderung an Glas-Werten oder der Tafel: dieselbe Änderung ins Paket bringen |
| `apps/dashboard/scripts/glas-shots.cjs` | Screenshot-Matrix beider Stile, Pixelvergleich, Laufzeitprüfungen (siehe „Feature: Stil Glas“) |
| `docs/GLAS-DESIGN.md`, `docs/GLAS-PLAN.md`, `docs/glas/**` | Designsystem, Etappenplan, Skizze/Screenshots, Umsetzungspläne Etappe 0/1 (`docs/glas/PLAN-ETAPPE-0-1.md`), 2 (`docs/glas/PLAN-ETAPPE-2.md`), 3 (`docs/glas/PLAN-ETAPPE-3.md`), 4 (`docs/glas/PLAN-ETAPPE-4.md`), 5 (`docs/glas/PLAN-ETAPPE-5.md`), 6 (`docs/glas/PLAN-ETAPPE-6.md`) und 7 (`docs/glas/PLAN-ETAPPE-7.md`), Schreibweise der Texte (`docs/glas/PLAN-TEXTE.md`) |
| `packages/core/src/heatingPlan{,Label,Demo}.ts`, `apps/dashboard/src/ha/heatingPlan.ts`, `apps/dashboard/test/heatingPlan.test.ts`, `docs/HEIZPLAN.md` | Heizplan je Raum (Etappe 1): Raum → Automation/Zeitplan/Helfer über Bereich + Label `heizplan`, Zeitplan lesen/normalisieren, Gruppen gleicher Tage, Statuszeile (Test in `smoke.mjs`), Aufrufe ohne Admin-Rechte (Speichern über `automation.heizplan_speichern`, Nachlesen), Demo im Wohnzimmer; Einrichtung in HA: `docs/HEIZPLAN.md` |
| `apps/dashboard/src/components/heating/*`, `apps/dashboard/src/styles/glas/heating.css`, `apps/dashboard/test/heatingCard.test.ts` | Heizplan je Raum (Etappe 2a): Karte in „Klima“ und ihr Fenster (Schalter, Komfort/Eco, Zeiten), Statuszeile, Fensterkontakte und „folgt dem Plan nicht“ (`heatingWindowSensors`, `heatingThermostatDeviates` in Core), Speicherreihenfolge `heatingSave.ts`; Glas-Look in `styles/glas/heating.css`, Fußleiste über die Liste in `sheets.css`. Etappe 2b: Seite mit den Zeiten (`HeatingTimesPage`, `heatingTimes.ts`; Körper = gemeinsames Bauteil `components/schedule/*` mit `styles/glas/schedule.css`; Regeln in Core `timePeriods.ts`/`heatingEdit.ts`, Test in `smoke.mjs`), Szene `win-heating-times` und Block `sheetsHeatingTimes` in `scripts/glas-checks-sheets.cjs` |
| `docs/SYNC.md` | dieses Dokument |

### Geänderte Upstream-Dateien (alle mit `[fork]`-Marker)

| Datei | Änderung |
|---|---|
| `apps/dashboard/vite.config.ts` | `define` `__HAPULSE_BUILD__` (Build-Kennung `hapulse-<sha7>` in der Sentinel-Telemetrie, `NvrCameraPage.tsx`) |
| `packages/core/src/connection.ts` | `fetchSensorHistory()` + Import (Upstreams eigenes `fetchHistory` bleibt daneben); `getSystemDataStrict`/`setSystemData`/`subscribeSystemData`; `subscribeConfig` (HA-Konfiguration, für die Temperatureinheit) |
| `apps/dashboard/src/stores/connectionStore.ts` | Globale Verwaltung vor dem Settings-Sync starten, beim Teardown stoppen; Temperatureinheit abonnieren (Demo: °C), beim Teardown stoppen |
| `apps/dashboard/src/components/{cards,home}/ClimateCard.tsx`, `components/home/HeroRoomCard.tsx` | Temperatureinheit von HA (`useTemperatureUnit`) statt geraten aus `max_temp`; Glas-Klima schreibt die Einheit des Raumsensors bzw. von HA |
| `apps/dashboard/src/ha/settingsSync.ts` | Verwalteter Modus → nur `userSettingsSync`; gemeinsamer Anwende-Schutz |
| `apps/dashboard/src/app/DashboardApp.tsx`, `main.tsx` | Hell/Dunkel pro Gerät (`modeOverride`) auch im First Paint |
| `apps/dashboard/src/app/DashboardApp.tsx`, `main.tsx` | Stil Glas: `applyAppearance` statt `applyTheme` (auch im First Paint aus `hapulse:settings`), `watchAppearance` statt `watchSystemMode`; `DashboardApp.tsx` importiert `styles/glas/index.css` als letztes Stylesheet (so hat auch ein Host, der `<DashboardApp />` rendert, das Glas-CSS) |
| `apps/dashboard/src/pages/Settings.tsx` | Seit F99 neu geschrieben: nur noch Rahmen (Liste, Unterseite, Suche), alles Weitere in `components/settings/` |
| `apps/dashboard/src/ha/useDevices.ts`, `pages/Devices.tsx`, `components/devices/DeviceDetailsModal.tsx`, `components/home/chipmodals/WeatherModal.tsx` | wirksamer Bearbeiten-Schalter (`useEditingEnabled`) |
| `apps/dashboard/src/components/music/QueueCard.tsx` | MA-Verbindung nur für Admins im verwalteten Modus |
| `apps/dashboard/src/components/home/EntityDetailModal.tsx` | Favoriten-Stern im verwalteten Modus; bei Kameraquelle Sentinel Hinweis statt HA-Kamerabild |
| `apps/dashboard/src/pages/Security.tsx` | Kameraquelle Sentinel → keine HA-Kameras |
| `apps/dashboard/src/components/home/SecurityCard.tsx` | Kamerazähler aus Sentinel |
| `apps/dashboard/src/pages/Room.tsx` | Sektion `nvrCameras`, keine HA-Kameras bei Kameraquelle Sentinel; Heizplan-Karte in „Klima“ nach den Thermostaten, „Klima“ auch für den Plan allein, nicht im Bearbeiten-Modus |
| `apps/dashboard/src/pages/Home.tsx` | keine HA-Kamera-Favoriten bei Kameraquelle Sentinel |
| `apps/dashboard/src/ha/useDevices.ts` | `camera.*` ausblenden bei Kameraquelle Sentinel |
| `packages/core/src/index.ts` | Export des `sensorHistory`-, `pool`-, `waste`-, `sentinel`-, `garage`-, `forkChangelog`- und `glasTokens`-Moduls; seit Etappe 4 `locks`, `hints`, `activeScene`, `glasEnergy`, `sizePresets`, `roomGlance`; seit Etappe 5 `chipCounts`; `textCase` (`withCase`); `heatingPlan`, `heatingPlanDemo`, `heatingEdit` (Heizplan); `timePeriods` (Zeiträume des Ring-Editors, Heizplan und Pool) |
| `apps/dashboard/src/components/ui/Modal.{tsx,css}` | Anfangsfokus auf ein Element mit `data-autofocus` (sonst das Panel); kein Fokusrahmen um das Panel selbst |
| `apps/dashboard/src/components/changelog/ChangelogModal.{tsx,css}` | `ReleaseEntry` exportiert (+ optionales `badge`), Stile für Abzeichen und Kompaktliste |
| `apps/dashboard/src/app/AppLayout.tsx`, `pages/Settings.tsx` | `ForkChangelogModal` statt `ChangelogModal`; Auslöser auch bei neuen Fork-Releases; Über: „Version 1.3.2 · F11“ |
| `apps/dashboard/src/stores/{settingsStore,settingsScope}.ts` | `lastSeenFork` (DEVICE, `markVersionSeen` setzt beide Stände) |
| `apps/dashboard/src/stores/settingsStore.ts` | `scryptedUrl`/`scryptedToken`-, `detailHistoryRange`- + Chip-Marker (`poolChipMigrated`, `garageChipMigrated`, `locksChipMigrated`), `wasteSectionMigrated`, `nvrSectionMigrated`, `navOrderV2Migrated` (+ Aufruf `migrateNavOrderV2`); `modeOverride`, `applyGlobal`/`applyUser`/`applySharedSecrets`, `effectiveMode` |
| `apps/dashboard/src/stores/settingsStore.ts` | Stil Glas: `uiStyle`, `glassStrength`, `reduceTransparency` (GLOBAL); `applyGlobal` setzt sie auf den Standard, wenn das Admin-Dokument sie nicht trägt |
| `apps/dashboard/src/app/AppLayout.tsx` | Stil Glas (Etappe 2): `GlasRuntime` vor dem Inhalt, `GlasTabBar` als erste Kinder der Tab-Leiste, Gruppen der Seitenleiste außerhalb des Bearbeiten-Modus (`GlasNavGroups`), Kopf: Zurück 48, Kapsel „Bearbeiten“/„Fertig“ statt des Stift-Knopfs, Wettersymbol je Zustand und „14 °C“ |
| `apps/dashboard/src/components/ui/{PageHeaderActions,EditToggle,PulseLogo}.tsx`, `components/home/HomeTitle.tsx`, `pages/Room.tsx` | Stil Glas (Etappe 2): Avatar-Menü statt Glocke + Avatar am Handy; `EditToggle` meldet Seiten mit Bearbeiten-Modus und hat die Variante `label` (Kopf-Kapsel); Wortmarke 20/25 700; Wetterzeile unter der Begrüßung; Zurück als Glaskreis 44 |
| `apps/dashboard/src/components/notifications/NotificationsPanel.tsx` | Stil Glas (Etappe 2/3): `useNotifications` und `HANotification` (mit `createdAt`) exportiert (Avatar-Menü, Benachrichtigungs-Fenster), Glocke 44; Etappe 3b: Zeilen in `SwipeRow` (Wischen zum Verwerfen), Wisch-Hinweis unter der Liste (nur bei Touch) |
| `apps/dashboard/src/components/ui/Modal.tsx` | Stil Glas (Etappe 3): `useGlasSheet` (Sheet, Dialog oder Seite; Ziehen; Wachsen aus dem Auslöser), Glas-Kopf und Griff, Props `subtitle`, `swipeToClose`, `contentKey`, `returnFocus`, seit Etappe 3b `presentation`, `requestKey` (wirken nur in Glas); in Glas setzt die Laufzeit den Fokus |
| `apps/dashboard/src/components/security/AlarmPanelCard.tsx` | Stil Glas (Etappe 3): Ziffernblock als Fenster (Seite im Alarm-Fenster, sonst eigenes Sheet), schüttelt bei falschem Code; Klassisch unverändert |
| `apps/dashboard/src/components/home/chipmodals/LightsModal.tsx` | Stil Glas (Etappe 3): „Alle ausschalten“ ohne Inline-Größe (prominent per Glas-CSS); Etappe 3b: Zeilen in `SwipeRow` (Wischen zum Ausschalten) |
| `apps/dashboard/src/components/home/EntityDetailModal.tsx` | Stil Glas (Etappe 3): `contentKey` = Entity (ein Tipp auf ein Gruppenmitglied tauscht den Inhalt im selben Fenster); Etappe 3b: `presentation="inspector"`, `requestKey` = `detailSeq` |
| `apps/dashboard/src/components/cards/EntityCard.tsx` | Stil Glas (Etappe 3b): Langdruck, Rechtsklick und Kontextmenü-Taste öffnen das Kontextmenü statt des Details (nicht im Bearbeiten-Modus); nach dem Langdruck schluckt Glas nur den Klick dieses Drucks (`useLongPress` schluckte sonst den nächsten Tipp auf einen Knopf der Karte); Klassisch unverändert |
| `apps/dashboard/src/stores/uiStore.ts` | Stil Glas (Etappe 3b): `detailSeq` zählt jede Anfrage nach dem Detail, auch für die schon gezeigte Entität (der Inspector unter einem Chip-Fenster kommt dann nach oben) |
| `apps/dashboard/src/components/security/LocksList.tsx` | Stil Glas (Etappe 3b): Zeilen in `SwipeRow` (Wischen zum Verriegeln, über `useLockAction`) |
| `apps/dashboard/src/pages/Home.tsx` | Etappe 4: Sektion `'hints'` (vorn, volle Zeile, nur mit Abweichung oder im Bearbeiten-Modus, `HintWindows` außerhalb des Rasters); Glas: `EnergyGlas` statt Upstreams `EnergyWidget` (in F124 gelöscht), Chips nach der Begrüßung (K86), Bearbeiten-Leiste `EditBar` statt der Abzeichen (über `useGlasSectionEdit`), feste Spalten je Karte statt Upstreams Griffen und Höhen (F148) |
| `apps/dashboard/src/components/home/ScenesCard.{tsx,css}` | Aktive Szene (`data-active`, Untertitel „Aktiv“ bzw. „N Geräte“, beide Stile); Glas: Ring, Farbton je Szene, Kontextmenü |
| `apps/dashboard/src/components/home/EnergyWidget.{tsx,css}` | gelöscht (F124); die Übersicht zeigt `EnergyGlas`, ohne eingerichtete Energie die Hinweis-Karte `components/energy/EnergyNotConfigured.tsx` (aus `EnergyCards.tsx` herausgelöst, auch für die Energie-Seite) |
| `apps/dashboard/src/components/home/{HeroRoomCard,DevicesCard,ClimateCard,BlindsCard,ActivityCard,RoomsQuickAccess,SecurityCard,SummaryChips}.tsx` | Stil Glas (Etappe 4): eigene Körper (Lichtkreise, Geräte-Kacheln/-Zeilen, Klima- und Rollladen-Ring mit Raumauswahl, Raumkacheln), Hauptraum hält in Glas seinen Raum 1 min nach einer Aktion, Töne der Sicherheitszeilen (`data-g-tone`), Chip-Farbe (`data-chip`); Klassisch unverändert |
| `apps/dashboard/src/components/home/EntityDetailModal.tsx` | Stil Glas (Etappe 4): Kopf im Fensterkopf (`lead`, `trailing`, Raum als `subtitle`), Licht mit `LightBrightnessControl`, Verlauf mit `Segment` |
| `apps/dashboard/src/components/cards/LightCard.tsx` | Prop `colorOnly` (Glas-Detail: nur Farbtemperatur und Farbe, ohne Kopf, nicht klickbar) |
| `apps/dashboard/src/components/ui/Modal.tsx` | Stil Glas (Etappe 4): Props `lead`, `trailing` für den Fensterkopf |
| `apps/dashboard/src/components/ui/SortableItem.tsx` | Stil Glas (Etappe 4): Drücken auf die Bearbeiten-Leiste startet kein Ziehen (`withoutBarDrag`, seit Etappe 5 aus `components/glas/edit/noDrag.ts`) |
| `apps/dashboard/src/stores/connectionStore.ts` | Demo-Steuerung starten und stoppen (nur im Demo-Modus) |
| `apps/dashboard/src/stores/settingsStore.ts` | Etappe 4: `hintsSectionMigrated` (+ `migrateHintsSection`), `tallSections` (GLOBAL, ohne Wirkung seit F148) |
| `packages/core/src/demo.ts` | Etappe 4: Szenen mit Mitgliedern (`attributes.entity_id`) |
| `packages/core/src/demo.ts` | Heizplan im Demo-Wohnzimmer: Einträge und Register-Einträge aus `heatingPlanDemo.ts`, deren Aufrufe zuerst in `applyDemoService`; im Demo-Takt folgt der Zeitplan der Uhr (`tickDemoHeating`) |
| `packages/core/src/rooms.ts`, `packages/core/src/types.ts` | `EntityRegistryEntry.labels`; Einträge mit dem Label `heizplan` bleiben in `entityIds`, aber nicht in `domains` (wie Diagnose-Entitäten: nicht unter „Sonstiges“, zählen nicht als Gerät) |
| `apps/dashboard/src/components/cards/{ClimateCard,CoverCard,LightCard,ToggleCard}.tsx` | Stil Glas (Etappe 5): Klima mit `data-tone` (was es tut), Rollladen mit `--g-pos` (Position für das Mini-Rollo), Licht- und Schalter-Kachel mit Zustandszeile (die Pille ist ausgeblendet); Klassisch unverändert |
| `apps/dashboard/src/components/{devices/DevicesToolbar,energy/EnergyCards,music/ZonesCard}.tsx`, `pages/Settings.tsx` | Stil Glas (Etappe 5): `Segment` statt der Knöpfe (Raster/Liste, Zeitraum, Hell/Dunkel/Auto); Inline-Größen nur noch in Klassisch |
| `apps/dashboard/src/components/scenes/SceneRoomCard.tsx`, `pages/Room.tsx` | Stil Glas (Etappe 5): Szenen-Kacheln im Look der Übersicht (`data-tone`, Farben per CSS statt inline) |
| `apps/dashboard/src/pages/{Security,Energy,Automations,Scenes,System}.tsx` | Stil Glas (Etappe 5): Bearbeiten-Leiste über `useGlasSectionEdit`, wie die Übersicht; feste Spalten je Karte, Upstreams Griffe und Höhen entfernt (F148); Energie dimmt beim Wechsel des Zeitraums die Karten, statt sie durch die Ladezeile zu ersetzen (`data-g-stale`) |
| `apps/dashboard/src/components/home/SummaryChips.tsx` | Etappe 5 (K97): Zählung und Texte aus `chipCounts`/`chipLabels` (beide Stile; Klassisch zeigt dasselbe) |
| `apps/dashboard/src/components/home/chipmodals/{People,Lights,Doors,Alarm,Media}Modal.tsx` | Stil Glas (Etappe 5, K97): Untertitel aus `useChipWindow`, nur in Glas |
| `apps/dashboard/src/app/AppLayout.tsx` | Stil Glas (Etappe 5, K97): Werte und Fuß im Mehr-Menü (`GlasMoreValue`, `GlasMoreFoot`) |
| `apps/dashboard/src/app/AppLayout.tsx` | Stil Glas (Etappe 6, K103): `data-glas-scheme="dark"` an `.app-content`, solange die Kameraseite offen ist (dunkler Teilbaum, am Desktop auch Kopf und Ränder) |
| `apps/dashboard/src/app/AppLayout.tsx` | Stil Glas (Etappe 7, K107): Tab-Leiste, Seitenleiste und Mehr-Menü navigieren in Glas über `glasLinkClick` (View Transition); Klassisch, Zusatztasten und die Seite, auf der man ist, bleiben beim `NavLink` |
| `apps/dashboard/src/app/Router.tsx` | Stil Glas (F43): `ScrollToTop` springt bei `state.glasScrollY` (Zurück aus einer Kamera, `keptScrollY`) sofort an diese Stelle statt nach oben, nicht bei Zurück/Vor des Browsers (POP, `useNavigationType`) |
| `apps/dashboard/src/components/nav/RoomsMenu.tsx` | Stil Glas (Etappe 5, K97): Zustand je Raum (Symbol wie die Raumkachel, `data-tone`, der Zustand im `aria-label`); Klassisch unverändert |
| `apps/dashboard/src/ha/{energy,service}.ts`, `stores/connectionStore.ts` | Nur Demo (Etappe 5, für die Prüfungen): Energie-Einstellungen und -Abrufe über `demoEnergy.ts`, Dienstaufrufe ins Protokoll `demoCalls.ts`, `setUrl` an die Demo-Steuerung; seit Etappe 7 `setAdmin` (die Einstellungen als Nicht-Admin) |
| `apps/dashboard/src/pages/Home.tsx` | Sections `'waste'` und `'nvr'` (Import, ID, Toggle-Keys, Gate, `renderWidget`) |
| `apps/dashboard/src/pages/Security.tsx` | Section `'nvr'` (Sentinel-Kameras + Ereignisse unter der HA-Kamera-Sektion) |
| `packages/core/src/domain.ts` | `formatEntityState`: Zahl über `formatNumber` (Sprache), numerische Zustände ohne Einheit (sensor/number/input_number/counter) formatiert statt `humanizeState` (Minus ging verloren) |
| `packages/core/src/i18n.ts` | Nicht-ganze Zahlen in Textbausteinen mit Dezimalkomma (ganze Zahlen ungruppiert) |
| `apps/dashboard/src/components/energy/EnergyCards.tsx` | `fmtEnergy`/`fmtCost` mit Sprache (Währung per `Intl`) |
| `apps/dashboard/src/components/{cards,home}/ClimateCard.tsx`, `components/home/chipmodals/WeatherModal.tsx`, `app/AppLayout.tsx`, `components/home/EntityDetailModal.tsx`, `components/system/SystemMonitorCard.tsx`, `components/devices/DeviceEntityRow.tsx` | Anzeige-Zahlen über `formatNumber` (Sprache) |
| `packages/core/src/demo.ts` | Demo-Pool-Entities (`demoPoolEntities`, IDs wie `poolConfig.ts`) — Pool-Seite in Demo/Labor |
| `packages/core/scripts/smoke.mjs` | Testblöcke „pool schedule“, „waste collection“, „sentinel nvr“, „glas tokens“; seit Etappe 4 Hinweise, Schlösser, aktive Szenen, Glas-Energie, Hauptraum; seit Etappe 5 die Zählung der Chips; seit PLAN-TEXTE der Block „text case“ (`withCase`; dass die Case-Dateien nur Schlüssel ihrer Sprache nennen, prüft `apps/dashboard/test/textCase.test.ts`) |
| `apps/dashboard/src/components/home/SummaryChips.tsx`, `SummaryChipsBar.tsx`, `chipmodals/index.ts` | Chips Pool, Garage, Schlösser in der Home-Leiste (+ Fenster, Standardplatz) |
| `apps/dashboard/src/components/home/SecurityCard.tsx` | Garagen-Zeile/-Chip; Schlösser nach gemeinsamer Regel (`lockSummary`: offen rot, blockiert/nicht erreichbar gelb) |
| `apps/dashboard/src/components/security/{LockConfirm,lockLogic}.*` | Bestätigung beim Entriegeln, Code-Feld, Klick-Stopp im Portal; `lockSummary`/`lockTone`/`lockSummaryText` |
| `apps/dashboard/src/pages/{Security,Room}.tsx`, `components/home/{BlindsCard,chipmodals/BlindsAllModal,ActivityCard}.tsx`, `components/cards/EntityCard.tsx`, `components/devices/DeviceEntityRow.tsx`, `components/settings/DomainIcon.tsx` | Garagentore als eigene Sektion, raus aus Rollläden, Symbole/Farben |
| `packages/core/src/{domain,roomIcons,demo}.ts` | Garagentore: Zustandsanzeige, Raum-Symbol `car`, Demo-Tore |
| `apps/dashboard/src/components/home/EntityDetailModal.{tsx,css}` | Bereichs-**Pills** (24H/7D/30D) statt Upstreams 24h/7d-Umschalter |
| `docs/DESIGN.md` | Verweis auf den zweiten Stil „Glas“ (`docs/GLAS-DESIGN.md`) |
| `apps/dashboard/src/app/Router.tsx` | Routen `/nvr/*`, `/pool` |
| `apps/dashboard/src/app/AppLayout.tsx` | Nav-Einträge „NVR" + „Pool" (`nav.nvr`, `nav.pool`), direkt nach „Räume" |
| `apps/dashboard/src/i18n/I18nProvider.tsx` | Schreibweise: jedes Wörterbuch mit seiner Überlagerung `locales/case/<lang>.json` (`withCase`), auch der englische Rückfall |
| `packages/core/locales/*.json` | i18n-Keys `nav.nvr`, `nav.pool`, `history.error/empty`, `nvr.*`, `pool.*`, `waste.*`, `globalSettings.*`, `garage.*`, `locks.*`, `glas.*`, `hints.*`, `home.scenes.{active,members.*}`, `home.energy.solarProduced`, `home.summaryChips.locksAllLocked`, `home.section.*.{waste,nvr,hints}`, `security.section.*.nvr` in **allen** Sprachen (en/de/es/fr/it/pt/sv) |

> Hinweis: `SensorTile.tsx` und die `.sensor-tile--clickable`-CSS-Regel sind seit
> dem v1.2.0-Merge **wieder Upstream-Stand** — siehe „Feature: Sensor-Verlauf".
>
> Hinweis: JSON erlaubt keine `[fork]`-Kommentare. Deshalb sind alle Fork-Keys
> eindeutig unter `history.*` / `nvr.*` / `pool.*` (+ `nav.nvr`, `nav.pool`)
> benannt und am **Dateiende** jeder Locale angehängt — so bleibt die
> Merge-Fläche minimal.
>
> **Wichtig:** Der Parity-Test (`packages/core/scripts/smoke.mjs`) verlangt
> **identische Keys in allen Sprachen**. Neue Fork-Strings also immer in *jede*
> `locales/*.json` eintragen, sonst wird `npm test` rot.
>
> **Schreibweise:** Upstreams Texte bleiben in `locales/*.json` unverändert, auch wo sie klein beginnen
> („türen & fenster“). Die richtige Schreibweise steht je Sprache in `locales/case/<lang>.json` und wird in
> `I18nProvider.tsx` darübergelegt (beide Stile). Fork-Texte werden direkt in `locales/*.json` richtig geschrieben,
> die `nvr.*`-Texte gehören dem Kamera-Paket und bleiben, wie sie sind. Nach einem Upstream-Merge meldet
> `npm test -w @hapulse/dashboard` (`test/textCase.test.ts`) jeden neuen oder geänderten Upstream-Text, der klein
> beginnt, und jeden Eintrag der Überlagerung, dessen Original sich geändert hat oder weggefallen ist: in der
> Überlagerung der Sprache korrigieren, oder, wenn klein dort richtig ist (Fortsetzung eines Satzes, Einheit,
> Beispiel-Adresse), mit Sprachen und Grund in `apps/dashboard/test/keep-lower.json` eintragen. Die Glas-CSS hebt
> keine Buchstaben an (kein `::first-letter`, kein `text-transform: capitalize`).

### Gelöschte Upstream-Dateien

| Datei | Grund |
|---|---|
| `apps/dashboard/src/components/security/AlarmCard.{tsx,css}` | nirgends importiert (die Alarm-Bedienung ist `AlarmPanelCard`); bei einem Upstream-Merge „modified/deleted“ → gelöscht lassen, solange Upstream sie nicht wieder einbindet |

---

## 6. Changelog pflegen

Upstreams Release-Notes (`packages/core/src/changelog.ts`, `CHANGELOG.md`, `version` in den `package.json`) **nie**
für Fork-Änderungen anfassen — sie kommen per Upstream-Merge. Eigene, für Nutzer sichtbare Änderungen kommen im
selben PR nach `packages/core/src/forkChangelog.ts` (neuer Release `F<n+1>`, Datum = Merge-Tag, DE + EN, kurz,
ohne Schlusspunkt; `app: 'same' | 'later' | 'web'` und die passende Zeile in `docs/GLEICHSTAND.md`), dann:

```bash
npm run build -w @hapulse/core && node packages/core/scripts/gen-fork-changelog.mjs   # → CHANGELOG.fork.md
```

Bei einem Upstream-Merge mit neuem Release zeigt „Was ist neu“ beides (nach Datum gemischt); nichts weiter zu tun.

## 7. Vor jedem Push kurz prüfen

```bash
npm run typecheck
npm run build
npm test -w @hapulse/core
```

---

## Feature: NVR (Sentinel NVR, nativ)

Scrypted-Kameras sind i. d. R. **nicht** als HA-Entities exportiert, tauchen
also nicht auf der Security-Seite auf. Die **NVR**-Seite rendert stattdessen
Sentinel NVR (Scrypted-Plugin) **nativ** über dessen HTTP/WebSocket-API:
Übersicht (`/nvr`), Kamera-Zeitleiste mit Live/Aufnahme-Video (`/nvr/:id`)
und eine Home-Karte. Verbindung (Scrypted-URL + Token) wird auf der Seite
gesetzt: die URL liegt in den (mit HA synchronisierten) Einstellungen, das Token
bleibt **gerätelokal** (unter globaler Verwaltung kann der Admin es teilen, s. u.).
Architektur, CORS-Details und die Anleitung zum **kompletten Rausnehmen**:
`docs/NVR-INTEGRATION.md`. Die frühere iframe-Einbettung ist damit abgelöst.

## Feature: Sensor-Verlauf

**Stand seit Upstream v1.2.0:** Upstream hat ein eigenes **Entity-Detail-Modal**
(„more-info", Werte-Chart + Logbook für *alle* Entities) eingeführt, das beim Tap
auf eine Kachel über `uiStore.openEntityDetail` (via `EntityCard`) aufgeht. Ein
Sensor-Tap öffnet jetzt dieses Modal. Das frühere eigene History-Modal des Forks
war damit redundant und wurde **entfernt** (`components/history/*`,
`ha/useHistory.ts`); `SensorTile.tsx` ist wieder Upstream-Stand.

**Fork-Anpassung am Detail-Modal:** Upstreams schlichter 24h/7d-Umschalter wurde
durch eine **Pill-Auswahl (24H/7D/30D)** ersetzt — `[fork]`-markiert in
`EntityDetailModal.{tsx,css}` (`.entity-detail__ranges`/`__range-btn`, Stil des
alten History-Modals). Die Auswahl wird **pro User in den Settings gespeichert**
(`customization.detailHistoryRange`) und bleibt über Entities/Öffnen hinweg
erhalten. Beim Umschalten bleibt das alte Diagramm stehen und dimmt kurz ab,
bis die neuen Daten da sind (Cross-Fade statt Blank) — `.entity-detail__history-view`
in der CSS. Auch die **Pool-Kacheln** („Usage & runtime") öffnen jetzt dieses
Detail-Modal statt eines eigenen Modals.

**Was vom Fork-History bleibt (nur für den Pool-Laufzeit-Chart):**
`packages/core/src/sensorHistory.ts` (numerisches Sample-Parsing + Demo-Daten;
umbenannt von `history.ts`, um mit Upstreams `history.ts` zu koexistieren) und
`apps/dashboard/src/ha/history.ts` (`getHistory`). Die HA-Fetch-Methode heißt
`HAConnection.fetchSensorHistory` — Upstreams `fetchHistory`/`history.ts`/
`HistoryPoint` existieren unverändert daneben. `PoolChartCard` bucketet die
State-History via `dailyRuntimeBars` zu Laufzeit-Balken pro Tag.

## Feature: Stil Glas

Zweiter Stil neben Klassisch, nur Aussehen und Bewegung (Plan `docs/GLAS-PLAN.md`, Design `docs/GLAS-DESIGN.md`, Stand
und Abweichungen `docs/glas/PLAN-ETAPPE-0-1.md`, `docs/glas/PLAN-ETAPPE-2.md`, `docs/glas/PLAN-ETAPPE-3.md`, `docs/glas/PLAN-ETAPPE-4.md`, `docs/glas/PLAN-ETAPPE-5.md`, `docs/glas/PLAN-ETAPPE-6.md`, `docs/glas/PLAN-ETAPPE-7.md` und `docs/glas/PLAN-TEXTE.md`). Klassisch bleibt Upstream-Stand: Glas schreibt seine Werte nur, wenn
`<html data-style="glas">` gesetzt ist, und jede Regel in `styles/glas/` beginnt mit `:root[data-style='glas']`.

Nach jedem Upstream-Merge:

1. `npm test -w @hapulse/dashboard` — der Selektor-Wächter (`test/glasSelectors.test.ts`) meldet jede Klasse, auf die
   Glas-CSS zielt und die Upstream umbenannt oder entfernt hat.
2. Neue HAPulse-Tokens in `ThemeTokens` → `glasThemeTokens` (`packages/core/src/glasTokens.ts`) muss sie abbilden
   (`npm run typecheck` schlägt sonst fehl), dazu `docs/glas/glas-tokens.json → classicMapping` (`smoke.mjs` vergleicht).
3. Neue Flächen in Akzentfarbe (`background: var(--accent)`) → in `styles/glas/accent.css` aufnehmen; sonst erscheinen
   sie in Glas in der dunkleren Akzent-Ink (lesbar, aber nicht wie die Skizze). Neue Schalter: den Knopf im
   eingeschalteten Zustand in die Knopf-Regel dort aufnehmen (in Glas weiß).
4. Neue Ränder an Karten, die einen Zustand zeigen (`border-color` an einem Element mit `.card`), → in die
   `:not(…)`-Liste in `styles/glas/base.css`; sonst blendet Glas sie mit den übrigen Kartenrändern aus.
5. Seit Etappe 2 (Rahmen) zusätzlich: eine neue Seite in `NAV_CONFIG` landet in der Seitenleisten-Gruppe „Bereiche“,
   bis `app/glas/navGroups.ts` sie einordnet; Lucide-Symbole, die die Tab-Leiste gefüllt zeigt, prüft der
   Selektor-Wächter (Klasse und Teile, `FILLED_ICONS`; seit Etappe 5 auch das Pause-Symbol, an dem Glas „spielt“
   erkennt, `MARKER_ICONS`) — ein Lucide-Update, das sie ändert, fällt dort auf; neue
   Elemente in `.app-content`, `.app-tabs` oder der Seitenleiste vor dem Merge in beiden Stilen ansehen (Glas fixiert
   den Kopf, die Tab-Leiste und die Seitenleiste).
6. Screenshot-Matrix ansehen (seit 17.12.2026 nur Glas) und die Laufzeitprüfungen laufen lassen:
   `node apps/dashboard/scripts/glas-shots.cjs shoot --serve apps/dashboard/dist <ordner>`,
   `… checks --serve apps/dashboard/dist` (Kopf des Skripts beschreibt `compare` und `checks`).
7. Seit Etappe 3 (Fenster): jedes Fenster, das `Modal` nutzt, bekommt in Glas Rahmen, Kopf, Griff und Bewegung von
   selbst. Upstream-Änderungen an `components/ui/Modal.tsx` (Fokus, Portal, Esc, Props) mit
   `components/glas/sheet/useGlasSheet.ts` abgleichen: in Glas übernimmt die Laufzeit Fokus, Esc und Scroll-Sperre.
   Neue Fenster und neue Inhalte in Fenstern in beiden Stilen ansehen (Szene in `scripts/glas-checks-sheets.cjs`
   ergänzen, `shoot --scenes win-…`, `checks --part sheets`); Textfelder in Fenstern brauchen in Glas mindestens
   16 px (die Prüfung `sheetsAll` meldet kleinere). Nach einem React-Update `checks --part sheets` immer laufen lassen:
   das Schließen (der Geist, `ghost.ts`) hängt an der Reihenfolge, in der React beim Entfernen Refs löst
   (PLAN-ETAPPE-3 K47).
8. Seit Etappe 3b (Gesten, Inspector): Upstream-Änderungen an `components/cards/EntityCard.tsx` und
   `lib/useLongPress.ts` (Langdruck, `onContextMenu`, Tipp auf Karten) mit `components/glas/ContextMenu.tsx` abgleichen;
   neue Zustands-Aktionen einer Entität gehören in `components/glas/contextActions.ts` (Test). Das Menü misst, hebt
   und spart die Karte als erstes Kind der Hülle `.entity-card-press` aus (die Hülle ist eine Rasterzelle, so hoch wie
   ihre Reihe); ändert Upstream diese Struktur, `checks --part gestures` laufen lassen. Listen, deren Zeilen
   `SwipeRow` umhüllt (Benachrichtigungen, Licht, Garage, Schlösser), behalten ihre Zeile als genau ein Element; ändert
   Upstream das Markup einer solchen Zeile, `checks --part gestures` laufen lassen. Das Detail (`EntityDetailModal`)
   ist in Glas ab 1100 px der Inspector: der Platz, den die Seite dafür macht, hängt an `.app-content` und
   `.app-header-cluster-wrapper` (`styles/glas/gestures.css`, der Selektor-Wächter meldet Umbenennungen). Ein Popup
   der Seite neben dem Inspector (Glocke, Avatar, Räume-Menü) erkennt `sheetHost.ts` an seinem Auslöser
   (`aria-haspopup` und `aria-expanded="true"`) und lässt ihm das Esc; ein neues Upstream-Popup ohne diese Attribute
   schlösse mit demselben Esc auch den Inspector.
9. Seit Etappe 4 (Übersicht): Glas rendert eigene Körper für Hauptraum, Geräte, Klima, Rollläden, Räume und Energie
   (`components/glas/home/`); Upstream-Änderungen an `HeroRoomCard`, `DevicesCard`, `ClimateCard`, `BlindsCard`,
   `RoomsQuickAccess` (und Upstreams gelöschtem `EnergyWidget`) erreichen Glas deshalb nicht von selbst: neue Funktionen dort mit dem
   Glas-Körper abgleichen (Klima: Schritt, Grenzen und schnelle Tipps bleiben in `ClimateCard`, der Körper bekommt sie als
   Props). Eine neue Home-Sektion bekommt in Glas die Bearbeiten-Leiste von selbst; ist sie breiter als eine Spalte, gehört sie in
   `DEFAULT_SPANS` (`pages/Home.tsx`). Upstream-Änderungen an `components/ui/SortableItem.tsx` (Listener) mit
   `components/glas/edit/noDrag.ts` abgleichen, an `Modal` mit den Props `lead`/`trailing`. Danach
   `checks --part home` laufen lassen (Hinweise, aktive Szene, „Nicht verlieren“, Energie, Bearbeiten, Licht, Menü).
10. Seit Etappe 5 (übrige Seiten): Schalter, Regler, Stepper, Auswahl-Pillen und Play der klassischen Seiten
    zeichnet `styles/glas/controls.css` über ihre Upstream-Klassen, Felder und Listen `lists.css`, Kartentitel, Heroes
    und Spalten `pages.css`, die Karten der `EntityCard`-Familie `cards.css`, jede Seite ihre eigene Datei (`security`,
    `pool`, `energy`, `music`, `devices`, `system`, `settings`, `onboarding`); ändert Upstream diese Klassen, das Markup
    von `SectionLabel`, die Köpfe der Karten (`*-card__header`, bei der Garage `__title-row`) oder eine Seite,
    `checks --part pages` laufen lassen. Die Knöpfe für Zeitraum, Raster/Liste, Hell/Dunkel und den Pool-Modus hat
    Glas als `Segment`: neue Optionen dort mitziehen. Die Zählung der Home-Chips steht in Core `chipCounts.ts`; ändert
    Upstream, was `SummaryChips.tsx` zählt, gehört das dorthin (sonst weichen Chip und Fenster-Untertitel ab). Das
    Mehr-Menü (`renderMoreRow` in `AppLayout.tsx`) und das Räume-Menü (`RoomsMenu.tsx`) tragen Glas-Werte; ändert
    Upstream ihre Zeilen, `checks --part pages --only pagesMenus` laufen lassen.
11. Schreibweise der Texte: `npm test -w @hapulse/dashboard` (`test/textCase.test.ts`) meldet neue oder geänderte
    Upstream-Texte, die klein beginnen; korrigiert werden sie in `packages/core/locales/case/<lang>.json` (Hinweis
    „Schreibweise“ im Inventar oben, Plan `docs/glas/PLAN-TEXTE.md`).
12. Seit Etappe 6 (NVR): die Kameraseite ist in Glas das Paket mit `appearance="immersive"`, ihre Glas-Werte setzt
    seit Paket 0.21.0 dessen `ui/glas.css` über die Hooks des Pakets (`--nvr-ctl-*`, `--nvr-float-*`, `--nvr-seg-*`, `--nvr-live-*`,
    `--nvr-shade-top`/`--nvr-shade-bottom`, `--nvr-ease`/`--nvr-dur`, README des Pakets), HAPulses eigene NVR-Ansichten
    `styles/glas/nvr.css` über die Klassen des Pakets. Nach einem Update von `@sentinel-nvr/web` meldet der
    Selektor-Wächter umbenannte Paket-Klassen; die Hooks setzt das Paket selbst. `glas.css` lädt in `index.css` vor
    `ui.css` (die liegt im NVR-Chunk); ihre Regeln gewinnen über `:root[data-style='glas']`, nicht über die Reihenfolge. Unter 900 px nimmt `styles/glas/shell.css` bei
    `data-g-immersive` den Rahmen weg (`.app-content`, `.app-main`, `.app-tabs`, `.app-chips-mobile`); bekommt der
    Rahmen bei Upstream ein neues Element, die Kameraseite am Handy in Glas ansehen. Der dunkle Teilbaum
    (`[data-glas-scheme='dark']`) nimmt dieselben `glasCssVars` und bekommt neue Tokens von selbst. Danach
    `checks --part nvr` laufen lassen (braucht ffmpeg mit VP9 für Bilder und Aufnahme-Segmente des nachgestellten
    Sentinels; ohne ist der Teil rot).
13. Seit Etappe 7 (Feinschliff): Tab-Leiste, Seitenleiste, Mehr-Menü und die Kamerakacheln wechseln die Seite in
    Glas als View Transition (`app/glas/glasNavigate.ts`, Aussehen in `styles/glas/motion.css`). Eine neue Seite in
    `Router.tsx` gehört auch nach `app/glas/routeChunks.ts` (`test/glasNavigate.test.ts` vergleicht beide Listen, sonst
    wartet der Übergang bis zur Kappe auf ihr Chunk). Ändert Upstream die `NavLink`s in `AppLayout.tsx`, das `onClick`
    mit `glasLinkClick` mitziehen. Zurück aus einer Kamera führt an die Stelle, von der aus sie geöffnet wurde
    (`state.glasScrollY`); ändert Upstream `ScrollToTop` in `Router.tsx`, das `keptScrollY` mitziehen. Das Bild landet
    in der Kachel mit `data-nvr-camera` (Bildbox `.nvr-camtile__pic` des Pakets, in Glas auch auf der Home-Karte).
    Glas-eigene Hover-Regeln stehen unter `@media (hover: hover)`; der Selektor-Wächter (`styleRules`) meldet eine
    Tönung unter `:hover` außerhalb davon. Nach Änderungen an Farben, Flächen oder Texten
    `checks --part polish` laufen lassen (`polishContrast` misst jeden sichtbaren Text gegen seinen Grund,
    `polishHover` den Ruhezustand nach einem Tipp, `polishTransitions` die Übergänge, `polishStates` gleitende Zeilen, Zustände, Zahlen und Verläufe).
