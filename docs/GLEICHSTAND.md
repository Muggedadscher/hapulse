# Gleichstand: Web und App

Eine Liste für beides: was das Web kann, was die native App (`apps/ios`) davon hat und warum etwas anders ist. Web und
App sollen so gleich wie möglich bleiben (Jannick, 22.12.2026). Diese Datei ist maßgeblich; `apps/ios/docs/web-nachtrag.md`
und die `apps/ios/docs/*-abgleich.md` bleiben als Verlauf mit den Einzelheiten stehen.

**Status:** `gleich` = die App kann dasselbe (Form nach iOS), `teils` = ein Teil fehlt noch, `fehlt` = gibt es in der App
noch nicht, `nur Web` / `nur App` = mit Absicht nur dort.
**Fork:** Einträge aus `forkChangelog.ts` ab F78 (die App startete am 19.11.2026 mit F77), die diese Zeile betreffen; in einer offenen
Zeile (`teils`, `fehlt`) nur die, von denen der App noch etwas fehlt.
**Verglichen:** Web-Stand (F-Nummer), gegen den die App zuletzt verglichen wurde; `–` = noch nie, die App hat es nicht
oder es ist dort nicht gemeint.

Pflege, immer im selben PR:

1. **Neue oder geänderte Funktion im Web:** Eintrag in `forkChangelog.ts` mit `app: 'same' | 'later' | 'web'` und die
   Zeile hier anpassen (Status, Grund, F-Nummer).
2. **Neue Einstellung:** Eintrag in `packages/core/src/settingsApp.ts` (was die App damit macht). Fehlt er, schlägt
   schon `npm run typecheck` fehl.
3. **Funktion in der App nachgezogen:** Status und „Verglichen“ hier setzen, die betroffenen Fork-Einträge von `later`
   auf `same`, gelesene Einstellungen in `settingsApp.ts` auf `read`.
4. **Neues zuerst in der App:** Zeile mit `nur App` und dem Satz, ob das Web es bekommen soll.

`apps/dashboard/test/appParity.test.ts` prüft, dass Changelog, Einstellungen, Swift-Code und diese Liste zueinander passen.
Ob eine Funktion in der App wirklich dasselbe tut, prüft der Test nicht; das bleibt der Vergleich von Hand.

## Seiten

| Funktion | Status | Unterschied und Grund | Fork | Verglichen |
|---|---|---|---|---|
| Übersicht: Titel, Karten Hinweise, Szenen, Favoriten, Räume, Sicherheit, Müllabholung, Aktivität | gleich | seit F119 folgt das Web der App: Name des Zuhauses als Titel, Favoriten und je Raum ein Abschnitt mit Gerätekacheln, dieselben Listen. Anders: das iPad im Hochformat hat in der App drei Spalten, im Web zwei; ein zu langer Tonnenname setzt im Web den Countdown darunter, in der App wird er kleiner | F81, F101, F119 | F119 |
| Übersicht: Karten Klima, Rollläden, Hauptraum | gleich | Anders: die Räume stehen als Leiste zum Wischen in der Karte (im Web als Liste), Ring und Rollladen lassen sich ziehen, zwei runde Knöpfe − und + daneben. Das Fenster „Klima“ zeigt auch die Luftfeuchte, das Fenster „Rollläden“ ordnet nach Räumen und hat „Alle öffnen“ und „Alle schließen“. Gibt es nur in einem Raum Rollläden, zeigt die Leiste die einzelnen. Das Web soll folgen | – | F119 |
| Übersicht: Karte Energie | gleich | ohne eingerichtete Energie keine Karte (das Web zeigt den Einrichtungs-Hinweis); der Wert unter dem Finger wandert beim Ziehen mit (nur App) | F92 | F105 |
| Übersicht: Karte Kameras (Sentinel) | gleich | auf dem iPad endet die Bilderreihe am Rand der Karte | – | F97 |
| Übersicht: Chips mit Fenster | gleich | Chips stehen in der App nur auf der Übersicht. Das Alarm-Fenster zeigt alle Anlagen mit denselben Knöpfen und demselben Tastenfeld wie die Sicherheitsseite; auch der Hinweis und die Zeile „Alarm“ der Karte Sicherheit öffnen es | – | F119 |
| Übersicht: Wetter | gleich | Zeile unter dem Namen des Zuhauses, ein Tipp öffnet das Fenster. Anders: das Fenster zeigt mehr als das Web (nächster Wechsel in Worten, Stunden als Kurve, Tage als Balken, Sonnenbogen, Windrose, UV, Luftdruck, Quelle mit Uhrzeit); die Wetterquelle wählt der Admin im Menü „⋯“ des Fensters statt in den Einstellungen. Das Web soll folgen | F121 | F121 |
| Hinweise | teils | „Heizplan fehlt“ kommt mit dem Einrichten des Heizplans | – | F87 |
| Räume und Raumseite | teils | Abschnitte, Bedienung je Gerät und Temperaturquelle wie im Web und die zugeordneten Kameras; Rollläden als Karte mit kleinem Fenster und Knöpfen (F105), ohne gemeldete Stellung mit Symbol; das Einrichten des Heizplans fehlt | – | F105 |
| Gerätedetail mit Verlauf und Aktivität | gleich | Form nach iOS (Blatt, auf dem iPad Inspector, auch dort × links; im Web auf breiten Bildschirmen rechts), der Schalter steht neben dem Zustand; Stern wie im Web nur bei Einstellungen für alle; Rollläden grau wie im Web | F85, F105, F111 | F111 |
| Heizplan: Karte, Komfort/Eco, Zeiten | gleich | Ring und Uhrzeitfelder; am Ring lässt sich eine Zeit auch als Ganzes verschieben (nur App) | – | F105 |
| Heizplan einrichten (Admins) | fehlt | braucht die REST-Schnittstelle und die Blueprint-Suche in der App | – | – |
| Energie-Seite | teils | Tafel und Karten wie im Web; „Jetzt“ (3D-Haus) fehlt, im Web ist es ausgeblendet, bis es einen Netzzähler gibt | – | F92 |
| Batterie-Fenster: Verlauf, Modus, Ladegrenze, Reserve, Steuerung, Zeitplan | gleich | Zeiten mit Ring wie im Web, die Felder heißen „Laden ab“, „Entladen ab“ und „Ruhen ab“ statt „Ab“ und „Bis“; mit einer echten Batterie ungeprüft | F80, F87 | F97 |
| Assistent | gleich | Adresse des Dienstes aus den Admin-Einstellungen, in der App überschreibbar (Admins unter „Verbindungen“) | F84, F86, F93 | F93 |
| Türklingel: Fenster, Antworten, Öffnen, verpasste Klingeln, Liste | teils | ein Eintrag der Liste öffnet die Aufnahme; es fehlen Live-Bild, Bild im Hinweis und der Wand-Display-Modus | F89 | F92 |
| Türklingel: Ton und Einstellungen | teils | der Gong folgt „Gong auf anderen Geräten“; Lautstärke und Schalter für Wand-Displays wirken erst mit dem Wand-Display-Modus der App; die Seite „Klingel“ in den Einstellungen fehlt; Lautsprecher klingeln schon heute, weil Home Assistant sie ansteuert | F94, F96 | F98 |
| Sicherheit: Tafel, Alarm, Personen, Schlösser, Garagentore, Türen und Fenster | gleich | wie im Web ohne „Alle entriegeln“ (ein Türöffner sieht in Home Assistant aus wie ein normales Schloss); dazu Face ID vor dem Entriegeln und Öffnen (nur App); Alarm-Code als Blatt; Türen, Fenster und Schlösser ohne Verbindung stehen gelb als „Nicht erreichbar“ da; seit F120 folgt das Web dem Aufbau der App, auf breiten Karten zeigt der Kopf dort drei statt zwei Spalten | F98, F101, F120 | F101 |
| Sicherheit: Haustür (Türcontroller mit ESPHome) mit Öffnen, Aktivität, Licht und Technik | gleich | „Öffnen“ fragt im Blatt und danach mit Face ID; das Livebild läuft in der App an derselben Stelle, im Web auf der Kameraseite. Nur im Demo-Haus geprüft, der Controller ist noch nicht in Betrieb | F107 | F107 |
| Sicherheit: Haustür mit Türkontakt („Tür offen“, Summer bis zum Aufgehen), Fingerabdrücken und Gästen | gleich | zuerst in der App gebaut (Jannick, 23.12.2026); „Fertig“ nach dem Anlernen zeigt im Web einen grünen Ring, in der App einen gefüllten Kreis; der Türkontakt wird in „Technik“ gewählt (`doorContacts`). Das Öffnen fragt im Web ohne Face ID; die Verwaltung steht im Web auf dem iPad links unter „Licht“, in der App rechts. Nur im Demo-Haus geprüft | F122 | F122 |
| Sicherheit: Kameras und Ereignisse | gleich | Kameras auf dem iPhone zu zweit nebeneinander statt untereinander (sonst liegen Schlösser und Türen weit unten); auf der Karte „Sicherheit“ der Übersicht „2 von 4 aktiv“ statt „2 aktiv“ | – | – |
| Kameras (Sentinel): Übersicht, Kameraseite, Zeitleiste, Ereignisse | gleich | Übersicht, Livebild, Aufnahme ab einem Ereignis, Pause, ±15 s, Tempo, Ton, Zeitleiste mit Spulen, Datum, Filter, Ereignisliste, Clip, Schnappschuss, Bild-in-Bild, Vollbild, Einrichtung und Raumzuordnung sind da. Bewusst anders: Bei einem Sprung läuft das Video schnell bis zum Ziel (über eine Stunde Abstand springt es), Bild und Zeitleiste zoomen mit zwei Fingern (keine Knöpfe „+“ und „−“), „Live“ ist ein eigener Knopf, ein gehaltener Finger auf der Aufnahme spielt schneller, die Pfeiltasten springen 15 statt 10 s, Clip und Schnappschuss gehen über das Teilen-Blatt von iOS, das iPhone zeigt quer nur das Bild, die Einrichtung ist ein eigenes Fenster mit dem Testergebnis in der Zeile, die Raumzuordnung zeigt Kamerabilder, Zurück führt dorthin, wo man herkam, Zertifikate müssen gültig sein, Abmelden löscht das Sentinel-Token vom Gerät | F82, F83, F95, F97 | – |
| Pool: Seite, Zeitplan, manueller Lauf, Verwaltung, Fenster des Chips | gleich | seit F117 folgt das Web der App: Aufbau, Pumpe mit bewegtem Wasser, Kapseln, Zeitplan-Zeile, ganze Laufzeit am Ring verschieben, kein Balkenbild ohne Lauf in 14 Tagen. Nur in der App: hochzählende Zahlen und Haptik; im Web große Zeitfelder unter dem Ring. An der echten Pumpe ungeprüft (im Winter vom Netz) | F78, F79, F102, F103, F117 | F117 |
| Geräte | gleich | seit F115 folgt das Web der App: je Raum eine Liste (oder Kacheln), Geräte ohne Raum auf einer Unterseite, Symbol und Farbe nach dem Hauptteil, im Gerätefenster öffnet ein Tipp auf den Namen das Detail mit Verlauf; „Bearbeiten“ (Favorit und Ausblenden) ist im Web ein eigener Knopf im Fensterkopf, in der App steht es im Menü „⋯“; das gewählte Gerät ist im Web wie auf allen Seiten in der Akzentfarbe getönt, in der App grau | F115 | F115 |
| Szenen: Tafel, Räume, letzte Aktivität, Auslösen | gleich | seit F110 folgt das Web der App: gleiche Kacheln („Aktiv“, Zahl der Geräte, Name ohne Raum), die Überschrift öffnet den Raum, ein Tipp auf die Aktivität die Details, nicht erreichbare Szenen lassen sich nicht auslösen, nach einer Woche steht das Datum, die Tafel geht ohne eigene Einstellung über die ganze Breite; im Web sind die Zahlen der Tafel wie auf allen Seiten 28 px groß (App 22) | F108, F110 | F110 |
| Automationen | gleich | seit F114 folgt das Web der App: die Läufe von heute je Stunde, der Auslöser in Worten, ein Fenster je Automation, alle Läufe des Tages, Suche und ein Filter-Menü im Seitenkopf, Uhrzeit statt „vor 5 Min.“; eine nicht geladene Automation heißt „Nicht verfügbar“ statt deaktiviert; ohne eigene Einstellung geht die Tafel über die ganze Breite, jede andere Karte ist eine Spalte breit; „Alle“ im Fenster klappt im Web die Liste auf, in der App öffnet es eine Seite | F106, F114 | F114 |
| Musik | gleich | seit F118 folgt das Web der App: Kopf in den Farben des Covers, jeder Lautsprecher einmal (auch wenn Home Assistant ihn über Sonos und Music Assistant kennt), Zonen mit gemeinsamer Lautstärke, nicht erreichbare in einer eigenen Zeile, die nächsten Titel mit der ganzen Warteschlange dahinter (ohne direkte Verbindung ab Home Assistant 2026.12), „Wo soll es spielen?“ zum Zusammenspielen und Umziehen, Regale statt Umschalter, Suche in allen Arten zugleich, eine Unterseite je Art. Titel ziehen und entfernen geht in der App ohne Einrichten, wenn Music Assistant als App (Add-on) in Home Assistant ab 2026.11 läuft: Home Assistant meldet den Benutzer dort selbst an (das Web braucht dafür noch Adresse und Token und folgt); in beiden nur bei Titeln, die der Lautsprecher noch nicht festhält. Nur im Web: „⋯“ an den Kacheln und × in der Warteschlange unter dem Mauszeiger, sonst wie in der App langer Druck und Wischen. Nur in der App: großes Bild beim langen Druck und Haptik. An echten Lautsprechern ungeprüft | F118 | F118 |
| System: Tafel, Aktivität, Systemmonitor, Batterien, nicht Verfügbares | gleich | seit F112 folgt das Web der App: Batterien und Aktivität gekürzt, alles auf Unterseiten, Liste der ausgefallenen Geräte, je Batterie ein halbes Jahr, Namen nach dem Gerät, CPU, RAM und Speicher nur im Kopf, jede Karte ohne eigene Einstellung eine Spalte breit; eine neue Änderung leuchtet in der Liste kurz auf, in der App schiebt sie sich zusätzlich von oben ein | F109, F112 | F112 |

## Bearbeiten und Einstellungen

| Funktion | Status | Unterschied und Grund | Fork | Verglichen |
|---|---|---|---|---|
| Seiten Energie, System, Sicherheit, Szenen, Automationen und Musik bearbeiten | gleich | L zeigt in der App mehr Inhalt (Diagramm doppelt so hoch, doppelt so viele Zeilen), im Web ist die Karte mindestens 470 px hoch; eine Karte, die schon alles zeigt, sieht in L aus wie in M. Das Fenster „⋯“ (Spalten 1–4, Höhe begrenzen) ist auf dem iPad eine Blase am Knopf mit dem Raster in klein; „Auf Telefonen zeigen“ steht dort statt in der Leiste. Auf dem iPhone und mit den größten Schriften gilt keine Höhengrenze (im Web auch auf dem Telefon). Hinweise und Räume haben das Fenster nur im Web. Karten lassen sich zusätzlich ziehen; Musik wie im Web nur mit Ausblenden | – | F119 |
| Übersicht bearbeiten: Karten ordnen, S/M/L, ausblenden | gleich | wie auf den übrigen Seiten; Karten ohne Inhalt sieht man dabei mit einem Satz. Auf dem iPhone steht „Bearbeiten“ wie im Web im Avatar-Menü, sonst bliebe kein Platz für den Namen des Hauses. Die Karte „Geräte“ heißt in der App „Favoriten“. Chips brechen dabei um, statt zu scrollen, das Auge sitzt im Chip; der letzte sichtbare lässt sich nicht ausblenden. „Szenen“, „Klima“ und „Rollläden“ zeigen in L alles auf einmal statt zum Wischen | – | F119 |
| Raumseite bearbeiten | gleich | Abschnitte ordnen (Pfeile), auf dem iPad halb oder ganz breit („Halb“/„Ganz“ statt der zwei Striche im Web), Geräte ziehen und ausblenden, Quelle der Raumtemperatur; auf dem iPhone steht „Bearbeiten“ im Avatar-Menü. Ohne gespeicherte Breite ist ein Abschnitt in der App so breit wie seine Kacheln, im Web über die ganze Seite. Der Stern für Favoriten bleibt im Menü bei langem Druck und im Gerätefenster. Den früheren Schalter „Bearbeiten“ in den Einstellungen beachten Web und App nicht mehr | F99 | F119 |
| Seiten der Leiste ordnen und ausblenden | gleich | im Web direkt in der Seitenleiste, in der App unter Einstellungen → „Seiten“, weil iOS Leiste und Seitenleiste selbst zeichnet; dort sieht man auch, was auf dem iPhone unten steht und was unter „Mehr“ | – | F119 |
| Einstellungen: Aufbau | teils | Liste mit Tafel, Suche, Gruppen und Unterseiten wie im Web, auf dem iPad die Liste links und die Seite rechts; Seiten „Konto und Verbindung“, „Über HAPulse“, „Verbindungen“ und „Seiten“ (beide nur Admins, nur App) und „Assistent“ (nur App, für alle, die keine Admins sind). Es fehlen die Seiten „Räume“, „Geräte“, „Klingel“, „Einstellungen für alle“, „Name und Symbol“, „App-Symbol“, „Dieses Gerät“ (folgen mit ihren Funktionen) und in der Tafel „Neuerungen“ (siehe „Was ist neu“). Hell und Dunkel, Sprache und Transparenz regelt iOS, „Sicherung“ gibt es nur im Web | F99 | F99 |
| Einstellungen: Liste bleibt neben der Seite stehen | nur Web | Fehler der geteilten Ansicht im Web; in der App bleibt die Liste auf dem iPad von Anfang an stehen | F104 | – |
| Haustür-Leiste beim Bearbeiten, Zurück von der Kamera, Zeiger über Zeitplan und Messquellen | nur Web | kleine Fehler der Webseite, in der App gibt es sie nicht | F113 | – |
| Sicherheit: Karten füllen die Lücke neben Tafel und Alarm | nur Web | Fehler der Webseite bei drei Spalten; die App hält auf breiten iPads die Reihenfolge ein und lässt den Platz frei | F123 | F123 |
| Geräte im Menü ausblenden | teils | Eintrag „Ausblenden“ bei langem Druck auf eine Kachel oder Karte, nur für Admins, gilt für alle im Haus; ein Favorit bleibt wie im Web in „Favoriten“ stehen, der Eintrag fehlt dann. Szenen: nur auf der Raumseite, weil es nur dort wirkt. Wieder einblenden im Gerätefenster; was zu keinem Gerät gehört (Szenen, Helfer, Gruppen), geht bis zur Verwaltung in der App nur im Web | – | F117 |
| Verbindung und Anmeldung | gleich | Abmelden, Status und Umfang der Daten wie im Web | – | F87 |
| Verbindungen (Admins): Zuhause, Kameras, Musik und Assistent auf einer Seite, „Für alle im Haus“ | nur App | das Web folgt; dort stehen die Zugänge noch an vier Stellen (NVR, Warteschlange, Einstellungen für alle, von selbst eingetragene Adresse). In der App: Musik verbindet sich selbst über Home Assistant, eigene Server und Adressen stehen je Teil auf einer Unterseite; „Für alle im Haus“ geht erst an, wenn dieses Gerät alle Zugänge hat (das Web prüft das nicht und kann dabei Zugänge anderer Admins verlieren) | – | – |
| Darstellung: Hell/Dunkel, Glas-Stärke, Transparenz, Sprache | nur Web | das alles regelt iOS; Hell/Dunkel wählt auch im Web jedes Gerät selbst | – | – |
| Darstellung: nur noch der Stil Glas | gleich | die App kannte „Klassisch“ nie | F88 | F91 |
| Darstellung: Name, Symbol, Akzentfarbe einstellen | nur Web | die App übernimmt die Werte, eingestellt werden sie im Web | – | – |
| Eigene Gerätenamen anzeigen | gleich | gelten in Kacheln, Fenstern, Hinweisen und Rückfragen; vergeben werden sie im Web | F100 | F100 |
| Raum- und Geräteverwaltung, Einstellungen für alle, Sicherung | fehlt | die App liest die Einstellungen des Admins, ändern geht nur im Web; nur das Teilen der Zugänge geht auch in der App („Verbindungen“) | – | – |
| Geteilte Zugänge: offenes Admin-Fenster stellt keinen alten wieder her | nur Web | Fehler im Web; die App schreibt geteilte Zugänge nur, wenn jemand sie dort speichert | F116 | – |
| Fenster „Was ist neu“ | fehlt | die App zeigt nur ihre Version und den Web-Stand; ob sie das Fenster bekommt, ist offen | – | – |

## Mit Absicht nur auf einer Seite

| Funktion | Status | Unterschied und Grund | Fork | Verglichen |
|---|---|---|---|---|
| Wandtablet: Geschwindigkeit im Browser, Fully Kiosk wecken | nur Web | betrifft nur den Browser | F90, F91 | – |
| App-Symbol für den Startbildschirm, installierbare Webseite | nur Web | die App hat ihr eigenes Symbol | – | – |
| Karten beim Bearbeiten ziehen | nur App | Bedienung von iOS 27; im Web sortieren die Pfeile | – | F97 |
| Ziehen zum Aktualisieren, Haptik, Zoom in Raum und Detail | nur App | Gesten von iOS | – | – |
| Finger über Verläufe und Balken: Wert und Zeit wandern mit | nur App | Geste von iOS; im Web zeigen die Balken den Wert beim Zeigen und Antippen, die Verläufe nicht | – | F105 |
| Ladering füllt sich, Glocke schwingt, Kamerabilder der Klingel blenden über, Tick bei fertiger Antwort des Assistenten | nur App | Feinheiten für die App; ob das Web sie bekommt, ist offen | – | F105 |
| Widgets, Kurzbefehle, Face ID, Mitteilungen | nur App | noch nicht gebaut; Sammlung und Reihenfolge in `apps/ios/docs/nativ-besser.md` | – | – |
