# Türklingel: Abgleich Web und App

Stand: Klingel Teil 1, Web-Stand `main` 2c839bc. Quelle im Web: `packages/core/src/doorbell.ts`, `hints.ts`
(`doorbell-missed`), `apps/dashboard/src/doorbell/*`. Grundsatz: Funktionen wie im Web, Form nach iOS.

| Im Web | In der App (Teil 1) |
|---|---|
| Klingeln finden (`findDoorbells`: Reolink-Besucher, `event`/`button`, Kamera, Schnellantwort) | gleich, `Doorbell.find`, Prüffälle aus dem Web (`doorbell.json`) |
| Klingeln erkennen (`ringAt`, frisch 60 s, Doppel unter 20 s zusammen) | gleich, `Doorbell.ringAt` / `merge` |
| Admin schaltet Klingeln ab, wählt Schloss (`customization.doorbells`) | wird gelesen (`Doorbell.resolve`), Einstellen nur im Web |
| Fenster beim Klingeln über allem: Name, „Es klingelt · 10:08“, „3-mal geklingelt“, Bild alle 2 s, Schließen | gleich, als Blatt über allem, was gerade offen ist; ohne Sentinel eine Glocke statt Bild |
| Fenster schließt 120 s nach dem letzten Klingeln oder Tippen; ohne Tippen bleibt es verpasst | gleich |
| Gong (Ding-Dong E5/C5) | gleich nachgebaut (`DoorbellChime`); stumm, wenn das iPhone auf lautlos steht |
| „Gesehen bis“ nur auf diesem Gerät, frische Installation startet jetzt | gleich (`UserDefaults`, `hp.doorbell.seenAt`) |
| Hinweis „Es hat 2-mal geklingelt“ mit Name und „Zuletzt …“ | gleich; links eine Glocke statt des Bildes |
| Liste „Es hat geklingelt“: letzte 10 Tage, nach Tagen, Bild 2 s nach dem Klingeln, „verpasst“ | gleich; ein Tipp öffnet noch keine Aufnahme |

Noch nicht in der App:

- **Öffnen** (Schloss) und **Antworten** (Schnellantwort): neue Schreibzugriffe, kommen in Teil 2 mit eigener Prüfung.
- **Live ansehen**, „Zur Kamera“, Aufnahme aus der Liste öffnen: mit der NVR-Seite.
- **Ton an/aus, Lautstärke, Wandtablet**: kommt nach PR 211 (dort ändern sich diese Einstellungen im Web).
- **Probeklingeln** in den Einstellungen und die Klingel-Einstellungen selbst.
- **Klingeln bei geschlossener App**: braucht Push und damit ein Apple-Entwicklerkonto. Bis dahin klingelt es nur, solange
  die App offen ist.
- Bild der letzten Klingel im Hinweis.

Bekannte Lücke: Schließt sich das Blatt darunter (z. B. weil eine Tastenkombination die Seite wechselt), geht das
Klingel-Fenster mit; das Klingeln bleibt dann verpasst und kommt beim nächsten Klingeln derselben Tür wieder.

Ungeprüft: mit einer echten Klingel und mit Sentinel lief das noch nicht, nur im Demo-Haus (`-hp-doorbell on|ring`). Das
Web hat im Demo-Haus keine Klingel; die App nur mit dieser Startoption.
