# Türklingel: Abgleich Web und App

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Stand: Klingel Teil 3 (24.12.2026: Live-Bild, Einstellungen, Wand-Display), Web-Stand `main` 574e11f4. Quelle im Web: `packages/core/src/doorbell.ts`, `hints.ts`
(`doorbell-missed`), `apps/dashboard/src/doorbell/*`. Grundsatz: Funktionen wie im Web, Form nach iOS.

| Im Web | In der App |
|---|---|
| Klingeln finden (`findDoorbells`: Reolink-Besucher, `event`/`button`, Kamera, Schnellantwort) | gleich, `Doorbell.find`, Prüffälle aus dem Web (`doorbell.json`) |
| Klingeln erkennen (`ringAt`, frisch 60 s, Doppel unter 20 s zusammen) | gleich, `Doorbell.ringAt` / `merge` |
| Admin schaltet Klingeln ab, wählt Schloss (`customization.doorbells`) | gleich, Einstellungen → „Klingel“ (`SettingsDoorbellPage`), nur für Admins (Teil 3) |
| Fenster beim Klingeln über allem: Name, „Es klingelt · 10:08“, „3-mal geklingelt“, Bild alle 2 s, Schließen | gleich, als Blatt über allem, was gerade offen ist; ohne Sentinel eine Glocke statt Bild |
| Fenster schließt 120 s nach dem letzten Klingeln oder Tippen; ohne Tippen bleibt es verpasst | gleich |
| Gong (Ding-Dong E5/C5) | gleich nachgebaut (`DoorbellChime`); stumm, wenn das iPhone auf lautlos steht; spielt nur, wenn „Handys und Computer“ an ist (`otherSound`). Als Wand-Display (nur iPad) gelten dessen Schalter und Lautstärke, und es klingelt auch bei stummem Gerät (Teil 3) |
| „Gesehen bis“ nur auf diesem Gerät, frische Installation startet jetzt | gleich (`UserDefaults`, `hp.doorbell.seenAt`) |
| Hinweis „Es hat 2-mal geklingelt“ mit Name und „Zuletzt …“ | gleich, mit dem Bild der letzten Klingel; ohne Kamera eine Glocke (Teil 3) |
| Liste „Es hat geklingelt“: letzte 10 Tage, nach Tagen, Bild 2 s nach dem Klingeln, „verpasst“ | gleich; ein Tipp öffnet die Aufnahme |
| **Antworten**: Liste der Schnellantworten der Klingel (ohne „off“), ein Tipp spielt sie ab (`select.select_option`), darunter „Abgespielt: …“, in der Liste ein Haken | gleich; die Liste ist ein halbes Blatt über dem Klingel-Fenster. Lehnt Home Assistant ab, kommt der übliche Fehlerhinweis und kein „Abgespielt“ (Teil 2) |
| **Öffnen** mit dem Schloss, das der Admin der Klingel gegeben hat: fragt immer „Haustür öffnen?“, auch ohne Code; `lock.open`, wenn das Schloss die Tür selbst öffnet (Merkmal OPEN), sonst `lock.unlock` | gleich, über dieselbe Rückfrage wie die Schlösser sonst (mit Code-Feld, falsche Eingabe fragt neu) (Teil 2) |
| Knopf danach „Geöffnet“, bis das Schloss „locked“ verlassen hat und zurück ist, oder 15 s ohne dass es „locked“ verlässt; „Bewegt sich …“ während es sich bewegt; „Nicht bereit“ ohne erreichbares Schloss | gleich (Teil 2) |

Seit Teil 3 (Entwurf von Jannick freigegeben am 24.12.2026):

| Im Web | In der App |
|---|---|
| **Live ansehen** im Klingelfenster mit Ton an/aus, auf Wand-Displays sofort | gleich, dieselbe Ansicht wie auf der Haustür-Seite (`LivePicture`); bis das Video läuft, bleibt das Standbild |
| „Zur Kamera“ | gleich, als runder Knopf im Bild; das Fenster schließt, die Kameraseite öffnet live |
| Einstellungen „Klingel“: gefundene Klingeln, Türschloss, Gong der Klingel mit Lautstärke und „Anhören“, Wand-Displays mit Lautstärke, Handys und Computer, Lautsprecher mit Lautstärke und Stand in Home Assistant, Probeklingeln | gleich; Türschloss im Menü von iOS, Regler von iOS. Die Lautstärke der Wand-Displays spielt beim Loslassen zur Probe auf diesem Gerät |
| Einstellungen „Dieses Gerät“: Wand-Display | nur auf dem iPad; ein kleines iPad zeigt, was der Schalter bewirkt (`DeviceMode`, bleibt auf dem Gerät) |

Den Gong auf Lautsprechern spielt Home Assistant mit derselben Automation wie im Web (`DoorbellSettingsService`, gleiche
Kennung, `Fixtures/doorbellSettings.json`), also gibt es sie nur einmal, egal wo sie eingerichtet wurde.

Noch nicht in der App:

- **Klingeln bei geschlossener App**: braucht Push und damit ein Apple-Entwicklerkonto. Bis dahin klingelt es nur, solange
  die App offen ist.

Bekannte Lücke: Schließt sich das Blatt darunter (z. B. weil eine Tastenkombination die Seite wechselt), geht das
Klingel-Fenster mit; das Klingeln bleibt dann verpasst und kommt beim nächsten Klingeln derselben Tür wieder.

Ungeprüft: mit einer echten Klingel, einem echten Schloss und mit Sentinel lief das noch nicht, nur im Demo-Haus
(`-hp-doorbell on|ring`: Klingel mit zwei Schnellantworten, Gong „Gong Flur“ und Lautsprechern, der Admin hat ihr die Haustür gegeben; Bilder mit `-hp-nvr busy`,
Wand-Display mit `-hp-wall on`). In Szenen für Bilder und Tests bleibt der Gong stumm. Das Web hat im
Demo-Haus keine Klingel; die App nur mit dieser Startoption. Ob ein echtes Schloss mit `lock.open` nach dem Öffnen
wieder „locked“ meldet (und „Geöffnet“ so endet), hängt am Schloss; sonst endet es nach 15 s.
