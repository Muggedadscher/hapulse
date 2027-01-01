# HAPulse für iOS (nativ, SwiftUI)

Native App für iPhone und iPad, die HAPulse im Stil **Glas** nachbaut (Klassisch wird nicht nachgebaut). Plan, Etappen und
Entscheidungen: `/mnt/project-files/ios-app/PLAN-NATIV-2026-11-19.md` (Projektordner, nicht im Repo).

Nur iOS 27 (Mindestversion 27.0, Entscheidung Jannick 03.12.2026; Liquid Glass, `glassEffect`). Bundle-ID `de.schleerag.hapulse`, URL-Schema `hapulse`.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `Packages/HAPulseKit` | Logik ohne UI (läuft auch unter Linux): Texte (`I18n`, Plural, Zahlenformat), Glas-Farben und Akzent (`RGBA`, `GlasAccent`), Symbole (`SVGPath`), Demo-Haus. `Sources/HAPulseKit/Data` und `Generated/` sind erzeugt. |
| `Packages/HAPulseUI` | SwiftUI-Bausteine: Farben (`.glas(.card)`, `HPTone`), Schrift (`.hpText(.title)`), Glasflächen (`.hpGlass`), Symbole (`HPIcon`), Bewegung (`HPMotion`), Schatten (`.hpShadow`), Karte/Liste (`HPCard`, `HPSection`, `HPListGroup`), Chips (`HPStatusChip`, `HPChoicePill`, `HPStatusPill`), `HPSegment` (Segment von iOS), Schaltflächen (`HPActionButton` in `HPActionRow`), Umbruch (`HPFlow`), Tagesbalken (`HPDayBar`), Schalter (`.hpSwitch()`), Regler (`HPTrackSlider`, `HPLightCapsule`, nur noch im Katalog), Stepper (`HPCapsuleStepper`, `HPRoundButton`), Wischaktion (`hpSwipeAction`), Kacheln (`HPDeviceTile`, `HPRoomTile`, `HPRoomCard`, Raum-Überschrift `HPRoomHead`), Detail (`HPDetailHeader`, `HPHistoryChart`, `HPOnOffBar`), Rollladen (`HPBlindWindow`), Ladering (`HPChargeRing`), Finger über Diagrammen (`hpScrub`, `hpChartScrub`), Dauerbewegung nur für einen Zustand (`hpSwing`, `hpBreathe`; steht in Szenen und bei „Bewegung reduzieren“ still). Nur Darstellung, Daten kommen als einfache Werte. |
| `Packages/HAPulseVideo` | Kamerabild und Ton über WebRTC, nur iOS (die Linux-CI baut es nicht). WebRTC ist Googles unveränderter Bau aus `github.com/stasel/WebRTC` (BSD, `WebRTC-LICENSE.txt`), über die Prüfsumme in `Package.swift` festgelegt; neue Version = neue Adresse und Prüfsumme, danach die Probe wiederholen. Hängt Xcode beim Laden („Resolve Package Graph“), siehe „WebRTC-Paket von Hand laden“. `CameraPlayer` verbindet `SentinelPlayer` (Abspiel-Logik, in `HAPulseKit`/`SentinelKit`, unter Linux getestet) mit `WebRTCPeer`, `CameraScreen` (Bild) und `PlaybackDevice` (Ton; das Mikrofon nur, solange gesprochen wird, mit Apples Echo-Unterdrückung; danach steht die Tonsitzung wieder auf Wiedergabe). Sprechen: Regeln in `SentinelTalk` (`SentinelKit`), Knopf `App/Sources/Nvr/TalkButton.swift`; im Nachbau wird kein Mikrofon geöffnet. In Debug-Bauten stellt `CameraPlayer.loopback()` einen Strom innerhalb der App nach (Szene `video`, Test `testVideo`); die Probe selbst ist `App/Sources/Nvr/VideoProbe.swift`. |
| `App/` | App-Ziel: `HAPulseApp`, Startoptionen für Tests, Anmeldung in `Sources/SignIn` (`AppRoot` zeigt nach der Anmeldung den Rahmen auf der Sitzung von `AppController`), Rahmen in `Sources/Shell` (TabView `sidebarAdaptable`: iPhone 4 Tabs + „Mehr“ wie im Web, iPad Seitenleiste in den Gruppen des Webs mit App-Zeichen; Avatar-Menü, Benachrichtigungen in `Frame.swift`; Detail als Inspector bzw. Sheet; Einstellungen Sprache/Verbindung/Assistent-Adresse/Info; `AppModel` für alle Fenster, `WindowNav` je Fenster), Katalog-Szenen in `Sources/Catalog`. |
| `UITests/` | Bildschirmfotos je Szene × Sprache × Hell/Dunkel. |
| `project.yml` | XcodeGen-Projekt; die `.xcodeproj` wird erzeugt, nie eingecheckt. |
| `tools/export/` | Generator (vitest): kopiert Texte, Demo-Haus, Farben, Symbole aus dem Web und schreibt die Prüffälle. |
| `tools/app-icons.mjs` | Zeichnet die App-Icons `Icon-<Farbe>-<Symbol>` für „Name und Farbe“ (Chromium, Aufruf oben in der Datei). Nach einer neuen Farbe oder einem neuen Symbol laufen lassen, `HomeManagementTests.homeIcons` meldet fehlende. Umgeschaltet wird in `Shell/HomeIcon.swift`, im Demo-Haus nur mit `-hp-icon follow`. |
| `icons.json` | Liste der Web-Symbole, die die App braucht (Lucide = Strich, MDI = Fläche). Leisten und Menüs nehmen SF Symbols. |

## Die Web-Logik ist die Quelle

Was das Web schon rechnet (Zahlen, Plural, Texte, Akzentfarben, später Einstellungsregeln, Klima, Energie …), wird in
Swift nachgebaut und gegen **Prüffälle aus dem Web** getestet (`Tests/HAPulseKitTests/Fixtures/*.json`). Ändert sich die
Web-Logik, den Generator laufen lassen; die Swift-Tests zeigen dann, was nachzuziehen ist.

```bash
# im Repo-Wurzelordner (TZ=UTC wie die CI, sonst verschiebt sich demo.json)
TZ=UTC npx vitest run --config apps/ios/tools/export/vitest.config.mts   # erzeugt Data/, Generated/, Fixtures/
cd apps/ios/Packages/HAPulseKit && swift test                      # Linux oder Mac
```

Der Generator arbeitet mit fester Uhr (`2026-06-15T09:41Z`), damit die erzeugten Dateien stabil sind. Die CI
(`.github/workflows/ios.yml`) prüft, dass sie aktuell sind; rot ist das nur in PRs, die `apps/ios` ändern.

## App bauen (Mac mit Xcode 26)

```bash
brew install xcodegen            # CI pinnt 2.46.0
cd apps/ios && xcodegen generate
open HAPulse.xcodeproj
```

Ohne `-hp-scene` startet die App mit der Anmeldung (bzw. der gespeicherten Sitzung); die Rahmen-Szenen starten im Demo-Haus. Szenen nutzen nie die gespeicherte Anmeldung im Schlüsselbund. Ein `AppController` für alle Fenster (`HAPulseApp`). Bildschirmfoto-Szenen lesen keine gespeicherten Einstellungen. UI-Tests: `testScenes` (alle Szenen × de/en × hell/dunkel; ein Start je Szene und Sprache, dunkel schaltet der Test in der laufenden App um: Darwin-Mitteilung an `SchemeSwitch`, nur bei `-hp-scene`), `testSignInToFrameAndBack` (Anmeldeseite → Demo → Übersicht; Einstellungen → Abmelden → Anmeldeseite), `testSignInForms` (Adresse tippen, fehlende Angaben, Token-Blatt, lokales Netzwerk verboten), `testSignInHomes` (Zuhause auswählen, „Andere Adresse“, mehrere, Laden), `testLargeText` (größte Bedienhilfe-Schrift), `testOverviewStart` (Start: Begrüßung und Platzhalter), `testOverviewHead` (Begrüßung, Name erst beim Scrollen, Chip „Klima“), `testAvatarMenu` (Avatar → Menü → Benachrichtigungen), `testMorePage` (nur iPhone: „Mehr“ mit Gruppen und Fuß „Version … · F…“), `testFavorites` (Favorit über langen Druck anlegen und entfernen), `testDetailSwitchAndLightsOff` (Schalter im Kopf, „Alle ausschalten“), `testIPadSidebar` und `testIPadLandscape` (nur iPad), `testContextMenus` (Menüs bei langem Druck), `testScenesPage` (Szene auslösen, Tafel und Liste ziehen nach, Menü, Raum und zurück), `testScenesPageLooks` (Szene ohne Verbindung, größte Schrift, iPad quer), `testPullToRefresh` (Ziehen auf Übersicht und Räume), `testKeyboard` (nur iPad: ⌘1, ⌘2, ⌘, ⌘R, ⌘.), `testRoomClimateAndHeatingPlan` (Sollwert, Heizplan: Rückfrage, Fenster, Zeiten speichern), `testDetailControls` (Bedienung je Geräteart, Rückfrage bei Garage und Schloss), `testPoolPage` (Seite, Details, Zeiten am Ring ziehen, löschen, neu anlegen; hell, dunkel, größte Schrift), `testPoolManual` (Lauf stoppen und starten, Fenster des Chips), `testPoolUnreachable` (Pumpe ohne Verbindung, hell und dunkel; die Seite auf Englisch), `testDetailHistory` (Verlauf, Zeitraum, eigene Änderung sofort in der Aktivität), `testDevicesPage` (Seite „Geräte“: Liste, Kacheln, Suche, Filter, Unterseite, Gerätefenster mit Bedienung, Bearbeiten: Favorit, Ausblenden, Ausgeblendete zeigen; mit `-hp-airfilter on`, einem Demo-Luftfilter mit Schaltern, Auswahl und Zahl), `testTalk` (Sprechen: Klingelfenster mit langsamem, fehlendem und verbotenem Mikrofon, größte Schrift, Wand-Display, Kameraseite mit Vollbild und Aufnahme, Haustür), `testAutomationsPage` (Seite „Automationen“: Tafel mit gewählter Stunde, Gruppen, Schalter, alle Läufe, Filter, Suche, Fenster; nur im Demo-Haus).

Startoptionen (für Tests und Bildschirmfotos): `-hp-start-wait <Sekunden>` (das Demo-Haus antwortet erst dann, die Seite der Szene steht so lange grau), `-hp-keep` (auch das Demo-Haus merkt sich für `PageMemory`, wie seine Seiten aussahen, und legt die Bilder dazu in `Caches/hp.pages.pictures`), `-hp-talk denied|fails|slow` (Sprechen am nachgestellten Sentinel, mit `-hp-doorbell` und `-hp-nvr busy`: Mikrofon nicht erlaubt, Lautsprecher öffnet nicht, braucht 8 s), `-hp-scene catalog|controls|tiles|detail|signin|shell|rooms|room|settings|sheet|chip|notifications|more|devices|automations|start`, `-hp-locale de`, `-hp-scheme dark`, `-hp-accent 210`; in der Szene `room` auch `-hp-room living_room` (Bereichs-Id des Demo-Hauses) und `-hp-detail climate.living_room` (öffnet das Detail, auch in `sheet`); `-hp-unavailable binary_sensor.bedroom_window,lock.front_door` nimmt Geräten des Demo-Hauses die Verbindung.

Lokales Netzwerk: iOS fragt beim ersten Zugriff der App und lässt ihn dabei oft scheitern (Apple TN3179); die Anmeldeseite von
Home Assistant läuft in Safari und löst die Frage nicht aus. `LocalNetworkGate` greift deshalb vor der Anmeldeseite (und vor dem
Token) einmal auf die Adresse zu und wartet auf die Antwort. Der Simulator kennt die Frage nicht: `-hp-network denied` zeigt in der
Szene `signin` nur den verbotenen Zustand, der echte Ablauf braucht ein Gerät, auf dem die App vorher gelöscht wurde.

Zuhause auswählen: `SignInHomes` liest `homes.json` vom HAPulse-Server (`HAAuth.defaultClientID`, Regeln wie Core `signInHomes.ts`,
Einrichtung `deploy/proxmox-lxc/hapulse-homes.conf.example`). Die Adresse des Haushalts steht nie im Repo. Ohne Liste bleibt das
Adressfeld. In der Szene `signin` zeigt `-hp-homes one|many|slow` eine erfundene Liste.

### WebRTC-Paket von Hand laden

Auf Jannicks Mac blieb Xcodes eigener Download des WebRTC-Pakets hängen („Resolve Package Graph“, kein Netzverkehr, Ursache
offen). Mit der Datei im Cache von SwiftPM löst Xcode sofort auf (23.12.2026):

```bash
URL=https://github.com/stasel/WebRTC/releases/download/159.0.0/WebRTC-M159.xcframework.zip   # wie in HAPulseVideo/Package.swift
curl -sSL -o webrtc.zip "$URL"
shasum -a 256 webrtc.zip   # muss die checksum aus Package.swift sein
# Dateiname im Cache = die Adresse, jedes Zeichen außer Buchstaben und Ziffern als „_“
mkdir -p ~/Library/Caches/org.swift.swiftpm/artifacts
cp webrtc.zip ~/Library/Caches/org.swift.swiftpm/artifacts/"$(printf %s "$URL" | sed 's/[^A-Za-z0-9]/_/g')"
```

## Auf ein echtes iPhone

Immer die optimierte Fassung (`-configuration Release`). Ohne die Angabe baut Xcode die Entwicklungsfassung (`-Onone`),
und die ist auf dem Gerät spürbar langsamer:

```bash
cd apps/ios && xcodegen
xcodebuild build -project HAPulse.xcodeproj -scheme HAPulse -configuration Release -destination id=<iPhone> \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=<Team> CODE_SIGN_STYLE=Automatic
```

Seit dem 28.12.2026 kommt die App über TestFlight (Jannick und sein Vater). App Store Connect nimmt einen Build nur mit
Datenschutz-Angaben an: `App/Resources/PrivacyInfo.xcprivacy` für die App und je eine in `App/Extensions/*`. Wer eine
Schnittstelle neu benutzt, für die Apple einen Grund verlangt (UserDefaults, Dateidatum, Systemlaufzeit, freier Platz,
aktive Tastaturen), trägt sie dort mit Grund ein. `ITSAppUsesNonExemptEncryption` ist `false`, weil die App nur
Standard-Verschlüsselung benutzt (TLS von iOS, DTLS/SRTP von WebRTC). Jeder Zweck-Text (`NS…UsageDescription`) muss in der
`Info.plist` stehen, auch wenn nur eine Bibliothek die Schnittstelle kennt: ohne `NSCameraUsageDescription` lehnte Apple
den ersten Build ab (ITMS-90683, WebRTC kennt die Gerätekamera).

## CI

`ios.yml` auf GitHub: nur noch die Linux-Prüfungen, Kit-Tests (`swift:6.3.3-noble`) und „Generator aktuell“. Das
Web-Autoupdate (CT 210) schaut nur auf `ci.yml`, die iOS-CI hält kein Web-Deploy auf.

Build, UI-Tests und Bildschirmfotos laufen auf Jannicks Mac (seit 08.12.2026; der macOS-Runner von GitHub bekam vom
19.11. bis 03.12. in 13 von 60 Läufen keinen Platz):

```bash
apps/ios/scripts/mac-check.sh          # Kit, Generator, xcodegen, UI-Tests iPhone 17 Pro und iPad Pro 13" (neuestes iOS 27)
apps/ios/scripts/mac-check.sh --post   # dazu Commit-Status „Mac: iOS 27“ auf GitHub (sauberer Stand, Commit gepusht)
apps/ios/scripts/mac-check.sh --only testEnergyPage,testDoorbell --device iphone   # Zwischenstand: nur diese Tests, ohne Status
apps/ios/scripts/mac-check.sh --parallel   # iPhone und iPad gleichzeitig (einmal bauen), notiert den knappsten freien Speicher
apps/ios/scripts/mac-check.sh --erase-sims # unter 30 GB frei die zwei Test-Simulatoren vor dem Lauf leeren und wie von Hand eingerichtet vorbelegen (Tastatur-Einführungen gesehen, iPad mit Apps im Vollbild; nur auf Jannicks Mac)
```

Ergebnis, Logs, Bildschirmfotos und Ergebnis-Bundles liegen in `apps/ios/screenshots/mac/<commit>/` (nicht im Repo),
die Zusammenfassung in `summary.txt`. Nach einem grünen vollen Lauf leert das Skript die zwei Test-Simulatoren auf Jannicks Mac,
sobald sie zusammen mindestens 20 GB belegen (`RESET_SIMS_GB`), nach einem roten nie. Andere Simulatoren fasst es nicht an.
Seit PR 242 ist `--parallel` der Normalfall. Ein PR, der `apps/ios`
ändert, wird erst gemergt, wenn sein letzter Commit den grünen Status „Mac: iOS 27“ trägt. Eine Cloud-Sitzung kann
iOS-Code schreiben, aber nicht prüfen: den Lauf macht eine Sitzung auf dem Mac.

Reihenfolge der Läufe (Jannick, 23.12.2026, „Ja, gemeinsam prüfen“). Ein voller Lauf dauert parallel rund 75
Minuten (28.12.2026, 79 Tests je Gerät) und wächst mit jeder Seite; jeder Merge zwingt die übrigen PRs zu einem neuen Lauf:

- Ein neuer Stand wird zuerst nur gebaut. Zwischenstände und Bilder für den Vergleich mit dem Entwurf kommen aus
  `--only` mit den Tests der Seite.
- Den vollen Lauf mit `--post` gibt es erst auf dem Head, den der Thread der Seite nach dem Bildvergleich freigegeben hat.
- PRs mit freigegebenen Bildern, die nur noch auf den vollen Lauf warten, dürfen in einen Sammelzweig und bekommen dort
  zusammen einen Lauf. Gemergt wird genau der geprüfte Stand. Ein PR ohne Bild-OK kommt nicht in die Gruppe.
- Der Sammelzweig bekommt einen eigenen PR, der Mac merged ihn mit `sha=<Head>`, die enthaltenen PRs schließen sich
  dann als gemergt. Hat der Zweig mit main zwei gemeinsame Vorfahren (ein enthaltener PR kam schon über einen anderen
  Weg auf main), zeigt GitHub ihn als nicht mergebar, obwohl nichts kollidiert: main einmal einmischen, mit
  `git rev-parse HEAD^{tree}` prüfen, dass der Inhalt gleich blieb, und den vollen Lauf auf dem neuen Head machen
  (24.12.2026, PR 277).
- Web-PRs, die unter `apps/ios` nur erzeugte Dateien, Prüffälle oder Tests ändern, brauchen den Status auch und kommen
  in den nächsten Sammelzweig. Die F-Nummer nimmt, wer zuerst auf main kommt; die Nummern sind lückenlos
  (`forkChangelog.test.ts`), der Spätere zählt beim Einmischen hoch.

Zeit der UI-Tests (gemessen 27. und 28.12.2026, `scripts/ui-times.py <Lauf>/iphone.log` zeigt je Test und Schritt, wo sie bleibt):

- Ein App-Start kostet rund 6 s (Hell und Dunkel deshalb mit `switchScheme` statt neu starten).
- `waitForExistence` ist im Test-Ziel ersetzt (`UITests/QuickWait.swift`): es schaut sofort statt erst nach 1 s und lässt
  einem Element, das erst beim Warten dazukommt, 0,6 s zum Hereinfahren. War es schon da, kann ein Tipp direkt
  danach in eine laufende Bewegung fallen und geht verloren: dann `settle()` davor.
- Steht im Protokoll „App animations complete notification not received“, hat XCTest 60 s umsonst gewartet. Bekannt: ein
  Kontextmenü auf etwas in einem `reorderable()`-`ForEach`; der Test startet dann mit `-hp-drag off` (`cardsReorderable`).
  Selten auch nach einer Drehung (testTalk auf dem iPhone in 2 von 8 Läufen, testNvr und testOverviewTurned auf dem iPad):
  Ursache offen, `settle()` vor der nächsten Drehung hilft nicht. Der Test wird nicht rot, dauert aber mehrere Minuten länger.
- Verworfen: vier Simulatoren zugleich (Mac überlastet, Tests rot), optimiert gebaute App (3 % schneller, 2 Minuten längerer Bau).

## Regeln

- **Alles aus HAPulse übernehmen oder besser machen, nichts weglassen** (Jannick, 20.11.2026). Jeder PR endet mit einem
  Abgleich der portierten Teile gegen HAPulse-Web im Stil Glas (Karten, Fenster, Texte, Gesten, Zustände). Was fehlt, wird
  nachgezogen oder mit seiner Etappe als offen eingetragen. Abweichungen nur, wenn die App es besser macht, und im PR genannt.
- **Funktionen vollständig wie im Web, Form nach iOS** (Jannick, 08.12.2026). Was das Web kann, kann die App auch; wie es
  aussieht und wo es steht, entscheiden Apples Vorgaben (Human Interface Guidelines, iOS-27-Bausteine). Was iOS selbst
  regelt, regelt die App nicht doppelt: Hell/Dunkel, Sprache, „Transparenz reduzieren“ und „Kontrast erhöhen“ kommen nur
  aus iOS, die App hat dafür keine eigenen Schalter.
- **Nativ besser als das Web**: Jeder PR schaut auch, ob iOS es besser kann als das Web (Gesten, Systembausteine), statt das
  Web nur nachzubauen. Was nur nativ geht (Widgets, Kurzbefehle, Live-Aktivitäten, Mitteilungen) und was davon ohne
  bezahltes Apple-Konto geht, sammelt `docs/nativ-besser.md`. Jannick legt die Reihenfolge fest.
- **Mitteilungen** (`App/Sources/Push`, Logik `HAPulseKit/Push`, Inhalt `HAPulsePush`; Dienst `apps/push`): `PushCenter` ist
  der eine Ansprechpartner von iOS (Erlaubnis, Apples Adresse, Tipp auf Mitteilung oder Knopf), `PushHost` führt im
  vorderen Fenster dorthin. Zwei Erweiterungen: `HAPulseNotify` holt das Bild aus dem Haus (nur `HAPulsePush`, wenig Speicher),
  `HAPulseNotifyView` zeichnet die große Ansicht. „Öffnen“ ist nie ein Hintergrund-Knopf: das Klingelfenster geht auf und
  fragt Face ID. Signieren braucht das bezahlte Team (`HP_PUSH: "YES"` in `project.yml`, ohne bezahltes Team
  `NO`), `HP_CRITICAL` erst mit Apples Freigabe für kritische Hinweise. Im Demo-Haus zeigt die App ihre Muster
  selbst (`PushSample`), auch im Simulator. Startwerte: `-hp-push allowed|denied|unasked`, `-hp-notify <Art>`,
  `-hp-sensors on`. Töne: `tools/sounds/make.py`. UI-Tests `testNotificationSettings`, `testNotifications`.
- **Live-Anzeigen** für Backofen und Garage (`HouseActivity` in `HAPulsePush`, Worte und Kurve in `HAPulseKit/Push/HouseWords.swift`,
  Zeichnung in der Erweiterung `HAPulseLive`): im echten Haus startet, ändert und beendet sie nur der Dienst (`apps/push/src/live.ts`)
  über Apple, die App gibt ihm dafür Apples Adressen weiter (`HouseCards`) und lebt dabei nicht. Name und Felder von
  `HouseActivity` sind die Schnittstelle zum Dienst: nie nur auf einer Seite ändern. „Schließen“ (`CloseGarage`) läuft in der
  App im Hintergrund und verlangt ein entsperrtes iPhone; öffnen lässt sich von einer Karte aus nichts. Höchstens 160 pt hoch.
  iOS 27 zeichnet die Karten auch im hellen Modus dunkel (`colorScheme` ist dort immer `.dark`), deshalb eine feste dunkle, durchscheinende Farbe.
  Zwei Karten stapelt iOS: das offene Tor liegt vorn, das geschlossene hinter dem Backofen (`Phase.rank`, gleich in `livepost.ts`).
  Im Demo-Haus startet die App sie selbst (Verbindungen → Mitteilungen). Startwert
  `-hp-live heating|ready|open|closed|both`, UI-Test `testLiveCards`.
- Sprache: die App erklärt die sieben Web-Sprachen in `project.yml` (`CFBundleLocalizations`); iOS bietet dann in den
  iOS-Einstellungen der App die Zeile „Sprache“ an, die App folgt `Locale.preferredLanguages`. Die Web-Sprache des
  Benutzers gilt in der App nicht. Die Einstellungen der App zeigen nur die aktuelle Sprache und öffnen die iOS-Einstellungen.
- Die Zusammenfassungs-Chips (Licht, Türen & Fenster, Garage, …) stehen nur auf der Übersicht, nicht auf anderen Seiten.
- Bausteine von iOS statt Nachbau (Paket 2 des Apple-Abgleichs):
  - Seiten, die nur eine Liste sind (Räume, Mehr), sind ein `List` von iOS (`PageList`, Zeilen mit `pageListRow()`):
    Drück-Zustand, Pfeil und iPad-Zeiger kommen vom System. Kein eigenes `listRowBackground`, es nimmt den Drück-Zustand.
    Gruppen mitten in einer Seite bleiben `HPListGroup`.
  - Wischen nur über `hpSwipeAction` (`swipeActions` von iOS); der ScrollView darum trägt `swipeActionsContainer()`.
    Ohne Aktion keinen Wisch anhängen (`enabled: false`): ein leerer ließ die Zeile verschoben stehen.
    Damit wird die Zeile zu einer neuen Ansicht; in Fenstern deshalb `chipSwipe`, das ihren Platz in der Liste hält.
    Wie im Web löst Durchziehen nie aus (`allowsFullSwipe: false` fest in `hpSwipeAction`), die Aktion läuft auf Tipp.
  - Werte (Helligkeit) mit dem `Slider` von iOS und der Zahl daneben, ohne `step` (iOS 27 zeichnet sonst Striche).
  - `HPSegment` ist der `Picker` von iOS im Segment-Stil; Symbole darin sind Apple-Symbole (`systemImage`).
  - Benachrichtigungen: auf dem iPhone ein Blatt, auf dem iPad ein Popover am angetippten Avatar (`notificationsAnchor`).
    Oben darin „Nachrichten“ (`MessagesSection`, Daten `PushStore.messages`): was der Haus-Assistent weitergibt. Gelesen ist,
    was beim Schließen in der Liste stand. Ein Tipp auf die Mitteilung öffnet das Fenster dort (`notificationsMessage`; auf dem
    iPad nimmt es der Avatar der sichtbaren Seite). UI-Tests `testAvatarMenu`, `testMessageNotification`
    (`-hp-notify message` meldet die älteste Nachricht des Demo-Hauses).
- Aufbau nach Apple (Paket 3 des Apple-Abgleichs):
  - Titel stehen in der Zeile des Avatars (`pageTitle`, `.inlineLarge`), keine Zeile nur für den Avatar. Aufgeschobene
    Seiten (Raum, aus „Mehr“) haben dort Zurück und den kleinen Titel (`pushed: true`). Auf der Übersicht ist
    der Name des Zuhauses der Titel (siehe Geschmack).
  - Übersicht wie Apple Home: „Favoriten“ (Bereich `devices` des Webs, auch ausgeschaltete), Räume stehen seit
    F155 nicht mehr dort (Jannick, 30.12.2026).
    Leere Bereiche erscheinen nicht. Reihenfolge und Ausblenden kommen weiter aus den Web-Einstellungen.
  - Karten der Übersicht (Abgleich mit dem Web: `docs/uebersicht-abgleich.md`): auf dem iPad in Spalten
    (`OverviewGrid`, Regeln in `HomeGrid`: 290 pt Mindestbreite, höchstens 4 Spalten; feste Breite je Karte in
    `HomeGrid.span`, die Höhe folgt dem Inhalt), auf dem iPhone und mit den Bedienungshilfe-Schriftgrößen untereinander. Seit F155 enden alle
    Spalten eines Blocks auf einer Linie (`LevelGrid` im Kit, dieselben Prüffälle wie `lib/levelGrid.ts` im Web; was eine Karte
    hergeben kann, sagt sie mit `CardFlex`), Regeln in GLAS-DESIGN §5.4. Ein neuer Bereich wird in `OverviewPage.sections` herausgefiltert, solange er nichts zeigt, sonst bleibt
    im Raster ein leerer Platz. Das Tonnen-Fenster gehört der Seite: es bleibt offen, auch wenn der Hinweis verschwindet.
  - Energie-Karte (`Overview/EnergyCard.swift`): die Regeln in `Home/Energy.swift` (Zeitfenster, Balken, Vergleich, Achse,
    Ø, Batterie jetzt) mit Prüffällen aus dem Web (`Fixtures/energy.json`: sechs Zeitzonen, Tage mit 23 und 25 Stunden,
    beide Formate des Netz-Eintrags), Texte in `EnergyText`. `EnergyStore` lädt einmal je Stunde (90 s nach der vollen
    Stunde, wenn Home Assistant die Stunde geschrieben hat) und hält jeden Zeitraum; beim Wechsel bleibt der alte gedimmt
    stehen, bis der neue da ist. Nicht an den Minuten-Takt der Seite hängen. Ohne Energie-Einrichtung keine Karte.
    `DemoEnergy` erfindet die Statistik wie das Demo des Webs (gleiche Zahlen, geprüft). „Details“ führt zur Energie-Seite.
  - Energie-Seite (`Sources/Energy`, Vorlage `pages/Energy.tsx`): Tafel mit Zeitraum (Heute/Woche/Monat/Jahr), dann die
    Karten in der gespeicherten Reihenfolge (`energySectionOrder`, ausgeblendete und auf dem Telefon ausgeblendete weg,
    feste Breiten `EnergyPage.span`) im Raster der Übersicht: Batterie, Verbrauch nach Herkunft, Solar nach Ziel, Geräte,
    Wasser, Gas. Regeln in `Home/EnergyPage.swift` (Einstellungen beider Netz-Formate, Summen, Kosten, Zeitfenster mit
    `new Date(y, m, d)` von JavaScript, Balken, Anteile, Vergleich) gegen `Fixtures/energyPage.json` (260 Fälle in sechs
    Zeitzonen mit Sommerzeit, Jahreswechsel, Schalttag); `EnergyPageStore` lädt wie `EnergyStore` je Stunde, die Texte
    baut `EnergyPageWords` in der App. „Jetzt“ fehlt noch.
  - Seite „Geräte“ (`Sources/Devices`, Vorlage `pages/Devices.tsx` und `DeviceDetailsModal`): Tafel mit Zustand und vier
    Zahlen, je Raum eine Liste, Geräte ohne Raum auf einer Unterseite; Suche, Filter und Ansicht (Liste/Kacheln) oben.
    Regeln in `Home/Devices.swift` (Aufbau der Geräte, Suche, Bedienung je Zeile) und `Home/SystemHealth.swift` gegen
    Prüffälle aus dem Web, Symbol und Farbe in `Home/DeviceLook.swift`. Die Liste entsteht neu, wenn sich Register,
    Ausgeblendetes oder Namen ändern, nicht bei jedem Zustand. Das Gerätefenster (`DeviceWindow`) hängt wie das Detail an
    `DetailInspector`: iPad Inspector, Telefon Blatt; das Detail einer Entität liegt darüber, Schließen führt zurück.
    Entriegeln und Garage öffnen laufen über `GuardedActions`. Admins bearbeiten es über „⋯“: Favorit
    (`toggleFavorite`) und Ausblenden (`HomeSession.setHidden`, Schreibweg wie `updateLayout`, die Liste wird auf dem
    frisch gelesenen Dokument geändert). Abgleich: `docs/geraete-abgleich.md`.
  - Seite „System“ (`Sources/System`, Vorlage `pages/System.tsx`): Tafel mit Zustand und Ringen, Aktivität, Systemmonitor,
    Batterien; dahinter Unterseiten für alle Änderungen, alle Batterien und alles, was nicht antwortet. Nur lesend.
    Regeln in `Home/SystemPage.swift`, der Batterie-Verlauf (Wochenmittel aus der Statistik von Home Assistant, „verliert
    schnell“) in `Home/BatteryTrend.swift`. Das Batterie-Fenster (`BatteryTrendWindow`) hängt an `DetailInspector`, das
    Gerät liegt darüber, Schließen führt zurück (`WindowNav.showBattery`). Die Aktivitäts-Karte teilt sich die Seite mit
    der Übersicht. Demo: `-hp-system on` (Ausfälle, Batterien ohne Wert), `busy` (dazu Warnungen). Abgleich:
    `docs/system-abgleich.md`.
  - Seite „Automationen“ (`Sources/Automations`, Vorlage `pages/Automations.tsx`): Tafel mit letztem Lauf, den Läufen von
    heute je Stunde (`HPHourBars`) und vier Zahlen, „Letzte Aktivität“ mit dem Auslöser, je Kategorie eine Liste mit
    Schaltern (`automation.turn_on`/`turn_off`, ohne Rückfrage wie im Web), dazu eine Unterseite mit allen Läufen und ein
    Fenster je Automation. Regeln in `Home/Automations.swift` (Gruppen, Reihenfolge, Suche; gegen
    `Fixtures/automations.json` aus dem Web) und `Home/AutomationRuns.swift` (Läufe und Auslöser aus Home Assistants
    Logbuch). `AutomationsModel` hängt an `WindowNav`, damit Seite und Fenster dieselben Läufe zeigen;
    `AutomationsFeed` hält sie aktuell (neuer Lauf sofort aus `last_triggered`, sein Auslöser 6 s später aus dem
    Logbuch, um Mitternacht neu). „Jetzt ausführen“ gibt es bewusst nicht. Abgleich: `docs/automationen-abgleich.md`.
  - Seite Sicherheit (`Sources/Security`, Vorlage `pages/Security.tsx`, Abgleich `docs/sicherheit-abgleich.md`):
    Regeln in `Home/SecurityPage.swift` (welche Geräte, welche Karten in welcher Reihenfolge, die Tafel), die Tafel
    gegen `Fixtures/securityTafel.json` (das gerenderte `SecurityTafel` des Webs). Schlösser und Garagentore handeln
    über `lockRequests`/`doorRequests` (`Shell/GuardedActions.swift`), jetzt auch für mehrere auf einmal („Alle …“);
    Entriegeln und Öffnen fragen und wollen danach Face ID (`DeviceOwner.confirm`, `NSFaceIDUsageDescription`).
    Die Zeilen teilen sich Seite und Fenster (`LockRow`, `GarageRow`, `PersonRow`). Der Alarm
    (`AlarmPanelCard`, Regeln `Home/AlarmPanel.swift`) schaltet wie das Web, mit Code über `AlarmCodePad`; seine Arten
    stehen als Liste mit Häkchen, auf der Seite und im Fenster hinter dem Alarm-Chip (`-hp-alarm` zeigt die Zustände).
    Die Kameras von Sentinel stehen in `NvrSecuritySection` (`Nvr/NvrCards.swift`).
  - Seite Szenen (`Sources/Scenes`, Vorlage `pages/Scenes.tsx`, Abgleich `docs/szenen-abgleich.md`): Regeln in
    `Home/ScenesPage.swift` (Zahlen, Räume, Abschnitte, Breiten, Zeiten; `scenesPage.json`), Symbol und Farbe je Name in
    `Home/SceneLook.swift` (Core `sceneLook.ts`, `sceneLook.json`). Die Kachel ist die der Übersicht (`SceneTileCell`); ihr
    Ring nach dem Tipp steckt in `HPSceneCircle`.
  - Seite NVR (`Sources/Nvr`, Vorlage `NvrOverviewPage` und die `CameraPage` aus `@sentinel-nvr/web`): Regeln und Laden in
    `SentinelKit` (`SentinelOverviewStore`, `SentinelTafel`, `SentinelDayBook` = Tage einer Kamera, jeder einmal, heute alle
    15 s), der Player ist `SentinelPlayer` mit `HAPulseVideo`. Bilder nur über `NvrPictures` (`client.picture`, eigene
    Sitzung ohne Platten-Cache, denn das Token steht in der Adresse). Die Kameraseite ist immer dunkel und baut den Strom ab, sobald sie
    nicht zu sehen ist. Die Zeitleiste (`NvrTimeline`) ist eine leere `UIScrollView` über einer Zeichnung: iOS liefert Wischen,
    Schwung und Ränder, `SentinelTimelineModel` (SentinelKit, getestet) rechnet daraus die Zeit auf der Linie, steuert den
    Player und gruppiert die Ereignisse; ein `CADisplayLink` läuft nur schnell, solange sich etwas bewegt. Tabs, Filter,
    Datum und „Live“ stehen in `NvrPanel`. Clip: `SentinelClipMaker` (Bereich, Kante auf der Linie, Auftrag am Plugin, Datei),
    Oberfläche `NvrClip`; gesichert wird über das Teilen-Blatt von iOS. Die App ist auf dem iPhone hochkant, nur diese Seite
    darf sich drehen (`Shell/Orientation.swift`); solange sie vorn ist, stellt `AppShell` die Leiste des iPads nicht um,
    sonst würde die Seite neu gebaut und die Stelle in der Aufnahme ginge verloren. Bild-in-Bild (`CameraPiP`) gibt es im Simulator nicht, nur auf Geräten. `-hp-nvr busy|calm|offline|setup` setzt ein gezeichnetes Sentinel ein (`DemoSentinel`), das Video kommt dann
    aus der App selbst (`CameraPlayer.loopback`). Ein Sprung läuft schnell zum Ziel (Jannick,
    27.12.2026), nur ein weiter wird hart geschnitten.
  - Kameras auf anderen Seiten (`Nvr/NvrCards.swift`, `Nvr/NvrParts.swift`): Übersicht, Raum, Sicherheit und NVR teilen sich
    je Fenster einen `SentinelOverviewStore`; die Seite, die vorn liegt, holt die Daten (`followsSentinel`). Eine Kamera
    öffnet sich auf der Seite, auf der man ist (`WindowNav.openCamera`), Zurück führt dorthin zurück.
  - Sentinel einrichten und Räume zuordnen (`Nvr/NvrSetupViews.swift`, Logik `SentinelSetupForm`, `SentinelRoomDraft`,
    geschrieben von `HomeSession.saveSentinel`/`saveCameraRooms`): die Adresse geht in das gemeinsame Dokument (ohne globale
    Verwaltung in das eigene), das Token in den Schlüsselbund dieses Geräts, bei `shareSecrets` zusätzlich in das
    gemeinsame. Das Token gehört zu seiner Adresse und geht an keine andere. Abmelden, eine abgelehnte und eine neue
    Anmeldung löschen es vom Gerät. Ein Passwort geht nur an die angezeigte Adresse und wird nirgends gespeichert.
  - Seite Pool (`Sources/Pool`, Vorlage `pages/Pool.tsx`, Abgleich `docs/pool-abgleich.md`): Regeln in `Home/Pool*.swift`
    gegen Prüffälle aus dem Web, Aufrufe in `HomeAssistant/PoolService.swift`. Dieselben Karten zeigt das Fenster des
    Chips (`PoolWindowBody`). Die Pumpe selbst schaltet die App nie, nur Modus, Dauer, Ziele und Zeitplan.
  - Zeiten auf einem 24-Stunden-Ring: Ring, Uhrzeit-Felder und Knöpfe zusammen in `PlanTimes` (`Shell/PlanTimes.swift`, Heizplan und
    Akku; der Pool hat seine eigene Seite), der Ring selbst ist `HPPeriodRing` (`HAPulseUI`), Regeln in `Home/PeriodRing.swift`; Ton je Zeit und
    Symbole gibt der Aufrufer an. Heizplan und Akku-Zeitplan sollen ihn übernehmen.
  - Bearbeiten einer Seite mit Karten (Übersicht, Energie, System, Sicherheit, Szenen, Automationen, Musik; ein Baustein für alle): „Bearbeiten“ nur
    für Admins (`HomeSession.canEditLayout`, wie `EditToggle` im Web), auf dem iPad links neben dem Avatar, auf dem iPhone auf jeder
    Seite im Avatar-Menü; in der Leiste steht dort nur „Fertig“. Der Avatar sitzt überall fest in der Ecke (`topBarPinnedTrailing`),
    die Seite meldet ihren Modus über `PageBar` an `hpPageToolbar`. Oberfläche in
    `Shell/PageEditing.swift` (oben steht, wie eine Seite sie einbaut): `pageEditButton`, je Karte `PageEditCard` mit einer
    Leiste wie `EditBar` im Web (verschieben ‹ ›, auf dem Telefon ↑ ↓, ausblenden, „auf Telefonen ausblenden“) und `pageReorder`.
    **Größen stellt niemand ein (F148):** wie viele Spalten eine Karte nimmt, steht fest in `span` der Seite (`HomeGrid`, `EnergyPage`,
    `SecurityPage`, `ScenesPage`, `Automations`; System überall eine), ihre Höhe folgt dem Inhalt. Früher gespeicherte Größen
    (`…SectionSpans`, `…SectionHeights`, `tallSections`, `roomSectionSpans`) bleiben in den Einstellungen liegen und werden nicht gelesen. Ausgeblendete Karten bleiben im Modus blass sichtbar, eine Karte wird dort bewegt und nicht bedient
    (`acts: true` schaltet Karten, die etwas auslösen, auch für VoiceOver ab; die Menüs der Zeilen sind leer). Regeln je Seite in `Home/PageLayout.swift`
    (`.home`, `.energy`, `.system`, `.security`, `.scenes`, `.automations`, `.music`; **eine neue Seite kommt dazu und in `all`**, sonst speichert nichts).
    Auf der Musikseite haben die Karten wie im Web feste Plätze (`hidesOnly`): dort nur Ausblenden, ohne Pfeile und Ziehen.
    Die Übersicht zeigt im Modus auch Karten ohne Inhalt (mit einem Satz) und steht dann im einfachen Raster.
    Eine Karte ohne festen Text (Raum, Kategorie) gibt ihren Namen mit (`PageEditCard(name:)`).
    `HomeSession.updateLayout` schreibt nur Felder EINER Seite: mit globaler
    Verwaltung in `hapulse:global` (frisch gelesen, nur die Felder darübergelegt, `rev` + 1, wie `writeDoc` im Web;
    `frontend/set_system_data` darf nur ein Admin), sonst in den Schnappschuss `hapulse:settings`. Schlägt das Schreiben
    fehl, zeigt die App wieder das Dokument von Home Assistant. Karten, die das Web kennt und die App nicht zeigt
    („Jetzt“, Sentinel, die Haustür ohne ihren Controller), behalten beim Verschieben ihren Platz. Die Breiten bekommt
    das Raster als Liste (`OverviewGrid(spans:)`): durch `reorderable()` kommt `layoutValue` einer Karte nicht bis zum Raster. Beim
    Bearbeiten steht jede Karte in ihrer Reihenfolge (`flex: nil`), damit man eine verschobene auch wandern sieht. Dazu lassen sich Karten auf iPhone und iPad an ihren Platz
    **ziehen** (iOS 27 `reorderable`/`reorderContainer`, nur im Modus): `PageLayout.dragged` setzt den Zug aus den
    Einzelschritten der Pfeile zusammen, er endet also dort, wo ebenso viele ‹ › hinführen. Die Pfeile bleiben für
    VoiceOver und Tastatur.
  - Bearbeiten von Raumseite, Chips und Leiste: jeder Schritt ist ein `LayoutEdit` (`Home/LayoutEdit.swift`), der auf dem gezeigten und
    noch einmal auf dem frisch gelesenen Stand rechnet (`HomeSession.updateLayout(_ edit:)`); er ändert nur den Eintrag des einen
    Raums und behält gespeicherte Einträge, die die App gerade nicht zeigt. Raumseite: `WindowNav.roomEditing`, Leiste je Abschnitt
    in `RoomPage`, Kacheln mit `EditTile` (Auge an der Ecke, `Shell/EditParts.swift`), Ziehen je Abschnitt mit `dragReorder`.
    Ein Abschnitt ist auf dem iPad so breit wie seine Kacheln. Chips: `SummaryChipsRow`, solange `overviewEditing` an ist.
    Leiste: Einstellungen → „Seiten“ (`SettingsPagesPage`, Regeln in `NavEdit`); rutschen die Einstellungen dabei selbst zwischen
    „Mehr“ und der Leiste, bleibt die Seite offen (`PageStep.settings`; auf dem iPad `WindowNav.settingsPage` neben der Liste).
  - Batterie einstellen (`Home/BatteryControl.swift`, Port von core `batteryDetails.ts` E5 und `batteryControl.ts` E5b):
    findet Ladegrenze, Reserve, Modus und Leistungs-Sollwert über die Registry, rechnet aus dem Entwurf die Aufrufe
    (`saveCalls`, die Grenzen in sicherer Reihenfolge, der Modus zuletzt, mit Sollwert auch Plan aus/an) und, was ✓ im
    Fenster tut (`window`, Kopie der Ableitung aus `EnergyBatteryWindow.tsx`). Geprüft gegen
    `Fixtures/battery-control.json` (160 zufällige Häuser mit je 4 Entwürfen, 8 feste, Pläne, Leistungsstufen). `HomeSession.runBattery`
    (`HomeAssistant/BatterySave.swift`, Port von `ha/battery.ts`) sendet nacheinander, nimmt bei einem Fehler das
    Ausschalten des Plans zurück und sagt, wie viel hält; `recheckBattery` schaut 2 s später noch einmal. Ein Aufruf wartet
    wie im Web, solange die Verbindung lebt (der Ping merkt eine tote, 10 Minuten sind nur die letzte Grenze); geht die App
    während eines Speicherns in den Hintergrund, hält `AppController.pause` die Verbindung bis 25 statt 10 s.
    `DemoHA.refuse` lässt Aufrufe scheitern (Tests). Die Prüffälle enthalten feste Häuser für die Wege der App (Plan aus,
    an, fremd, zu stark, keiner; ✓ ohne Steuerungs-Entwurf).
    Im Fenster: Modus mit Rückfrage, „Laden bis“ und Reserve als Schieber, ✓ im Kopf. Mit „Manuell“ die Steuerung
    (`Energy/BatterySteering.swift`): Dauerhaft (Ruhen/Laden/Entladen mit Leistung in 50-W-Stufen) oder Zeitplan; die
    Zeiten-Seite ist ein eigenes Blatt mit Ring und Uhrzeit-Feldern wie beim Heizplan (`PlanTimes`), ihr ✓ übernimmt
    nur in den Entwurf. `DemoHA` kennt `scheduler.add`/`edit`/`run_action` (der Plan entsteht und läuft wie echt).
  - Batterie-Fenster (`Energy/BatteryWindow.swift`, „Details“ der Batterie-Karte auf der Energie-Seite). Regeln in
    `EnergyBattery.detail` (Leistung, Kapazität, „voll um“/„reicht bis“ auf die Viertelstunde, Grenzen, Modus) und
    `Home/BatteryHistory.swift` (Phasen, Reihe aller Batterien je Minute, Demo-Tage, Texte in `BatteryText`), geprüft
    gegen `Fixtures/battery.json` (drei Zeitzonen, drei Sprachen). `BatteryHistoryStore` lädt 8 Tage (ein Tag mehr als
    gezeigt, für den echten Anfang der ältesten Phase) und alle 5 Minuten neu. Uhrzeiten baut `BatteryText.time` selbst,
    weil Foundation sie unter Linux anders schreibt; vor AM/PM steht wie in Node ein normales Leerzeichen.
  - Kacheln: ein Raster (`HPTileGrid`), eine Höhe, nur Name und Zustand. Unter der Raum-Überschrift ohne Raumnamen
    (`shortName`), in den Favoriten mit (`fullName`). Aus = Fläche `card`, Schrift `label`, nur der Kreis grau.
  - Farbe nach Geräteart: Licht gelb, Schalter und Sauger grün, Ventilator türkis, Medien blau, Klima orange. Das Web
    färbt auch Schalter gelb.
  - Türklingel (Abgleich: `docs/klingel-abgleich.md`): `DoorbellHost` liegt um die ganze Shell, hört auf jede Seite und
    öffnet das Klingel-Fenster; Regeln in `Doorbell` (Kit, Prüffälle aus dem Web), Zustand auf dem Gerät in
    `DoorbellState` („gesehen bis“ in `UserDefaults`, Screenshot-Szenen getrennt davon). Das Demo-Haus bekommt eine Klingel
    nur mit `-hp-doorbell on` (`ring`: klingelt 3 s nach dem Start), sonst bleibt es das Demo-Haus des Webs; dann mit
    zwei Schnellantworten und der Haustür als Schloss (gespeicherte Einstellungen des Demo-Servers). „Öffnen“ geht über
    `LockRequest` (eigene Wörter, `onDone`) und fragt immer, `Locks.Service.open` nur, wo das Schloss selbst öffnet.
    Das Bild der Tür (Standbild, live auf Tipp) ist `Nvr/LivePicture`, im Klingelfenster und auf der Haustür-Seite.
    Einstellungen: `Doorbell/DoorbellSettingsPage`, Aufrufe in `DoorbellSettingsService` (Kit). `DeviceMode` (Kit) sagt, ob
    dieses iPad ein Wand-Display ist: Bildschirm bleibt an, Klingeln sofort live, Gong wie für Wand-Displays eingestellt.
  - Haustür (`Sources/Door`, Abgleich: `docs/haustuer-abgleich.md`): Seite des Türcontrollers (ESPHome), erreichbar über
    ihre Karte auf „Sicherheit“ (`PageStep.door`, kein Menüpunkt). Regeln in `Door*` (Kit), Zustand und Aufrufe in
    `DoorService`; ohne Controller in Home Assistant erscheint nichts, ohne Türkontakt fehlt nur, was ihn braucht. Das
    Schloss des Controllers steht dann nicht mehr bei den Schlössern. „Öffnen“, Finger und Gäste gehen über
    `HomeSession.call`/`send`, Öffnen immer über `.lockRequests` (Blatt mit Rückfrage, dann Face ID). Demo-Haus:
    `DemoDoor`, in Szenen nur mit `-hp-door on|open|locked|offline|waiting|mismatch|timeout|bare`, in der Demo der
    Anmeldung immer.
  - Assistent (`Sources/Assistant`, Vorlage `pages/Assistant.tsx`): Der Dienst läuft neben HAPulse unter
    `/assistant/api/`, nicht bei Home Assistant. Die Adresse nimmt die App aus dem Feld unter „Verbindungen“
    (`UserDefaults` `hp.assistantUrl`), sonst aus `customization.hapulseUrl` der Admin-Einstellungen (trägt der Browser
    eines Admins selbst ein, nur mit globaler Verwaltung). `AssistantHTTP` schickt bei jedem Aufruf ein frisches
    Home-Assistant-Token nur an diese Adresse und folgt keiner Weiterleitung. Regeln, Stream (`AssistantSSE`) und
    Markdown (`AssistantMarkdown`) im Kit mit Prüffällen aus dem Web (`Fixtures/assistant.json`); das Gespräch
    (`AssistantChat`) hängt an der Sitzung, läuft also beim Seitenwechsel weiter. Das Demo-Haus zeigt den Assistenten
    wie das Web als nicht eingerichtet, mit `-hp-assistant on` antwortet `DemoAssistant` (Bilder, UI-Test).
  - Verbindungen (`Sources/Connections`, Einstellungen → Verwaltung, nur Admins): die eine Stelle für Zugänge. Zustand je
    Teil und Texte im Kit (`Connections`, `ConnectionsStore`), gefragt wird erst, wenn die Seite oder die Einstellungen
    offen sind (`followsConnections`). Ein Teil, den das Haus nicht hat, erscheint nicht. Nur was sich nicht selbst
    verbindet, hat „Einrichten“. „Für alle im Haus“ (`HomeSession.setSharesTokens`) legt die Zugänge in
    `hapulse:global` oder nimmt sie dort heraus, vorher kommen sie in den Schlüsselbund dieses Geräts. Neue Zugänge
    gehören hierher, nicht auf die Seite, die sie braucht. Bilder: `testConnections`.
  - Verwaltung (`Sources/Shell/Settings`, nur Admins): „Räume“, „Geräte“ mit einer Seite je Raum (`DeviceList` im Kit,
    `WindowNav.deviceScope`: auf dem iPhone geschoben, auf dem iPad in derselben Spalte mit „‹“), „Einstellungen für alle“
    samt Sicherung (`SettingsBackup`, gleiche Datei wie im Web) und „Name und Farbe“. Gemeinsame Bausteine in
    `ManageParts.swift` (`FittedSheet` = Fenster so hoch wie sein Inhalt). Geschrieben wird nur über `HomeSession`
    (`setRoomOrder`, `rename`, `setAccent`, `activateManagement`, `load` …), das den Stand von Home Assistant als Grundlage
    nimmt. „Sicherung laden“ öffnet das Dateifenster von iOS; für Bilder nimmt `-hp-backup sample` eine erfundene Datei.
    Bilder: `testManageRoomsAndDevices`, `testManageEveryone`, `testManageLook`.
  - Heizplan einrichten (`Sources/Rooms/HeatingSetupViews.swift`, Regeln `HeatingSetup`, Aufrufe
    `HeatingSetupService`): die Fenster hängen an der Raumseite, nicht an der Karte, denn die Karte verschwindet mit dem
    neuen Plan. Im Demo-Haus fehlt der Plan im Schlafzimmer; Bilder-Szenen zeigen das nur mit
    `-hp-heating open|blocked|fails|slow`. Bilder: `testHeatingSetup`.
  - Zwei-Faktor (`Sources/Account`, Regeln `TwoFactor`, Ablauf `TwoFactorFlow` im Kit): `TwoFactorHost` erinnert höchstens
    einmal am Tag, nur auf der Übersicht, nie über einem anderen Fenster und nie auf einem Wand-Display; dazu die Zeile in
    „Hinweise“ und die in „Konto und Verbindung“. `TwoFactorGuide` führt mit einer Sache pro Seite (Bausteine `Sources/Guide`,
    Web `components/guide`): Frage, Code in „Passwörter“ holen, mit Apples Einfügen-Knopf (`UIPasteControl`) einsetzen, fertig;
    „Klappt nicht?“ führt zur Hilfe. Das Kopieren bleibt mit Absicht: Es beweist, dass der Code gesichert ist, denn ein Aussperren
    kann auch ein Admin nicht aufheben. Home Assistant nimmt beim Einrichten nur den Code dieses Augenblicks; einen eben
    abgelaufenen ersetzt `TwoFactor.lateCodes` durch den aktuellen. Das angefangene Einrichten gehört der Sitzung, nicht dem Fenster: wer in
    „Passwörter“ gesichert hat und später zurückkommt, muss denselben Schlüssel vorfinden. Der Link `apple-otpauth` nennt
    als Aussteller die Adresse des Hauses, daran findet „Passwörter“ die gespeicherte Anmeldung. Im Demo-Haus nur mit
    `-hp-mfa off|asked|on` (jeder sechsstellige Code gilt, `000000` ist falsch). Bilder: `testTwoFactor`.
  - Raumseite (Abgleich mit dem Web: `docs/raumseite-abgleich.md`): oben Temperatur und Luftfeuchte (`RoomGlanceRow`,
    Tipp öffnet die Quelle), an der Überschrift „Licht“ der Knopf für alle Lichter, in „Klima“ breite Kacheln mit − +
    (`ClimateTile`) und darunter der Heizplan (`HeatingPlanCard`). Alles andere wird im Detail bedient:
    `DeviceControls` wählt nach Geräteart, neue Arten kommen dort dazu. Eigene Namen aus dem Web (`entityOverrides`)
    über `HomeSession.name(of:)` bzw. `ShellDevice.make(ownName:)`.
  - Verlauf und Aktivität im Detail (`DeviceHistory`): `EntityHistoryStore` liest `history/history_during_period` und
    `logbook/get_events` wie das Web und hängt Änderungen an, solange das Detail offen ist. Was gezeichnet wird, rechnet
    `EntityHistory` (Abschnitte, Ausdünnen langer Zeiträume, Prüffälle `Fixtures/history.json`). Der Zeitraum gilt für alle
    Geräte und liegt wie im Web in `detailHistoryRange`. Im Demo-Haus erfindet `DemoHA` die Vergangenheit mit den Regeln
    des Webs und merkt sich, was geschaltet wird. Messwerte haben keine Aktivität (Home Assistant führt keine).
  - Schlösser und Garagentore nur über `lockRequests` und `doorRequests` (`Shell/GuardedActions.swift`): Entriegeln und
    Öffnen fragen immer nach. Erneut gefragt wird nur nach einer Ablehnung (`HAError.refused`), nie nach einem Abbruch
    oder ohne Antwort: der Befehl kann angekommen sein. Sollwerte nur über `SetpointStepper`, Regler nur über
    `SettledSlider` (senden erst beim Loslassen, halten den Wert bis zur Antwort, höchstens 4 s).
  - Heizplan: Regeln in `HeatingPlans`, Schreibwege in `HeatingService.swift` (Vorlage `heatingSave.ts`, Weg durch Home
    Assistant in `docs/HEIZPLAN.md`). Der Aufruf gelingt auch, wenn die Automation ablehnt; darum wird nachgelesen und
    verglichen, und das Fenster bleibt sonst offen. `DemoHA` prüft Anfragen wie die Automation; die Demo-Zeitpläne
    folgen der echten Uhr, darum liest kein UI-Test den Zustand „jetzt“. Uhrzeiten wählt `HPTimeField` (5 Minuten; zeigt
    immer den Wert, der gilt; `DatePicker` von SwiftUI tut das nicht).
  - Im Hintergrund wartet `AppController.pause` bis zu 10 s auf laufende Aufrufe (`HomeSession.running`), bevor die
    Verbindung endet. Speichern in mehreren Schritten gehört darum in `HomeSession.working`. Automationen antworten
    erst nach ihrem Lauf: solche Aufrufe mit `mayTakeLong`.
  - Räume: iPhone Liste, iPad Raster aus Raumkarten. „Mehr“ in den Gruppen der Seitenleiste.
  - Fensterkopf (`HPDetailHeader`): × links, Titel und Untertitel in der Mitte, rechts höchstens ein runder Knopf
    (`HPHeadSymbol`: Stern, „⋯“ oder ✓). Die Symbol-Kachel steht nur bei Geräten und Tonnen davor. Breite Aktionen
    („Alle ausschalten“) stehen als Knopf unter dem Kopf, der Schalter eines Geräts neben seinem Zustand. Den Stern gibt es
    wie im Web nur, wenn der Admin die Einstellungen für alle verwaltet (Demo: `-hp-managed on`). Ein Gerät nennt seinen
    Namen und seine Prozentzahl nur einmal.
  - Aktivität: Balken mit Uhrzeiten und die letzten Wechsel darunter (`ActivityList`); echte Verläufe folgen mit der
    Detail-Etappe, bis dahin nur im Demo-Haus.
- Gefühl (Paket 4 des Apple-Abgleichs):
  - Haptik an einer Stelle: `AppRoot` spielt `HomeSession.feedback` ab. Nur Handlungen des Benutzers lösen sie aus:
    leichter Impuls beim Schalten, Erfolg nach der Antwort von Home Assistant, Warnung bei einer neuen Fehlermeldung.
    Zustände, die von selbst kommen, bleiben still. Keine eigene `.sensoryFeedback` in Views.
  - Zoom: die Quelle trägt `hpZoomSource`, das Ziel `hpZoomTarget` (`Shell/Zoom.swift`). Auf dem iPhone ist das Detail
    darum ein eigenes `.sheet(item:)`; das Blatt eines `.inspector` nimmt den Zoom nicht an. Auf dem iPad bleibt es der
    Inspector, ohne Zoom. Der Namensraum gehört dem Stapel (`PageStack`, `MoreStack`): derselbe Raum kann in zwei
    Stapeln offen sein. Räume öffnen nur über `WindowNav.openRoom`, dann führt Zurück dorthin, wo man war.
    Die Fenster des Rahmens (Chips, Klima, Rollläden, Wetter, Mitteilungen) hängen über den Stapeln und haben einen eigenen
    Namensraum: Quelle `hpWindowSource`, geöffnet wird mit `WindowNav.show(_:from:)`; ohne `from` kommen sie von unten.
  - Zahlen zählen mit `hpCounting`, Symbole blenden mit `hpSymbolFade`; beides ruht bei „Bewegung reduzieren“.
  - Weitere Bausteine in `Motion.swift`, alle ruhig bei „Bewegung reduzieren“: `hpStateFade` (Farbe eines Zustands wechselt
    weich), `hpRowsMove` (Zeilen oder Karten kommen, gehen, tauschen: der Rest rückt nach), `hpArrives` (Inhalt blendet über
    den Platzhalter), `hpGrowsInView` und `hpDrawsAcross` (Balken und Linien erst, wenn man sie sieht, je einmal),
    `HPMotion.swap` (ein Text ersetzt einen anderen: erst geht der alte, dann kommt der neue, nie beide übereinander).
    Kein nacktes `withAnimation` für Bewegung: `HPMotion.run` beachtet die Einstellung.
  - Ziehen zum Aktualisieren (`hpRefreshable`) auf Übersicht und Räume. Die Raumseite hat es nicht: Ziehen nach unten
    schließt dort die herangezoomte Seite (iOS-Geste, gewinnt gegen `.refreshable`). `hpRefreshable` steht deshalb an der
    Seite selbst, nicht am Stapel, sonst erbt die Raumseite es.
  - Menü bei langem Druck nur über `entityMenu` und `roomMenu` (`Shell/EntityMenu.swift`), Einträge und Reihenfolge aus
    `ContextAction` im Kit (Prüffälle aus dem Web). Favoriten bietet es nur an, wer sie im Web ändern darf, und nur bei
    Geräten der Übersicht und Szenen. „Ausblenden“ aus dem Web fehlt noch.
  - Zeiger: jede eigene Tippfläche hat `hpPointer` (bei `HPPressButtonStyle` über `pointer:`).
  - Kürzel in `PageCommands`: ⌘1 bis ⌘9 für die sichtbaren Seiten in der Reihenfolge des Benutzers, ⌘R, ⌘,. Esc und ⌘.
    schließen über den ×-Knopf von `HPDetailHeader` (im Simulator kam nur ⌘. an, Esc ist ungeprüft).
- Geschmack (Paket 5 des Apple-Abgleichs):
  - Tab-Leiste, Seitenleiste, „Mehr“ und alle Menüs nehmen SF Symbols (`NavPage.symbol`, `ContextAction.symbol`), in der
    Umriss-Form: iOS füllt sie in der Tab-Leiste des iPhone selbst. Geräte, Räume, Szenen und Karten behalten die
    Web-Symbole (`HPIcon`). Ein falscher SF-Name zeichnet nichts und meldet nichts: neue Namen am Bild prüfen.
  - Kopf der Übersicht (Jannick, 26.12.2026, Entwurf „Mit Tageslicht“): Wochentag und Datum, „Guten Morgen, <Vorname>“
    (`DayPart`, `Greeting`), Wetterzeile, darüber ein stehender Farbton nach der Tageszeit (`DayPart.sky`, hinter der Seite
    im `containerBackground`). Der Name des Zuhauses (`HomeName`) steht erst beim Scrollen klein in der Leiste. Die Köpfe der
    Karten sind dort größer, ohne Symbol und selbst antippbar (`hpPlainHeads`), ein Symbol bleibt nur als Zustand (rot).
    Die Chips haben zwei Zeilen (`HPSummaryChip`); „Klima“ gibt es nur in der App, er lässt sich nicht verschieben oder
    ausblenden, weil die gemeinsame Einstellung `homeChips` ihn nicht kennt.
  - Anmeldung (`SignInView`, seit F158 geführt, Jannick 31.12.2026: „ganz einfach“, auch für ältere Leute): eine Sache pro
    Seite, ein oranger Hauptknopf immer an derselben Stelle. Willkommen mit dem gewählten Zuhause, dann was iOS und Home
    Assistant gleich fragen; Adresse, Token und Demo hinter „Ich möchte zu einem anderen Zuhause“. Den Himmel der Übersicht
    haben nur die erste und die letzte Seite.
  - Das Demo-Haus spricht die Sprache der App: `DemoHome.localized` tauscht nur Namen (`packages/core/locales/demo`,
    Schlüssel = englischer Name im Web-Demo) und gibt dem Zuhause einen Namen; Ids und Zustände bleiben, das Web-Demo und die
    Prüffälle bleiben englisch. Zustandswörter liefert `DemoHA` wie ein echtes Home Assistant über
    `frontend/get_translations`. Zeigt eine neue Seite weitere Namen, `shownNames` in `DemoHomeTests` erweitern, der
    Test nennt dann die fehlenden. Ein Name mit Raumnamen beginnt mit ihm („Schlafzimmer Deckenlicht“).
  - Namen und Überschriften brechen nur zwischen Wörtern (`HPWordText`, wie Apple Home): passt das längste Wort nicht
    in die Breite, wird der Text auf 90 bzw. 80 % gesetzt statt im Wort getrennt; `Text` allein bricht an beliebiger
    Stelle. Gilt für Kachel-, Szenen- und Raumnamen (`TileName`, `HPSceneTile`, `HPRoomCard`, `HPRoomHead`) und die
    Kartenköpfe (`HPCardHead`, Energie-Seite), die bei Bedienhilfe-Schrift den Link bzw. Zeitraum unter den Titel
    stellen. Im Gerätefenster geht es bei Bedienhilfe-Schrift bis 50 % (`smallest`). `Hyphenation` im Kit ist seitdem ungenutzt.
  - Schriftgrößen nie fest (`.font(.system(size:))`): Textstile (`hpText`, in verbundenen `Text` `Font.hp(_:)`),
    Symbole wachsen mit bis zu einer Obergrenze (Jannick, 29.12.2026; Zahlen in `SymbolGrowth` im Kit, bei normaler Schrift
    ändert sich nichts). `HPIcon` macht das selbst; Kreis, Kachel oder Spalte um ein Symbol nehmen `hpSymbolFrame` statt
    `frame`, ein SF Symbol mit eigener Größe `hpSymbolFont`, Gezeichnetes im Kreis `hpSymbolPart`. Leisten, Knöpfe über
    einem Video, Kartenecken, Widgets und Zeichnungen behalten ihre Größe (`hpSymbolsFixed`), wie es auch iOS hält.
  - Blätter mit Speichern: × links (`role: .close`), Titel in der Mitte, ✓ rechts (`SheetConfirmButton`, nicht `role: .confirm`: dessen Haken ist im Dunkeln blass) in einer
    `NavigationStack`-Leiste (Heizplan, Batterie). Rot (`.destructive`) nur für Löschen, Verwerfen und Ausschalten mit
    Folgen, nicht für eine Moduswahl.
  - iPad: auf der Raumseite reicht jede Kachelreihe von Rand zu Rand (`RoomGrid` im Kit, `RoomGridLayout`, GLAS-DESIGN §5.4);
    Einstellungen und Assistent bleiben in Lesebreite (700 pt, `PageScroll(readableWidth:)`).
- iPad: im Hochformat stehen die Seiten selbst in der Leiste oben (Übersicht, Räume, …), im Querformat die Seitenleiste
  mit den Gruppen „Zuhause“, „Bereiche“, „System“ (`AppShell`, Hoch-/Querformat über `onGeometryChange`).
- Dienstaufrufe nur über `HomeSession.call`/`send`: ein Fehler erscheint so als Meldung (`hpFeedback()`), nie nur im Log.
  Ein Sheet trägt `hpFeedback()` selbst, weil es sein Fenster verdeckt.
- Favoriten speichert `HomeSession.updateUser` dort, wo das Web sie hält (Sprache, Akzent und Glas kann das Kit auch
  schreiben, die App tut es nicht mehr: Akzent nur lesen, der Regler steht nur im Web):
  mit Verwaltung in `hapulse:user-settings`, sonst im Snapshot `hapulse:settings`. Unbekannte Felder bleiben erhalten;
  geschrieben wird erst, wenn alle drei Dokumente gelesen sind. `hapulse:global` liest die App nur.
- Seiten, ihre Reihenfolge und „Mehr“ kommen aus `Navigation.layout` (Einstellungen `navOrder`, `hiddenNav`).
- Glas folgt nur iOS: `ShellRoot` setzt `glasStrength` aus „Transparenz reduzieren“ und „Kontrast erhöhen“ des Systems
  (`GlasStrength.effective`); Glas-Stärke und „Transparenz“ aus der Web-Verwaltung gelten in der App nicht. Eigene
  Glasflächen gehen über `hpGlass`, Fenster über `hpSheetSurface()`; Tab-Leiste, Seitenleiste und System-Knöpfe zeichnet
  iOS selbst.
- Der Fuß von „Mehr“ zeigt „Version <App-Version> · F<n>“: `F<n>` ist der Web-Stand (Fork-Eintrag), gegen den die App
  zuletzt abgeglichen wurde. Er steht als `HP_WEB_FORK` in `project.yml` und wird **mit jedem Abgleich** von Hand
  hochgesetzt (nicht erzeugt: er soll sagen, wie weit die App ist, nicht wie weit das Web ist).
- Texte, die es nur in der App gibt, stehen trotzdem in `packages/core/locales` (Beispiel `onboarding.tokenHintApp`).
- Gebaut und getestet wird mit dem neuesten Xcode und iOS (27); die App läuft nur auf iOS 27.
- Keine Zugangsdaten im Repo (Tokens landen später im Schlüsselbund).
- Neue Logik zuerst im Web/Core prüfbar machen, dann in Swift mit Prüffällen nachbauen.
- Nur Glas; Werte aus den Glas-Tokens, keine Farbwerte in Views.

UI-Tests warten vor einem Bild oder Tipp nicht fest (`sleep`), sondern bis der Bildschirm ruht (`settle()`: zwei gleiche Bildschirmfotos im Viertelsekundenabstand hintereinander, höchstens 3 s). Ein festes `sleep` nur, wo geprüft wird, dass nach einer Zeit etwas noch da ist.
