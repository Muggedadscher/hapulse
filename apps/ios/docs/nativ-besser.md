# Nativ besser als das Web

Was die App über das Web hinaus kann, weil sie eine iOS-App ist. Die Liste ist eine Sammlung für Jannick zum Priorisieren,
kein Plan. Die Regel „Funktionen wie im Web, Form nach iOS“ gilt weiter. Diese Liste ergänzt sie um das, was nur nativ
geht oder nativ deutlich besser geht.

Je Punkt stehen dabei:
- **Aufwand:** S = ein kleiner PR, M = ein PR mit eigener Prüfung, L = mehrere PRs. Die Werte sind geschätzt, nicht gemessen.
- **Ohne Konto?** Ob es mit dem freien Apple-Account (Personal Team) geht oder das bezahlte Apple Developer Program braucht.

## Was ein freier Account kann (Stand 22.12.2026)

Quellen:
- Apples Tabelle [Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios),
  Spalte „Apple Developer“ (kostenlos).
- [Developer account overview](https://developer.apple.com/help/account/basics/about-your-developer-account).

**Laut Tabelle frei:** App Groups, Background Modes, Keychain Sharing, HomeKit, HealthKit, Maps, Data Protection,
Wireless Accessory Configuration, Inter-App Audio.

**Laut Tabelle nur mit bezahltem Konto:** Push Notifications, Time Sensitive Notifications, Communication Notifications,
Siri, Associated Domains (Universal Links), iCloud (CloudKit, Dokumente, Key-Value), Sign in with Apple, WeatherKit,
In-App Purchase.

**Nicht in der Tabelle, also ohne eigene Fähigkeit:**
- Widgets (WidgetKit), Steuerelemente im Kontrollzentrum und App Intents.
- Live-Aktivitäten (ActivityKit). Sie brauchen nur den Info.plist-Eintrag `NSSupportsLiveActivities`.
- Face ID (LocalAuthentication).
- Lokale Mitteilungen.

Ob all das mit einem freien Account auf einem echten Gerät wirklich läuft, ist **ungeprüft**. Der erste Schritt jedes
Punkts unten ist darum ein kleiner Gerätetest.

**Grenzen des freien Accounts** (laut Apple):
- Installieren geht nur aus Xcode auf eigene Geräte.
- Profile und App-IDs laufen nach **7 Tagen** ab. Danach muss die App neu vom Mac installiert werden.
- Höchstens 3 Geräte, 3 Apps je Gerät und 10 App-IDs in 7 Tagen. Jede Erweiterung (Widget, Mitteilungen) braucht eine
  eigene App-ID.
- Kein TestFlight, kein App Store. Die App lässt sich also nicht an die Familie verteilen.

**Antwort auf „Können wir ohne Konto schon alles umsetzen?“:** Bauen und im Simulator prüfen lässt sich fast alles. Was
fehlt, ist alles, was Push braucht: Mitteilungen bei geschlossener App (Klingel, Alarm, Wasser) und Live-Aktivitäten, die
sich bei geschlossener App aktualisieren. Im Alltag stört vor allem, dass die App alle 7 Tage abläuft und niemand außer
Jannick sie bekommt. Das bezahlte Konto braucht es also für Push und fürs Verteilen, nicht fürs Bauen.

## Gleich mitnehmen

| Punkt | Nutzen | Aufwand | Ohne Konto? | Stand |
| --- | --- | --- | --- | --- |
| „Erneut senden“ der Batterie genau nach 45 s | Bisher erschien der Hinweis erst zur nächsten vollen Minute, also bis zu einer Minute zu spät. Jetzt kommt er wie im Web. | S | ja | in „Batterie steuern“ Teil 2 eingebaut |
| Karten der Energie-Seite **ziehen** zum Umsortieren (iOS 27 `reorderable`) | Direkter als die Pfeile ‹ › bzw. ↑ ↓ aus dem Web. Die Pfeile bleiben für VoiceOver und Tastatur. | S | ja | offen, eigener kleiner PR |

## Ohne bezahltes Konto möglich

| Punkt | Nutzen | Aufwand | Abhängigkeit |
| --- | --- | --- | --- |
| **Widgets** für Home- und Sperrbildschirm: Batterie und Ladestand, Energie heute, nächste Tonne, Sicherheit (alles zu?) | Auf einen Blick, ohne die App zu öffnen. Das Web kann das nicht. | M–L | Widget-Erweiterung. Der Zugang zu Home Assistant wird über App Group oder Keychain Sharing geteilt (beides frei). Wie oft iOS ein Widget auffrischt, entscheidet iOS. Ein Widget ist also nicht live. |
| **Interaktive Widgets und Kontrollzentrum** (Licht, Szene, Batterie-Modus) | Schalten mit einem Tipp vom Sperrbildschirm aus | M | Braucht App Intents (nächste Zeile). Schreibzugriffe auf Home Assistant brauchen die übliche unabhängige Prüfung. Schloss und Garage siehe „Schloss, Garage und Face ID“. |
| **App Intents**: Kurzbefehle, Spotlight, Siri-Sätze wie „Szene Abend“ oder „Batterie auf Manuell“ | Automationen auf dem iPhone, Sprachsteuerung, Suche nach Räumen und Geräten | M | Die Fähigkeit „Siri“ ist nicht frei. Apples Seite zu App Shortcuts nennt keine nötige Fähigkeit. Ob Kurzbefehle, Spotlight und Siri-Sätze mit einem freien Account auf dem Gerät laufen, ist trotzdem **ungeprüft**. |
| **Live-Aktivität** für Laufendes: Waschmaschine, Batterie lädt bis …, Pool filtert bis … | Fortschritt auf dem Sperrbildschirm und in der Dynamic Island | M | Ohne Push startet die App die Aktivität im Vordergrund und aktualisiert sie nur, solange sie läuft oder Hintergrundzeit bekommt. Gut geeignet ist, was eine **Endzeit** hat: die Anzeige zählt dann selbst herunter. Höchstens 8 Stunden (Apple). |
| **Face ID** vor dem Öffnen von Schloss und Garage, statt nur einer Rückfrage | Sicherer als das Web, und schnell | S | `NSFaceIDUsageDescription`. Für welche Geräte: siehe „Schloss, Garage und Face ID“. |
| **Kontextmenü mit Vorschau** (lange drücken auf eine Kachel: Verlauf, Favorit, Raum öffnen) | Schneller als das Detail-Fenster | S | Kontextmenüs gibt es schon (in 3 Dateien). Das hier ist ein Ausbau. |
| **Wischen in Listen** (iOS 27 auch außerhalb von `List`), z. B. Hinweise wegwischen | iOS-typisch | S | – |
| **iPad: mehrere Fenster**, z. B. Kamera oder Energie in einem eigenen Fenster neben der Übersicht | Mehr als das Web auf dem iPad | M | Tastaturkürzel gibt es schon (⌘1…, ⌘R, ⌘,). |
| **Bild in Bild** für Kamera und Klingel | Kamera bleibt sichtbar, während man anderes tut | M | Kommt mit der NVR-Seite. Background Modes sind frei. |

## Nur mit bezahltem Konto

| Punkt | Nutzen | Aufwand | Abhängigkeit |
| --- | --- | --- | --- |
| **Klingel-Mitteilung „wie Apple“**: Mitteilung mit Kamerabild, Knöpfe „Öffnen“ (mit Face ID) und Schnellantwort direkt in der Mitteilung, „dringend“ (Time Sensitive) kommt durch den Fokus, optional als Live-Aktivität „Es klingelt“ | Klingeln wird auch bei geschlossener App gemeldet. Mehr als das Web kann. | L | Laut Tabelle nicht frei: Push, Time Sensitive. Braucht zusätzlich einen Absender, der an Apples Push-Dienst schickt (Schlüssel aus dem Konto), z. B. HAPulse selbst. Das Bild lädt eine Notification-Service-Erweiterung. **Jannick: erst nach der Web-Klingel.** Die Darstellung lässt sich vorher im Simulator mit `xcrun simctl push` ohne Konto ausprobieren. Ob die Erweiterung dort mitläuft, ist **ungeprüft**. |
| **Mitteilungen bei Alarm, Wasser, Rauch** | Wichtiges kommt sofort an | M (sobald Push für die Klingel steht) | wie oben. „Critical Alerts“ (durch lautlos) steht nicht in der Tabelle. Nach meinem Wissen braucht es eine Freigabe von Apple, das ist **ungeprüft**. |
| **Live-Aktivität per Push** (aktualisiert sich bei geschlossener App) | Die Batterie- und Waschmaschinen-Anzeige bleibt auch ohne offene App aktuell | M | Push-Absender wie oben |
| **Verteilen** an Familie und weitere Geräte (TestFlight) | Andere im Haushalt bekommen die App, und sie läuft nicht nach 7 Tagen ab | S | bezahltes Konto |
| Universal Links (`https://…` öffnet die App) | Links aus Mitteilungen und Nachrichten öffnen direkt die App | S | Associated Domains, nicht frei. Das eigene URL-Schema `hapulse:` geht schon heute. |

## Reihenfolge (Jannick, 22.12.2026: „Klingt alles gut, weitermachen“)

1. Ziehen zum Umsortieren (klein, sofort).
2. Gerätetest auf Jannicks iPhone: eine leere Widget-Erweiterung und ein App Intent. Das klärt die „ungeprüft“-Punkte
   oben, bevor größere Arbeit hineingeht. Jannick besorgt das bezahlte Konto (22.12.2026). Damit ist die Frage „freier
   Account“ für den Alltag erledigt, der Test bleibt trotzdem der erste Schritt.
3. Widgets lesend (Batterie, Energie heute).
4. App Intents und interaktive Widgets, mit Prüfung der Schreibzugriffe.
5. Face ID.
6. Mit dem bezahlten Konto: Push-Absender, dann die Klingel-Mitteilung (erst nach der Web-Klingel), dann
   Alarm-Mitteilungen.

## Schloss, Garage und Face ID

Dieser Stand ist aus Jannicks „Klingt alles gut“ zu den Vorschlägen abgeleitet, nicht einzeln von ihm formuliert. Weil es
um das Öffnen geht, wird er vor dem Bau des jeweiligen Punkts noch einmal ausdrücklich bestätigt.

- **Widget und Kontrollzentrum:** Schließen geht ohne Rückfrage. Öffnen geht nur mit Face ID.
- **In der App, vor „Öffnen“:** Face ID für Schlösser, Garagentore und die Haustür über die Klingel. Für alle anderen
  Geräte bleibt die Rückfrage wie im Web.
