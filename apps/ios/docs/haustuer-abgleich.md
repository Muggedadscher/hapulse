# Haustür: Abgleich mit Entwurf 3 und Web

Stand: Entwurf 3, App-Teil (Jannick, 23.12.2026: „passt“), Web `main` 1a1120c (F107). Maßgeblich für den Vergleich mit
dem Web ist [`docs/GLEICHSTAND.md`](../../../docs/GLEICHSTAND.md). Fingerabdrücke, Gäste und der Türkontakt gibt es zuerst
hier, das Web zieht nach.

| Teil | In der App |
|---|---|
| „Sicherheit“ | eigene Karte direkt unter dem Überblick: Zustand, wer zuletzt, „Öffnen“; Tipp auf die Zeile öffnet die Seite |
| Kopf | Verriegelt, Summer läuft, Tür offen, Nicht erreichbar; darunter Tür, Fingersensor (Bereit oder Gesperrt) und Summer; „Sperre aufheben“ bei einer Sperre |
| Bild | Standbild der Klingelkamera, „Live ansehen“ spielt an derselben Stelle, mit Ton-Knopf |
| Öffnen | Rückfrage im Blatt, danach Face ID; Ring um das Schloss, solange der Summer läuft (mit Türkontakt bis zum Aufgehen) |
| Aktivität | fünf Zeilen, „Alle“ mit Filter; Klingeln mit Bild von der Tür |
| Fingerabdrücke | je Person aus Home Assistant; Bewohner ändern die eigenen, das Wandtablet und Admins alle |
| Anlernen | Finger wählen, auflegen, anheben, noch einmal auflegen; Kreis füllt sich, bei einem Fehler „Nochmal versuchen“ |
| Finger | Name, angelernt am, zuletzt benutzt (aus der Aktivität, also höchstens 10 Tage zurück; reicht sie nicht so weit oder wurde ein Finger umbenannt, fehlt die Zeile), löschen |
| Gäste | Name, Ablaufdatum oder ohne Ende, verlängern, löschen |
| Licht, Technik | Regler; Technik als Fenster nur für Admins, dort auch der Türkontakt und „Neu starten“ mit Rückfrage |

Feinheiten: ablaufender Ring beim Summer, sich füllender Kreis beim Anlernen, Haptik beim Öffnen und bei jedem Schritt,
Fenster wachsen aus ihrer Zeile. Bei „Bewegung reduzieren“ bleibt es ruhig.

Abweichungen vom Entwurf, mit Grund:

- Das Ende eines Gastes ist eine Datumszeile und ein Schalter „Ohne Ende“ im Fenster des Gastes.
- Den Türkontakt wählt ein Admin in „Technik“. Die App rät ihn nicht, sonst stünde vielleicht der falsche Kontakt für „Tür offen“.
- Anheben und wieder auflegen teilen sich einen Text („Anheben und wieder auflegen“), der Kreis zeigt den Fortschritt.
- Auf dem iPad stehen die Fenster und Rückfragen so hoch wie ihr Inhalt in der Mitte (`hpWindowHeight`); auf dem iPhone unten.
- Belegte Fächer ohne Namen im Sensor zeigt die App nicht an.

Beim Öffnen und Anlernen (unabhängig geprüft am 23.12.2026, Funde behoben):

- Geöffnet wird nur ein Schloss, das gerade „verriegelt“ meldet. Läuft der Summer schon, geht kein zweiter Aufruf hinaus; ist
  der Controller nicht erreichbar, sagt die App das und schickt auch später nichts nach.
- Schließt das Fenster beim Anlernen, bricht die App auch am Sensor ab, nach einem Verbindungsabbruch sobald sie wieder
  verbunden ist. Wer das iPhone sperrt und zur Tür geht, kann weiter anlernen; danach liest die App aus der Liste des
  Controllers, ob der Finger gespeichert ist.
- Wird die App während des Anlernens ganz beendet, wartet der Sensor noch höchstens 60 Sekunden (Grenze der Firmware).

Ungeprüft: Alles lief nur im Demo-Haus. Der Controller ist noch nicht bespielt, der Türkontakt nicht gekauft und die
Klingelkamera nicht in Home Assistant. Öffnen, Anlernen, Löschen, Sperre und die Aktivität müssen an der echten Tür
geprüft werden.
