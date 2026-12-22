# Türklingel: Abgleich Web und App

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Stand: Klingel Teil 2, Web-Stand `main` b162566. Quelle im Web: `packages/core/src/doorbell.ts`, `hints.ts`
(`doorbell-missed`), `apps/dashboard/src/doorbell/*`. Grundsatz: Funktionen wie im Web, Form nach iOS.

| Im Web | In der App |
|---|---|
| Klingeln finden (`findDoorbells`: Reolink-Besucher, `event`/`button`, Kamera, Schnellantwort) | gleich, `Doorbell.find`, Prüffälle aus dem Web (`doorbell.json`) |
| Klingeln erkennen (`ringAt`, frisch 60 s, Doppel unter 20 s zusammen) | gleich, `Doorbell.ringAt` / `merge` |
| Admin schaltet Klingeln ab, wählt Schloss (`customization.doorbells`) | wird gelesen (`Doorbell.resolve`), Einstellen nur im Web |
| Fenster beim Klingeln über allem: Name, „Es klingelt · 10:08“, „3-mal geklingelt“, Bild alle 2 s, Schließen | gleich, als Blatt über allem, was gerade offen ist; ohne Sentinel eine Glocke statt Bild |
| Fenster schließt 120 s nach dem letzten Klingeln oder Tippen; ohne Tippen bleibt es verpasst | gleich |
| Gong (Ding-Dong E5/C5) | gleich nachgebaut (`DoorbellChime`); stumm, wenn das iPhone auf lautlos steht; spielt nur, wenn „Gong auf anderen Geräten“ an ist (`otherSound`, PR 234); Wand-Display-Lautstärke folgt mit dem Wand-Display-Modus |
| „Gesehen bis“ nur auf diesem Gerät, frische Installation startet jetzt | gleich (`UserDefaults`, `hp.doorbell.seenAt`) |
| Hinweis „Es hat 2-mal geklingelt“ mit Name und „Zuletzt …“ | gleich; links eine Glocke statt des Bildes |
| Liste „Es hat geklingelt“: letzte 10 Tage, nach Tagen, Bild 2 s nach dem Klingeln, „verpasst“ | gleich; ein Tipp öffnet noch keine Aufnahme |
| **Antworten**: Liste der Schnellantworten der Klingel (ohne „off“), ein Tipp spielt sie ab (`select.select_option`), darunter „Abgespielt: …“, in der Liste ein Haken | gleich; die Liste ist ein halbes Blatt über dem Klingel-Fenster. Lehnt Home Assistant ab, kommt der übliche Fehlerhinweis und kein „Abgespielt“ (Teil 2) |
| **Öffnen** mit dem Schloss, das der Admin der Klingel gegeben hat: fragt immer „Haustür öffnen?“, auch ohne Code; `lock.open`, wenn das Schloss die Tür selbst öffnet (Merkmal OPEN), sonst `lock.unlock` | gleich, über dieselbe Rückfrage wie die Schlösser sonst (mit Code-Feld, falsche Eingabe fragt neu) (Teil 2) |
| Knopf danach „Geöffnet“, bis das Schloss „locked“ verlassen hat und zurück ist, oder 15 s ohne dass es „locked“ verlässt; „Bewegt sich …“ während es sich bewegt; „Nicht bereit“ ohne erreichbares Schloss | gleich (Teil 2) |

Noch nicht in der App:

- **Live ansehen**, „Zur Kamera“, Aufnahme aus der Liste öffnen: mit der NVR-Seite.
- **Ton an/aus, Lautstärke, Wandtablet**: kommt nach PR 211 (dort ändern sich diese Einstellungen im Web).
- **Probeklingeln** in den Einstellungen und die Klingel-Einstellungen selbst.
- **Klingeln bei geschlossener App**: braucht Push und damit ein Apple-Entwicklerkonto. Bis dahin klingelt es nur, solange
  die App offen ist.
- Bild der letzten Klingel im Hinweis.

Bekannte Lücke: Schließt sich das Blatt darunter (z. B. weil eine Tastenkombination die Seite wechselt), geht das
Klingel-Fenster mit; das Klingeln bleibt dann verpasst und kommt beim nächsten Klingeln derselben Tür wieder.

Ungeprüft: mit einer echten Klingel, einem echten Schloss und mit Sentinel lief das noch nicht, nur im Demo-Haus
(`-hp-doorbell on|ring`: Klingel mit zwei Schnellantworten, der Admin hat ihr die Haustür gegeben). Das Web hat im
Demo-Haus keine Klingel; die App nur mit dieser Startoption. Ob ein echtes Schloss mit `lock.open` nach dem Öffnen
wieder „locked“ meldet (und „Geöffnet“ so endet), hängt am Schloss; sonst endet es nach 15 s.
