# Web-Nachtrag: was im Web seit dem Start der App dazugekommen ist

> **Maßgeblich ist jetzt [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md)** (22.12.2026): eine Zeile je Funktion, Web und App. Diese Datei bleibt als Verlauf stehen.

Stand: 21.12.2026, Web `main` 2c839bc (Fork-Stände F78 bis F91), App nach Nachhol-Schritt 6 und Energie-Karte.
Die App ist am 19.11.2026 gestartet (F77). Hier steht nur, was **seitdem** im Web dazukam. Was schon vorher im Web war
und der App noch fehlt (Pool-, NVR-, Geräte- und Energie-Seite, Darstellungs-Einstellungen, Klima-/Rollladen-Karten …),
kommt mit den Etappen aus dem Plan und steht hier nicht.

Aufwand: S = ein PR von wenigen Stunden, M = ein PR von einem Tag, L = mehrere PRs.
„Ungeprüft“ heißt: nur aus Changelog und Code des Webs abgeleitet, nicht in der App ausprobiert.

| Fork | Im Web | In der App | Aufwand, Abhängigkeit |
|---|---|---|---|
| F89, F91 | **Türklingel**: Klingel-Fenster wie ein Anruf mit Bild, Gong, Schnellantworten, Öffnen (Schloss, mit Rückfrage), verpasste Klingeln unter „Hinweise“, Liste der letzten Klingeln mit Bildern, Einstellungen → Klingel; Wand-Display hält den Bildschirm an | fehlt | **L.** Im Vordergrund machbar über die Verbindung zu Home Assistant (Ereignisse, Kamera-Standbild). Neue Schreibzugriffe (Schloss öffnen, Schnellantwort): vorher unabhängig prüfen. **Klingeln bei geschlossener App** (Mitteilung, Anruf-Bildschirm mit CallKit) braucht Push und damit ein **Apple-Entwicklerkonto**: zurückgestellt. Bilder und Aufnahmen hängen an Sentinel (NVR-Etappe) |
| F87 | **Verlauf der Batterie** im Fenster „Details“: Ladezustand 24 h / 7 Tage, wann geladen, entladen, geruht | vorhanden (PR 215, nur lesend); seit der Energie-Seite öffnet es wie im Web „Details“ der Batterie-Karte dort | – |
| F80 | **Akku: Uhrzeit mit Tag** („reicht bis morgen ca. 8:00 Uhr“) | vorhanden (PR 215, im Batterie-Fenster und auf der Batterie-Karte der Energie-Seite) | – |
| F84, F86 | **Seite „Assistent“**: Fragen zum Haus, Antworten live; Änderungen nur als Vorschlag mit „Freigeben“ | vorhanden (PR 218) | **L.** Der Dienst läuft unter `/assistant/api/` auf dem HAPulse-Server, nicht bei Home Assistant. Die Adresse notiert der Browser eines Admins in den Admin-Einstellungen (`hapulseUrl`, nur mit globaler Verwaltung), in der App lässt sie sich überschreiben. Erreichbarkeit von außen ungeprüft. „Freigeben“ löst Änderungen aus: unabhängig geprüft |
| F78, F79 | **Pool**: Karten „Filterzeit“ und „Sonne & Akku“, Grund der Automatik | fehlt mit der Pool-Seite | **L**, mit der Pool-Etappe; Ziel und „Fertig bis“ sind Schreibzugriffe |
| F82, F83 | **Kameras**: Standbilder ohne Flackern, Ereignisse starten am Anfang | fehlt mit der NVR-Seite | mit der NVR-Etappe (der Sentinel-Client ist da); in der App gleich so bauen |
| F85 | **Zustände in der eigenen Sprache**, auch solange die Wörter von Home Assistant laden; Licht „16 %“ | vorhanden: F85 kam aus dem App-PR 179, die App hat eigene Wörter für Alarm, Schloss und Rollladen (`entityState.*`) | – |
| F81 | **Übersicht ohne Leerraum**, leere Bereiche ausgeblendet | vorhanden (Karten so hoch wie ihr Inhalt, leere Bereiche weg) | – |
| F88 | **Nur noch Glas** | vorhanden (die App kannte nie Klassisch) | – |
| F90, F91 | Wandtablet: flüssiger, Fully Kiosk wecken | betrifft nur das Web | – |

Vorschlag für die Reihenfolge (nach Nutzen, alles ohne Apple-Entwicklerkonto):

1. **Türklingel im Vordergrund**: Klingel-Fenster, Gong, verpasste Klingeln unter „Hinweise“, Liste (Teil 1, PR 214).
   Öffnen und Schnellantwort mit eigener Prüfung (Teil 2, PR 216).
2. **Batterie-Fenster mit Verlauf** (F87 und F80): erledigt (PR 215); mit der Energie-Seite (Teil 1) öffnet es von dort.
3. **Assistent**: erledigt (PR 217 im Web für die Adresse, PR 218 in der App).

Pool und Kameras kommen mit ihren Etappen. Klingeln bei geschlossener App erst mit Apple-Entwicklerkonto.
