# Sicherheit: Abgleich Web und App

Stand: Sicherheit Teil 1, Web-Stand `main` c0dd78f. Quelle im Web: `apps/dashboard/src/pages/Security.tsx`,
`components/glas/tafel/SecurityTafel.tsx`, `components/security/*`, `components/garage/GarageSectionCard.tsx`,
`styles/glas/security.css`. Grundsatz: Funktionen wie im Web, Form nach iOS.

| Im Web | In der App |
|---|---|
| Karten in der Reihenfolge `securitySectionOrder` (Garage nach den Schlössern, wenn nicht gespeichert), ausgeblendete und auf dem Telefon ausgeblendete weg, feste Breiten | gleich (`SecurityPage.sections`, `span`), im Raster der Übersicht; schmale Karten füllen die Lücke neben den breiten |
| Leere Seite „Keine Sicherheitsgeräte“ ohne Geräte und ohne Sentinel | gleich |
| Tafel: Alarm mit Name und Zustand, Personen als Gesichter mit „… ist zu Hause“, Schlösser, Garagentore, Türen, Fenster, Bewegung, Kameras in Worten | gleich, Prüffälle aus dem gerenderten Web (`securityTafel.json`, 300 Häuser); Fotos der Personen wie im Web |
| Kameras von Home Assistant (nur ohne Sentinel): Standbild alle 10 s, „Bewegung“ bei Bewegung im Raum, Tipp öffnet das Detail | gleich; das letzte Bild bleibt bis zum nächsten stehen |
| Personen: zu Hause zuerst, Zone, wie lange her | gleich, Zeilen des Personen-Fensters |
| Schlösser: „x von y verriegelt“, „Alle verriegeln“, Zeilen mit Verriegeln/Entriegeln | gleich; Zeilen des Schlösser-Fensters (Glas teilt sie seit Etappe 5); **dazu Face ID vor dem Entriegeln**. „Alle entriegeln“ fällt in Web und App weg (Jannick 22.12.2026: ein Türöffner sieht aus wie ein Schloss) |
| Garagentore: „x von y geschlossen“, „Alle schließen“, „Alle öffnen“ (fragt), nur Tore, die gerade können | gleich; Zeilen des Garagen-Fensters; **dazu Face ID vor dem Öffnen** |
| Türen, Fenster, Bewegung: Anzahl offen bzw. erkannt, offene zuerst, Raum, Zustand, wie lange her | gleich |
| Alarmanlage: Zustand, Modi, die das Gerät kann (`supported_features`), gesperrt während Scharfschalten/Eingangsverzögerung außer „Unscharf“ | gleich (`Alarm.actions`, `isDisabled`), Prüffälle aus `alarmLogic`. Anders seit 24.12.2026 (Entwurf von Jannick freigegeben): eine Liste mit Symbol und Häkchen statt Knöpfen in zwei Spalten; der Zustand steht nur in der Tafel, in der Überschrift erst, wenn keine Zeile ihn sagt |
| Ohne `code_format` sofort senden, mit Code das Tastenfeld (8 Ziffern, falscher Code → wackeln, von vorn) | gleich, als Blatt, das sich nicht wegziehen lässt; kein Face ID (der Code ist die Prüfung). Anders: ohne Antwort (Zeitüberschreitung, Verbindung weg) schließt das Feld statt „falscher Code“ zu zeigen, und ein Modus, den die Anlage inzwischen nicht mehr nehmen kann, wird nicht gesendet |
| Ausgelöster Alarm: roter Ring um die Karte | anders: „Ausgelöst“ rot in Tafel und Überschrift, „Unscharf“ ist die eine auffällige Zeile (auch beim Scharfschalten und in der Eingangsverzögerung) |
| Sentinel-Kameras und Ereignisse (`NvrSecuritySection`) | gleich; auf dem iPhone zwei Kameras nebeneinander; beim Bearbeiten ist die Karte abgeschaltet wie die anderen |
| Bearbeiten (Reihenfolge, Ausblenden); Größen sind fest (F148) | gleich, dazu Karten ziehen; Schlösser, Tore und Alarm sind dabei abgeschaltet |
| Kamera-Reihenfolge (`entityOrder['__security:cameras']`) | wird gelesen, Ändern nur im Web |

Face ID (Jannick, 22.12.2026): vor dem Entriegeln oder Öffnen eines Schlosses, dem Öffnen eines Garagentors und der
Haustür über die Klingel, nach der Rückfrage. Ein Gerät ohne Code hat nichts zum Fragen; dann bleibt die Rückfrage
allein wie im Web. Die Simulator-Laufzeit iOS 27.2 hat einen Code; die UI-Tests melden darum Face ID an und
zeigen ein passendes Gesicht (`faceID(enrolled:)`, `withMatchingFace`).
