# Changelog — Fork-Erweiterungen

Die eigenen Erweiterungen dieses Forks (F1, F2, …), zusätzlich zu den Upstream-Releases in `CHANGELOG.md`.
In der App: „Was ist neu“ nach einem Update und Einstellungen → Über.

<!-- Generiert aus packages/core/src/forkChangelog.ts: `npm run build -w @hapulse/core && node packages/core/scripts/gen-fork-changelog.mjs`.
     Nicht von Hand ändern — die Datei wird überschrieben. -->

## F163 — 2027-01-02

**System endet auf einer Linie** · _System ends on one line_

### Behoben / Fixed

- Auf der Seite „System“ enden die Spalten auch mit wenigen Karten oder ohne Aktivität auf einer Linie  
  _On the System page the columns end on one line with few cards or without any activity too_
- Im Browser mit sichtbarem Rollbalken enden die Spalten auf allen Seiten jetzt genau auf einer Linie  
  _In a browser with a visible scroll bar the columns of every page now end exactly on one line_

## F162 — 2027-01-02

**Graue Seiten auch mit festem Rollbalken** · _Grey pages with a fixed scroll bar too_

### Behoben / Fixed

- An Rechnern, auf denen der Rollbalken immer zu sehen ist (üblich unter Windows), stehen beim Laden jetzt auch Übersicht, Räume, Szenen und Geräte grau so da wie beim letzten Öffnen  
  _On computers that always show the scroll bar (usual on Windows) the overview, rooms, scenes and devices now also stand there in grey as they looked the last time_

## F161 — 2027-01-02

**Seiten stehen sofort** · _Pages stand at once_

### Geändert / Changed

- Energie: Nach dem Tippen stehen alle Karten sofort an ihrem Platz, nur die Werte sind kurz grau. Beim nächsten Öffnen sind gleich die letzten Werte da  
  _Energy: after a tap all cards stand in their places at once, only the figures are grey for a moment. The next time the last figures are there right away_
- Alle Seiten zeigen beim Laden graue Formen wie der spätere Inhalt, durch die ein Licht läuft, statt Ladekreis oder Text. Das gilt auch beim Start und bei langsamer Verbindung  
  _While loading every page shows grey shapes of what is to come with a light running through them, instead of a spinner or text. At the start and on a slow connection as well_
- Beim nächsten Start steht jede Seite in Grau genau so da, wie sie zuletzt aussah: dieselben Karten am selben Platz, mit dem Namen des Raums und der Haustür  
  _At the next start every page stands there in grey just as it looked the last time: the same cards in the same places, with the name of the room and the front door_
- Auch in Karten und Fenstern: Verlauf eines Geräts, Laufzeit des Pools, Musik-Bibliothek, NVR, Automationen, Heizplan, Haustür und Akku  
  _In cards and windows too: history of a device, runtime of the pool, music library, NVR, automations, heating plan, front door and battery_
- Im Web lädt HAPulse die übrigen Seiten im Hintergrund, der erste Tipp reagiert dadurch sofort  
  _On the web HAPulse loads the other pages in the background, so the first tap responds at once_

### Behoben / Fixed

- Geräte im Web: kein künstlicher Ladebalken mehr bei jedem Öffnen  
  _Devices on the web: no artificial loading bar on every visit any more_

## F160 — 2027-01-01

**Karten enden auch mit wenigen Karten auf einer Linie** · _Few cards end on one line too_

### Behoben / Fixed

- Übersicht auf breiten Bildschirmen: Gibt es nur wenige Karten, etwa ohne Kamera und Rollläden, stehen sie in weniger Spalten und enden unten auf einer Linie  
  _Overview on wide screens: with only a few cards, for example without a camera and blinds, they stand in fewer columns and end on one line_
- Alle Seiten: Die Spalten enden auch dann gleich, wenn eine Liste nur wenige Zeilen hat, zum Beispiel „Aktivität“ auf der Seite „System“  
  _All pages: the columns also end together when a list has only a few rows, for example “Activity” on the System page_

## F159 — 2026-12-31

**Zurück von der Anmeldeseite** · _Back from the sign-in page_

### Behoben / Fixed

- Wer auf der Anmeldeseite von Home Assistant im Browser zurückgeht, kann sich gleich noch einmal anmelden. Bisher blieb HAPulse bei „Verbindung wird hergestellt…“ stehen  
  _If you go back in the browser from Home Assistant’s sign-in page, you can sign in again right away. Until now HAPulse stayed at “Connecting…”_

## F158 — 2026-12-31

**Einfacher anmelden und Konto schützen** · _Signing in and protecting your account made easy_

### Geändert / Changed

- Anmelden Schritt für Schritt: Das Zuhause ist schon ausgewählt, und HAPulse erklärt vorher, was gleich gefragt wird. Adresse, Zugriffstoken und Demo stehen hinter „Ich möchte zu einem anderen Zuhause“  
  _Signing in step by step: your home is already chosen, and HAPulse explains beforehand what you will be asked. Address, access token and demo are behind “I want to open a different home”_
- Konto extra schützen (Zwei-Faktor): eine Seite für jeden Schritt, der kopierte Code wird mit einem Tipp eingesetzt, danach schaltet sich alles von selbst ein  
  _Protecting your account (two-factor): one page for each step, the copied code goes in with one tap, then everything switches on by itself_
- „Klappt nicht?“ hilft auf jeder Seite weiter, zum Beispiel wenn „Passwörter“ keine Anmeldung zeigt  
  _“Not working?” helps on every page, for example when “Passwords” shows no sign-in_
- Die App fragt jetzt nach, bevor sie dich abmeldet  
  _The app now asks before it signs you out_

### Behoben / Fixed

- Ein Code, der beim Einsetzen gerade abgelaufen ist, wird trotzdem angenommen  
  _A code that has just expired while you were inserting it is accepted all the same_

## F157 — 2026-12-31

**Das Haus als Symbol** · _The house as symbol_

### Geändert / Changed

- HAPulse zeigt jetzt überall das Haus, solange kein anderes Symbol gewählt ist: bei der Anmeldung, im Browser und als App-Icon. Die Pulslinie steht weiter unter „Name und Farbe“ zur Wahl  
  _HAPulse now shows the house everywhere unless another symbol is chosen: at sign-in, in the browser and as the app icon. The pulse line can still be chosen under “Name and color”_

### Behoben / Fixed

- Die Texte im Fenster der Benachrichtigungen sind auch über bunten Karten gut zu lesen  
  _The text in the notifications window is easy to read over colorful cards, too_

## F156 — 2026-12-31

**Übersicht: Kein grauer Streifen beim Scrollen** · _Overview: no grey band while scrolling_

### Behoben / Fixed

- Beim Herunterscrollen der Übersicht lag oben ein grauer Streifen über den Farben der Tageszeit. Jetzt laufen sie dort durch  
  _While scrolling the overview, a grey band covered the colours of the time of day at the top. Now they run through_

## F155 — 2026-12-31

**Alles endet auf einer Linie** · _Everything ends on one line_

### Neu / Added

- Ein Tipp auf den Titel „Müllabholung“ zeigt alle Tonnen mit ihrem nächsten Termin  
  _A tap on the title “Waste collection” shows all bins with their next date_

### Geändert / Changed

- Computer und Tablet: Auf jeder Seite und in jedem Raum schließen die Karten unten gemeinsam ab, die Lücken dazwischen sind weg  
  _Computer and tablet: on every page and in every room the cards end on one line, the gaps between them are gone_
- Listen zeigen so viele Zeilen, wie neben den anderen Karten Platz haben, der Rest steht hinter „Weitere anzeigen“ oder dem Titel  
  _Lists show as many rows as fit beside the other cards, the rest is behind “Show more” or the title_
- Die Übersicht kommt ohne Räume aus, sie stehen unter „Räume“. Die Kameras stehen direkt unter den Hinweisen  
  _The overview no longer lists the rooms, they are under “Rooms”. The cameras come right after the notices_

### Behoben / Fixed

- Die Energiekarte der Übersicht steht beim Öffnen sofort an ihrem Platz. Bisher kam sie später und schob die anderen Karten unter dem Finger weg  
  _The overview’s energy card has its place as soon as the page opens. It used to come later and moved the other cards away under your finger_

## F154 — 2026-12-30

**Nachrichten nachlesen** · _Read messages again_

### Neu / Added

- Nachrichten, die der Assistent an dich weitergibt, stehen oben in den Benachrichtigungen, bis du sie löschst, höchstens die letzten 100. Nur du siehst deine  
  _Messages the assistant passes on to you stand on top of the notifications until you delete them, at most the last 100. Only you see yours_
- Ein roter Punkt zeigt ungelesene, auch am Profilbild und an der Glocke. In der App führt ein Tipp auf die Mitteilung zur Nachricht  
  _A red dot marks unread ones, also at the avatar and the bell. In the app a tap on the notification leads to the message_

## F153 — 2026-12-30

**Anmelden: Zuhause auswählen** · _Sign-in: choose your home_

### Neu / Added

- Auf der Anmeldeseite steht dein Zuhause schon zur Auswahl, die Adresse von Home Assistant muss niemand mehr eintippen  
  _The sign-in page already offers your home, nobody has to type the address of Home Assistant any more_
- „Andere Adresse“ führt weiter zum Adressfeld  
  _“Another address” still leads to the address field_

## F152 — 2026-12-30

**Batterie: Korrekturen sind kein Laden** · _Battery: corrections are no charging_

### Geändert / Changed

- Springt der Ladestand, ohne dass so viel Energie geflossen ist, steht im Verlauf der Batterie „Korrigiert von … auf …“ statt „Geladen“ oder „Entladen“, mit einer kurzen Erklärung darunter  
  _When the charge jumps without that much energy having flowed, the battery's history says "Corrected from … to …" instead of "Charged" or "Discharged", with a short explanation below_

## F151 — 2026-12-30

**Die Übersicht arbeitet weniger** · _The overview works less_

### Geändert / Changed

- Meldungen aus Home Assistant, die auf der Übersicht nicht zu sehen sind, zum Beispiel von Ortungsgeräten und Messwerten, lösen dort keine Arbeit mehr aus. Das entlastet vor allem schwache Geräte wie das Wandtablet  
  _Reports from Home Assistant that the overview does not show, such as trackers and readings, no longer cause work there. This relieves slow devices like the wall tablet most_

## F150 — 2026-12-30

**Der Assistent hilft besser weiter** · _The assistant helps you further_

### Neu / Added

- Der Assistent kann Jannick eine Nachricht schreiben. Du siehst den Text und schickst ihn mit „Senden“ ab, er kommt als Mitteilung aufs iPhone  
  _The assistant can write Jannick a message. You see the words and send them with “Send”; they arrive as a notification on the iPhone_

### Geändert / Changed

- Bei einer Störung sucht der Assistent zuerst die Ursache und nennt dann einen nächsten Schritt  
  _When something is wrong, the assistant looks for the cause first and then names a next step_

### Behoben / Fixed

- Assistent: Der Text läuft nicht mehr unter dem Eingabefeld durch und über den Hinweis darunter  
  _Assistant: the text no longer runs through below the input and over the line under it_
- Assistent: Zitate haben einen Balken am Rand statt eines „>“ vor jeder Zeile  
  _Assistant: quotes have a bar at their side instead of a “>” before every line_

## F149 — 2026-12-30

**Weichere Bewegungen wie in der App** · _Smoother movements, as in the app_

### Geändert / Changed

- Kommt oder geht ein Hinweis, eine Mitteilung oder eine offene Tür, rücken die anderen Zeilen und Karten nach, statt zu springen  
  _When a hint, a notification or an open door comes or goes, the other rows and cards move along instead of jumping_
- Schlösser, Türen, Personen, Garagentore und die Chips der Übersicht wechseln ihren Zustand weich  
  _Locks, doors, people, garage doors and the overview's chips change their state softly_
- Assistent: neue Nachrichten kommen von unten, und die Seite gleitet mit der Antwort mit; wer nach oben scrollt, liest in Ruhe weiter  
  _Assistant: new messages come up from below and the page glides along with the answer; whoever scrolls up can go on reading_
- Energie: die Zahlen zählen zum neuen Zeitraum, Balken und Verläufe zeichnen sich erst, wenn man sie sieht  
  _Energy: the numbers count to the new period, bars and charts draw themselves once they are in view_
- Beim Start gehen die grauen Platzhalter weich in die Karten über  
  _At the start the grey placeholders fade into the cards_
- Ist im Gerät „Bewegung reduzieren“ eingeschaltet, steht alles wie bisher sofort da  
  _With "reduce motion" switched on in the device, everything stands there at once as before_

## F148 — 2026-12-29

**Jede Karte hat ihre feste Größe** · _Every card has its fixed size_

### Geändert / Changed

- Bearbeiten: S, M und L, das Fenster hinter „⋯“ und „Halb“ und „Ganz“ in den Räumen gibt es nicht mehr. Jede Karte hat eine feste, passende Breite und ist so hoch wie ihr Inhalt, in der App und im Web gleich  
  _Edit mode: S, M and L, the window behind “⋯” and “Half” and “Full” in the rooms are gone. Every card has a fixed, fitting width and is as tall as its content, the same in the app and on the web_
- Ordnen, Ausblenden und „Auf Telefonen ausblenden“ bleiben. Früher eingestellte Größen haben keine Wirkung mehr  
  _Arranging, hiding and “Hide on phones” stay. Sizes set earlier no longer have an effect_
- App auf dem iPad: Auf den Seiten Sicherheit und Energie füllen schmale Karten die Lücke neben den breiten  
  _App on the iPad: on the Security and Energy pages narrow cards fill the gap beside the wide ones_

## F147 — 2026-12-29

**Batterie: Laden je Tag** · _Battery: charging day by day_

### Behoben / Fixed

- Batterie-Fenster: Lädt die Batterie über mehrere Tage nur wenig, steht jeder Tag für sich in der Liste, zum Beispiel „Geladen von 87 % auf 88 %, Heute um 13:13“. Vorher wurde daraus eine Zeile, die nach einem einzigen Tag aussah  
  _Battery window: when the battery charges only a little over several days, each day has its own row, for example “Charged from 87 % to 88 %, Today at 13:13”. Before, they were one row that read like a single day_

## F146 — 2026-12-28

**Live-Anzeigen für Backofen und Garage** · _Live Activities for oven and garage_

### Neu / Added

- App: Heizt der Backofen vor oder steht die Garage länger als 10 Minuten offen, läuft das auf dem Sperrbildschirm und in der Dynamic Island mit. Die Garage lässt sich dort schließen  
  _App: while the oven heats up, or when the garage stands open for more than 10 minutes, the Lock Screen and the Dynamic Island show it live. The garage can be closed from there_
- Einstellungen → Mitteilungen: Schalter „Live-Anzeigen“. Sie kommen, sobald der Dienst für Mitteilungen läuft  
  _Settings → Notifications: switch “Live Activities”. They appear once the notification service runs_

## F145 — 2026-12-28

**An der Klingel sprechen** · _Talk at the doorbell_

### Neu / Added

- Im Klingelfenster gibt es den Knopf „Sprechen“: Ein Tipp startet Live-Bild, Ton und Mikrofon zusammen, ein zweiter schaltet das Mikrofon wieder aus  
  _The doorbell window has a “Talk” button: one tap starts the live picture, the sound and the microphone together, a second tap turns the microphone off again_
- Auf der Kameraseite und der Haustür-Seite sitzt das Mikrofon unten links im Bild, gegenüber vom Ton  
  _On the camera page and the front door page the microphone sits at the bottom left of the picture, opposite the sound_
- Der Knopf erscheint nur bei Klingeln, über die man sprechen kann. Im Browser braucht das Mikrofon eine https-Adresse  
  _The button only appears for doorbells you can talk through. In the browser the microphone needs an https address_

## F144 — 2026-12-27

**Mitteilungen auf iPhone und iPad** · _Notifications on iPhone and iPad_

### Neu / Added

- Einstellungen → Mitteilungen: Jeder wählt selbst, was ihm die App meldet, wenn sie zu ist. Die Seite erscheint, sobald der Dienst für Mitteilungen läuft  
  _Settings → Notifications: everybody chooses what the app tells them while it is closed. The page appears once the notification service runs_
- Für die Klingel lassen sich Bild, Ton und zwei Antworten wählen  
  _For the doorbell you can choose the picture, the sound and two replies_
- Verbindungen → Mitteilungen zeigt Admins den Dienst und alle Geräte, auch die, die nichts bekommen  
  _Connections → Notifications shows admins the service and all devices, including those that get nothing_

## F143 — 2026-12-27

**Zwei-Faktor einrichten** · _Set up two-factor sign-in_

### Neu / Added

- Wer sich nur mit Passwort anmeldet, kann Zwei-Faktor jetzt direkt in HAPulse einrichten. Auf iPhone und iPad sichert ein Tipp den Code in „Passwörter“  
  _Anyone who signs in with a password alone can now set up two-factor sign-in right in HAPulse. On iPhone and iPad one tap saves the code in “Passwords”_
- HAPulse erinnert höchstens einmal am Tag daran, „Später“ schließt das Fenster. Bis es eingerichtet ist, steht es auch in den Hinweisen auf der Übersicht  
  _HAPulse reminds you at most once a day, “Later” closes the window. Until it is set up, it is also listed under the notices on the overview_
- Ein- und ausschalten lässt es sich jederzeit in den Einstellungen unter „Konto und Verbindung“  
  _You can switch it on and off at any time in the settings under “Account and connection”_

## F142 — 2026-12-27

**Webseiten-Symbol in deiner Farbe** · _Website icon in your colour_

### Geändert / Changed

- Das Symbol der Webseite nimmt neben dem gewählten Symbol jetzt auch die Akzentfarbe an, wie das Icon der App. Ein schon auf dem Startbildschirm abgelegtes Symbol ändert sich erst, wenn du es neu ablegst  
  _The website’s icon now takes the accent colour as well as the chosen symbol, like the app’s icon. One that is already on the home screen only changes when you add it again_

## F141 — 2026-12-27

**Kameras: Bei einem Sprung läuft das Video zum Ziel** · _Cameras: a jump runs to its place_

### Geändert / Changed

- Springst du in einer laufenden Aufnahme, läuft das Video schnell bis zum Ziel, wie in der App. Liegt es mehr als eine Stunde entfernt, springt es wie bisher  
  _When you jump inside a playing recording, the video runs fast to that place, as in the app. If it is more than an hour away, it cuts to it as before_

### Behoben / Fixed

- Am Wandtablet hat das Kamerabild links und rechts keinen schwarzen Rand mehr  
  _The camera picture has no black edges on the wall tablet any more_
- Kameras: Die Taste n geht auch zweimal schnell hintereinander zum übernächsten Ereignis  
  _Cameras: the key n pressed twice quickly goes on to the event after next_
- Klingel: Scheitert das Ausschalten der Lautsprecher, steht dabei, dass sie weiter läuten. Der Knopf heißt dann „Ausschalten“ statt „Einrichten“  
  _Doorbell: if switching the speakers off fails, the page says that they go on ringing. The button then reads “Turn off” instead of “Set up”_

## F140 — 2026-12-27

**Letzte Angleichungen an die App** · _Last steps towards the app_

### Neu / Added

- Haustür: Das Fenster eines Fingers sagt, wann er zuletzt geöffnet hat  
  _Front door: a finger’s window says when it opened last_

### Geändert / Changed

- Die Karte der Kameras auf der Übersicht geht am Tablet und am Computer über die ganze Breite, solange du keine eigene Breite eingestellt hast  
  _The camera card on the overview takes the full width on tablets and computers unless you have set a width of your own_

### Behoben / Fixed

- Im Hauptraum steht „Licht aus“ statt „Licht Aus“  
  _The main room says “Lights off” instead of “Lights Off”_

## F139 — 2026-12-27

**Leiste oben am Wandtablet** · _Top bar on the wall tablet_

### Behoben / Fixed

- Der Pfeil am Ende der Leiste liegt am Wandtablet nicht mehr auf dem nächsten Seitennamen  
  _On the wall tablet the arrow at the end of the bar no longer sits on the next page’s name_

## F138 — 2026-12-27

**Offene Seiten aktualisieren sich selbst** · _Open pages update themselves_

### Neu / Added

- Bleibt HAPulse offen, etwa am Wandtablet, holt es sich eine neue Version selbst. Es wartet, bis fünf Minuten niemand tippt und nichts offen ist, höchstens eine Stunde  
  _When HAPulse stays open, as on a wall tablet, it picks up a new version by itself. It waits until nobody has touched it for five minutes and nothing is open, one hour at most_

### Geändert / Changed

- „Was ist neu“ öffnet sich auf einem Wand-Display nicht mehr von selbst. Du findest es unter „Über HAPulse“  
  _“What’s new” no longer opens by itself on a wall display. You find it under “About HAPulse”_

## F137 — 2026-12-27

**Kameraseite wie in der App** · _Camera page as in the app_

### Geändert / Changed

- Zeitleiste: Ereignisse sind Balken, so lang wie sie dauern. Mit zwei Fingern zoomst du hinein  
  _Timeline: events are bars as long as they last. Zoom in with two fingers_
- Clip: Er beginnt am gezeigten Bild, du ziehst nur noch die Zeitleiste bis zum Ende  
  _Clip: it begins at the picture shown, you only pull the timeline to where it ends_
- Tablet im Hochformat: Zeitleiste und Ereignisse stehen nebeneinander unter dem Bild  
  _Tablet held upright: timeline and events side by side below the picture_
- Datum und Uhrzeit: aufgeräumter Kalender mit großer Uhrzeit, „Live“ hat einen eigenen Knopf  
  _Date and time: a tidier calendar with a large time, “Live” has its own button_

### Behoben / Fixed

- Nach einem Sprung bleibt die Zeitleiste beim Zoomen an ihrer Stelle  
  _After a jump the timeline stays in place when you zoom_
- Handy: Beim Scrollen über dunkle Bilder bleibt der kleine runde Knopf der Leiste gut lesbar  
  _Phone: the small round button of the bar stays readable while you scroll over dark pictures_

## F136 — 2026-12-27

**Tablet im Hochformat** · _Tablets held upright_

### Geändert / Changed

- Auf einem Tablet im Hochformat stehen alle Seiten oben in einer Leiste, wie in der App auf dem iPad. Die Leiste unten und „Mehr“ entfallen dort  
  _On a tablet held upright every page is in one bar at the top, as in the app on the iPad. The bar at the bottom and “More” are gone there_
- Die Räume öffnen sich dort als kleine Liste unter „Räume“, und die Hinweise der Übersicht stehen zu zweit nebeneinander  
  _The rooms open there as a small list below “Rooms”, and the hints of the overview stand two in a row_

## F135 — 2026-12-27

**Kleine Korrekturen: Start, Klingel, Linien** · _Small fixes: start, doorbell, lines_

### Behoben / Fixed

- Eine Seite, die man direkt öffnet, wartet auf die Geräte, statt kurz „Noch nichts zu sichern“ zu zeigen  
  _A page opened directly waits for the devices instead of saying for a moment that there is nothing_
- Klingel: Läuten die Lautsprecher weiter, obwohl die Klingel aus ist, steht das in den Einstellungen und lässt sich dort ausschalten  
  _Doorbell: if the speakers go on ringing although the doorbell is off, the settings say so and turn them off_
- Kleinigkeiten: Die Linien der Müllabholung enden vor dem Kartenrand, der Stern verdeckt in „Gerät anpassen“ keinen langen Namen mehr, und Rahmen um ausgewählte Zeilen folgen den runden Ecken  
  _Details: the lines of the waste card end before its edge, the star no longer covers a long name in “Customize device”, and the frame around a focused row follows the round corners_

## F134 — 2026-12-27

**Start ohne Ladekreis** · _Starting without a spinner_

### Geändert / Changed

- Die Übersicht steht beim Öffnen sofort da: mit Begrüßung, Leiste und grauen Formen, bis die Werte aus Home Assistant kommen  
  _The overview is there at once when you open it: with the greeting, the bar and grey shapes until the values arrive from Home Assistant_

### Behoben / Fixed

- Der Hinweis „Verbindung verloren“ verdeckt auf der Übersicht nicht mehr die Begrüßung  
  _The notice “Connection lost” no longer covers the greeting on the overview_

## F133 — 2026-12-27

**Menüs, Listen und Klingel wie in der App** · _Menus, lists and doorbell as in the app_

### Geändert / Changed

- In Menüs steht das Symbol vor dem Text, ohne Trennlinien dazwischen  
  _In menus the symbol stands in front of the words, without lines in between_
- Trennlinien in Listen enden überall vor dem Kartenrand  
  _Lines in lists end before the card’s edge everywhere_
- Einstellungen → Klingel: Die Lautstärke steht direkt unter ihrem Schalter, ein Haken zeigt, ob die Lautsprecher in Home Assistant eingerichtet sind  
  _Settings → Doorbell: the volume stands right below its switch, a tick shows whether the speakers are set up in Home Assistant_

### Behoben / Fixed

- Ist eine Klingel ausgeschaltet, klingeln auch ihre Lautsprecher nicht mehr  
  _When a doorbell is switched off, its speakers no longer ring either_
- Der letzte Lautsprecher lässt sich abwählen, ohne dass „nicht erreichbar“ erscheint. Bleibt in Home Assistant eine alte Automation zurück, sagt HAPulse es  
  _The last speaker can be deselected without “not reachable” appearing. If an old automation stays behind in Home Assistant, HAPulse says so_
- Geräte: Die vier Zahlen oben stehen neben einem offenen Gerät zwei und zwei statt drei und eine  
  _Devices: beside an open device the four numbers at the top stand two and two instead of three and one_

## F132 — 2026-12-27

**Heizplan einrichten wie in der App** · _Set up a heating plan as in the app_

### Geändert / Changed

- Das Fenster „Heizplan einrichten“ ist kürzer und klarer: Thermostate und Fenster zum Abhaken, zwei Temperaturen, ein Knopf  
  _The window “Set up heating plan” is shorter and clearer: thermostats and windows to tick, two temperatures, one button_
- Beim Einrichten hakt HAPulse jeden Schritt ab. Klappt einer nicht, steht dort welcher, und ein neuer Versuch macht da weiter  
  _While setting up, HAPulse ticks off every step. If one fails it says which, and a new try continues there_
- Am Ende geht es mit einem Tipp direkt zu den Zeiten  
  _At the end one tap leads straight to the times_

### Behoben / Fixed

- Hat der Raum inzwischen von einem anderen Gerät aus einen Heizplan bekommen, wird er nicht mehr überschrieben  
  _If the room has got a heating plan from another device meanwhile, it is no longer overwritten_

## F131 — 2026-12-27

**Räume und Geräte verwalten wie in der App** · _Managing rooms and devices as in the app_

### Geändert / Changed

- Unter Einstellungen → Geräte ist jeder Raum eine eigene Seite. „Ausgeblendet“ und „Favoriten“ stehen gesammelt darüber  
  _Under Settings → Devices every room is a page of its own. “Hidden” and “Favourites” stand together above them_
- Ein Tipp auf ein Gerät öffnet „Gerät anpassen“ mit Name, Favorit und „In HAPulse zeigen“. Eine kleine Kachel zeigt vorher, wie es aussieht  
  _A tap on a device opens “Edit device” with name, favourite and “Show in HAPulse”. A small tile shows beforehand how it looks_
- Die Suche findet Geräte auch über ihren Namen in Home Assistant und ohne Rücksicht auf Akzente  
  _The search also finds devices by their name in Home Assistant, and accents do not matter_

## F130 — 2026-12-27

**Verwaltung in den Einstellungen wie in der App** · _Management in the settings as in the app_

### Neu / Added

- Neue Seite „Verbindungen“ für Admins: Zuhause, Kameras, Musik und Assistent auf einen Blick. Was fehlt, richtest du dort ein, auch einen eigenen Music-Assistant-Server  
  _New page “Connections” for admins: home, cameras, music and assistant at a glance. What is missing is set up there, a Music Assistant server of your own too_
- „Sicherung laden“ zeigt vorher, was sich ändert, und lässt sich zurücknehmen, solange HAPulse offen ist  
  _“Load backup” shows beforehand what changes, and can be taken back while HAPulse stays open_

### Geändert / Changed

- „Einstellungen für alle“ zeigt, für wen sie gelten und wer zuletzt etwas geändert hat. Die Sicherung steht für Admins jetzt dort  
  _“Settings for everyone” shows whom they apply to and who changed something last. For admins the backup is there now_
- „Name und Farbe“ auf einer Seite: Name, Akzentfarbe und Symbol mit einer kleinen Vorschau. Die Akzentfarbe stand bisher unter „Darstellung“  
  _“Name and color” on one page: name, accent colour and symbol with a small preview. The accent colour used to be under “Appearance”_

### Behoben / Fixed

- Eine geladene Sicherung setzt keine Adressen mehr zurück. „Für alle im Haus“ lässt sich nur noch einschalten, wenn dieses Gerät alle Zugänge kennt; vorher konnten andere Admins ihre verlieren  
  _A loaded backup no longer resets addresses. “For everybody at home” can only be switched on when this device knows every access token; before, other admins could lose theirs_

## F129 — 2026-12-27

**Wetter und Alarm wie in der App** · _Weather and alarm as in the app_

### Geändert / Changed

- Wetter: Unter der Begrüßung steht auch, wann es sich ändert, zum Beispiel „Regen ab 17 Uhr“  
  _Weather: the line below the greeting also says when it changes, such as “Rain from 5 PM”_
- Das Wetter-Fenster zeigt die Stunden als Kurve, die Tage als Balken, dazu Sonne, Wind, UV und Luftdruck  
  _The weather window shows the hours as a curve, the days as bars, plus sun, wind, UV and pressure_
- Alarm: Die Arten stehen als Liste mit Häkchen, im Fenster darüber ein großes Schild mit dem Zustand  
  _Alarm: the modes are a list with a check mark, in the window below a large shield with the state_

### Behoben / Fixed

- Hauptraum: Auf schmalen Handys ragt der Pausenknopf nicht mehr über den Rand der Karte  
  _Main room: on narrow phones the pause button no longer sticks out of the card_

## F128 — 2026-12-27

**Klima, Rollläden und Hauptraum zum Anfassen** · _Climate, blinds and main room to get hold of_

### Geändert / Changed

- Klima: Die Zieltemperatur lässt sich am Ring ziehen, die Räume stehen als Leiste zum Wischen darunter  
  _Climate: drag the target temperature on the ring, the rooms are a strip to swipe below it_
- Rollläden: Ein Bild des Fensters zeigt, wie weit der Rollladen unten ist, und lässt sich ziehen  
  _Blinds: a picture of the window shows how far the blind is down, and you can pull it_
- Hauptraum: Der Raumname steht als Titel über der Karte und öffnet den Raum  
  _Main room: the room’s name is the title above the card and opens the room_
- Das Fenster „Klima“ zeigt auch die Luftfeuchte, das Fenster „Rollläden“ ordnet nach Räumen  
  _The “Climate” window shows the humidity too, the “Blinds” window is sorted by room_
- Klima und Rollläden stehen nicht mehr auf der Übersicht, wenn es keine passenden Geräte gibt  
  _Climate and blinds are no longer on the overview when there are no such devices_

## F127 — 2026-12-27

**Übersicht mit Begrüßung und Tageslicht** · _Overview with a greeting and daylight_

### Neu / Added

- Neuer Chip „Klima“ mit den Temperaturen vom kältesten bis zum wärmsten Raum  
  _New chip “Climate” with the temperatures from the coldest to the warmest room_

### Geändert / Changed

- Die Übersicht begrüßt dich mit Datum und Vornamen, der Hintergrund oben folgt der Tageszeit  
  _The overview greets you with the date and your first name, the background at the top follows the time of day_
- Die Chips haben zwei Zeilen und einen Kreis, der bei einem Zustand Farbe bekommt  
  _The chips have two lines and a circle that takes a colour when there is something to tell_
- Die Kartentitel sind größer und selbst antippbar, der Link „Alle anzeigen“ daneben entfällt  
  _The card titles are larger and open their page themselves, the link “See all” beside them is gone_
- Die Chips stehen nur noch auf der Übersicht, das Wetter dort unter der Begrüßung  
  _The chips are on the overview only, the weather is below the greeting there_

## F126 — 2026-12-26

**Räume: jedes Gerät eine Kachel** · _Rooms: a tile for every device_

### Geändert / Changed

- Jedes Gerät im Raum ist eine Kachel wie auf der Übersicht: Tippen schaltet, gedrückt halten oder Rechtsklick öffnet das Menü mit den Details  
  _Every device in a room is a tile like on the overview: a tap switches it, a long press or right click opens the menu with the details_
- Helligkeit, Farbe, Heizmodus, Lautstärke und Wiedergabe stehen in den Details, die Zieltemperatur weiter direkt auf der Kachel  
  _Brightness, colour, heating mode, volume and playback are in the details, the target temperature stays on the tile_
- Schlösser und Garagentore öffnen erst die Details, dort wird wie bisher nachgefragt  
  _Locks and garage doors open their details first, where the question before opening stays_
- Oben steht der Raumname mit Temperatur und Feuchte, das Licht des Raums schaltet man neben der Überschrift „Licht“  
  _The room name stands at the top with temperature and humidity, the lights of the room are switched beside the "Lights" heading_
- Kurze Abschnitte stehen auf Tablet und Desktop nebeneinander, die Chips oben nur noch auf den Hauptseiten  
  _Short sections stand side by side on tablet and desktop, the chips at the top only on the main pages_

## F125 — 2026-12-26

**Energie: Werte im Diagramm ablesen** · _Energy: read values off the charts_

### Neu / Added

- Mit dem Finger seitlich über ein Diagramm fahren oder die Maus darauf halten zeigt Zeitpunkt und Wert, bei Verbrauch, Solar und Ladezustand  
  _Drawing a finger sideways over a chart or pointing the mouse at it shows the time and the value, for consumption, solar and the charge level_

### Geändert / Changed

- Jede Karte ist so hoch wie ihr Inhalt, die nächste rückt nach  
  _Every card is as tall as its content, the next one moves up_
- Gerätenamen haben mehr Platz, und ihre Balken beginnen alle an derselben Stelle  
  _Device names have more room, and their bars all start at the same place_

## F124 — 2026-12-26

**Übersicht: Energie einrichten im neuen Stil** · _Overview: energy setup in the new style_

### Geändert / Changed

- Ist in Home Assistant noch kein Energie-Dashboard eingerichtet, zeigt die Übersicht denselben Hinweis wie die Seite „Energie“. Die alte Energiekarte ist entfernt  
  _If Home Assistant has no energy dashboard yet, the overview shows the same note as the Energy page. The old energy card is gone_

## F123 — 2026-12-24

**Sicherheit: keine Lücke mehr am Desktop** · _Security: no gap on the desktop any more_

### Behoben / Fixed

- Personen, Türen und Fenster stehen auf breiten Bildschirmen wieder neben dem Alarm statt erst unter den Kameras  
  _On wide screens people, doors and windows are beside the alarm again instead of below the cameras_

## F122 — 2026-12-24

**Haustür: Fingerabdrücke, Gäste und Türkontakt** · _Front door: fingerprints, guests and door contact_

### Neu / Added

- Fingerabdrücke je Person ansehen, umbenennen, löschen und neu anlernen. Beim Anlernen füllt sich ein Kreis mit jedem Auflegen, wie der Ring am Sensor  
  _See, rename, delete and enrol fingerprints for each person. While enrolling, a circle fills with every touch, like the ring at the sensor_
- Gäste mit Ablaufdatum: bis heute Abend, eine Woche, bis zu einem Tag oder ohne Ende. Läuft einer ab, erscheint ein Hinweis auf der Übersicht  
  _Guests with an end date: until tonight, one week, until a day or without an end. When one runs out, the overview shows a hint_
- Mit einem Türkontakt zeigt die Seite „Tür offen“, und der Summer läuft, bis die Tür aufgeht. Den Kontakt wählst du unter „Technik“  
  _With a door contact the page shows “Door open”, and the buzzer runs until the door opens. You choose the contact under “Technical”_

### Behoben / Fixed

- Ohne Verbindung sagt „Öffnen“ das sofort. Vorher konnte die Tür verspätet aufgehen, sobald die Verbindung zurück war  
  _Without a connection, “Open” says so at once. Before, the door could open late, as soon as the connection was back_

## F121 — 2026-12-24

**Wetter: Vorhersage wieder da** · _Weather: the forecast is back_

### Behoben / Fixed

- Das Wetterfenster zeigt wieder die Vorhersage für die nächsten Tage, Home Assistant liefert sie inzwischen auf einem anderen Weg  
  _The weather window shows the forecast for the next days again, Home Assistant now delivers it in a different way_
- Niederschlag unter 10 mm steht mit einer Nachkommastelle da, zum Beispiel 0,5 mm  
  _Precipitation below 10 mm has one decimal, for example 0.5 mm_

## F120 — 2026-12-24

**Sicherheit: wie in der App** · _Security: as in the app_

### Geändert / Changed

- Jede Karte ist so hoch wie ihr Inhalt, die nächste rückt nach  
  _Every card is as tall as its content, the next one moves up_
- Die Kameras haben eine Überschrift, der Raum steht unter dem Namen  
  _The cameras have a heading, the room is below the name_
- Die Zahl neben Türen, Fenstern und Bewegung ist farbig, sobald etwas offen ist oder sich bewegt  
  _The number beside doors, windows and motion is coloured as soon as something is open or moving_
- Lange Namen von Türen, Fenstern und Meldern brechen um statt abgeschnitten zu werden  
  _Long names of doors, windows and detectors wrap instead of being cut off_

## F119 — 2026-12-24

**Übersicht: wie in der App** · _Overview: as in the app_

### Neu / Added

- Jeder Raum ist ein Abschnitt mit seinen Lichtern, Schaltern, Lüftern und Medien als Kacheln: links schalten, rechts öffnen  
  _Every room is a section with its lights, switches, fans and players as tiles: switch on the left, open on the right_
- Favoriten: alle deine Favoriten, auch die ausgeschalteten  
  _Favourites: all of your favourites, also those that are off_
- Sicherheit: Schlösser, Garage, Fenster und Türen öffnen ihr Fenster  
  _Security: locks, garage, windows and doors open their window_
- Aktivität: ein Tipp öffnet das Gerät  
  _Activity: a tap opens the device_

### Geändert / Changed

- Oben steht der Name deines Zuhauses statt der Begrüßung  
  _The top shows your home's name instead of the greeting_
- Hinweise, Sicherheit, Müllabholung und Aktivität sehen auf Handy, Tablet und Desktop gleich aus  
  _Hints, security, waste collection and activity look the same on phone, tablet and desktop_

## F118 — 2026-12-24

**Musik: die Seite wie in der App** · _Music: the page as in the app_

### Neu / Added

- „Wo soll es spielen?“: Lautsprecher zusammen spielen lassen oder die Musik samt Warteschlange umziehen  
  _"Where should it play?": let speakers play together or move the music with its queue_
- Die ganze Warteschlange auch ohne direkte Verbindung zu Music Assistant (ab Home Assistant 2026.12)  
  _The whole queue even without a direct connection to Music Assistant (Home Assistant 2026.12 and later)_
- Die Suche findet Künstler, Alben, Titel, Playlists und Radio zugleich  
  _The search finds artists, albums, titles, playlists and radio at once_
- Unter Alben und Titeln steht, von wem sie sind  
  _Albums and titles show who they are by_

### Geändert / Changed

- Der Kopf trägt die Farben des Covers, das in der Pause kleiner wird; die Bibliothek steht in Regalen, „Alle“ öffnet eine eigene Seite  
  _The head takes the colours of the cover, which shrinks in a pause; the library stands in shelves, "All" opens a page of its own_
- Musik steht im Kopf vor dem Fernsehton, und wen man gerade bedient, der bleibt dort  
  _Music goes before the television's sound in the head, and the speaker you are using stays there_
- Die Lautstärke eines Raums behält den Unterschied zwischen seinen Lautsprechern; wer sie verstellt, hebt die Stummschaltung auf  
  _The volume of a room keeps the difference between its speakers; changing it ends the muting_
- Pausierte Musik bleibt beim Umziehen pausiert  
  _Paused music stays paused when it moves_

### Behoben / Fixed

- Ein Lautsprecher, den Home Assistant über Sonos und über Music Assistant kennt, steht nur noch einmal da  
  _A speaker that Home Assistant knows through Sonos and through Music Assistant is listed only once_
- Titel, die der Lautsprecher schon festhält, lassen sich nicht mehr ziehen und springen nicht mehr zurück  
  _Titles the speaker already holds can no longer be dragged and no longer jump back_
- System: „Nicht verfügbar“, „Batterien“ und „Aktivität“ nutzen auf dem Tablet im Hochformat die ganze Breite  
  _System: "Unavailable", "Batteries" and "Activity" use the full width on an upright tablet_

## F117 — 2026-12-24

**Pool: die Seite wie in der App** · _Pool: the page as in the app_

### Neu / Added

- Am Ring eines Zeitplans lässt sich eine ganze Laufzeit verschieben, auch bei Heizung und Akku  
  _On the ring of a schedule a whole period can be moved, also for the heating and the battery_
- Laufzeit pro Tag: mit dem Finger über die Balken fahren zeigt jeden Tag  
  _Runtime per day: a finger drawn across the bars shows each day_

### Geändert / Changed

- Läuft die Pumpe, bewegt sich das Wasser in ihrem Symbol, und daneben steht die Laufzeit von heute  
  _While the pump runs, the water in its symbol moves, with today's runtime beside it_
- Werte ändern überall mit − und + in einer Kapsel, Erklärungen stehen unter der Karte  
  _Values change with − and + in one capsule everywhere, explanations stand below the card_
- Zeitplan auf einen Blick: Tage, Zeiten und ein Balken für den Tag, ein Tipp öffnet ihn zum Bearbeiten  
  _The schedule at a glance: days, times and a bar for the day, a tap opens it for editing_
- Auf Tablet und Desktop zwei Spalten, die Laufzeit pro Tag darunter über die ganze Breite  
  _Two columns on tablet and desktop, the runtime per day below across the full width_
- Ist die Pumpe in 14 Tagen nicht gelaufen, entfällt das leere Diagramm  
  _When the pump has not run for 14 days, the empty chart is gone_

## F116 — 2026-12-24

**Geteilte Zugänge bleiben aktuell** · _Shared logins stay up to date_

### Behoben / Fixed

- Ersetzt oder entfernt ein Admin den geteilten Zugang zu Music Assistant oder Sentinel, stellt ein noch offenes Browserfenster eines Admins den alten nicht mehr wieder her  
  _When an admin replaces or removes the shared login for Music Assistant or Sentinel, an admin’s browser window that is still open no longer puts the old one back_

## F115 — 2026-12-24

**Geräte: die Seite wie in der App** · _Devices: the page as in the app_

### Neu / Added

- Im Gerätefenster öffnet ein Tipp auf den Namen die Details mit Verlauf  
  _In a device's window a tap on a name opens the details with their history_
- Ein Gerät, von dem nichts erreichbar ist, zeigt „Nicht verfügbar“. Ausgeblendete Geräte lassen sich über das Menü oben rechts wieder zeigen  
  _A device that does not answer at all says "Unavailable". Hidden devices can be shown again from the menu at the top right_

### Geändert / Changed

- Die Geräte stehen je Raum in einer Liste, auf Wunsch als Kacheln. Geräte ohne Raum haben eine eigene Seite, die Suche findet sie trotzdem  
  _The devices are listed by room, or as tiles. Devices without a room have a page of their own, the search still finds them_
- Symbol und Farbe zeigen, was das Gerät ist und gerade tut: Licht gelb, Heizen orange, Wiedergabe blau, offenes Schloss rot  
  _Symbol and colour show what the device is and does: light yellow, heating orange, playing blue, an open lock red_
- Das Gerätefenster ist aufgeräumt: Namen ohne den Gerätenamen davor, Favorit und Ausblenden erst nach „Bearbeiten“  
  _The device's window is tidier: names without the device's in front, favourite and hide only after "Edit"_

## F114 — 2026-12-24

**Automationen: die Seite wie in der App** · _Automations: the page as in the app_

### Neu / Added

- Der heutige Tag als Balken: wie oft in jeder Stunde etwas gelaufen ist. Ein Tipp auf eine Stunde nennt die häufigste Automation  
  _Today as bars: how much ran in every hour. A tap on an hour names the busiest automation_
- Letzte Aktivität sagt in Worten, was eine Automation ausgelöst hat. „Alle“ zeigt jeden Lauf des Tages nach Stunden  
  _Recent activity says in words what started an automation. "All" shows every run of the day by the hour_
- Ein Tipp auf eine Automation öffnet ihr Fenster mit Schalter, Tagesverlauf, Auslösern und den letzten Läufen  
  _A tap on an automation opens its window with the switch, its day, its triggers and the latest runs_

### Geändert / Changed

- Suche und Filter stehen im Seitenkopf. In ihrer eigenen Kategorie steht eine Automation ohne deren Namen davor, mit Uhrzeit statt „vor 5 Min.“  
  _Search and filter are in the page head. Within its own category an automation drops that name in front and shows a time instead of "5m ago"_
- Eine Automation, die Home Assistant nicht laden konnte, heißt „Nicht verfügbar“ und zählt nicht mehr als deaktiviert  
  _An automation Home Assistant could not load says "Unavailable" and no longer counts as disabled_
- Karten sind eine Spalte breit und stehen ohne Lücken untereinander, solange niemand die Seite anders eingerichtet hat  
  _Cards are one column wide and stack without gaps as long as nobody arranged the page otherwise_

### Behoben / Fixed

- Szenen auf einem Tablet im Hochformat: keine Lücken mehr unter kürzeren Räumen  
  _Scenes on an upright tablet: no more gaps below shorter rooms_

## F113 — 2026-12-24

**Sicherheit bearbeiten und Zurück von der Kamera** · _Editing security and the way back from a camera_

### Behoben / Fixed

- Sicherheit bearbeiten: Die Leiste der Haustür liegt nicht mehr auf der Karte  
  _Editing security: the front door's bar no longer covers its card_
- Zurück von der Kamera springt die Übersicht nicht mehr, wenn ein Raum noch keinen Heizplan hat  
  _Going back from a camera no longer moves the overview when a room has no heating plan yet_
- Zeitplan und Messquellen färben sich unter dem Mauszeiger nicht mehr wie ein Knopf  
  _Schedule and sources no longer tint under the mouse pointer like a button_

## F112 — 2026-12-24

**System: die Seite wie in der App** · _System: the page as in the app_

### Neu / Added

- Aktivität, Batterien und nicht verfügbare Geräte haben eigene Seiten hinter ihren Karten. Was nicht verfügbar ist, steht dort nach Raum und nach Integration  
  _Activity, batteries and unavailable devices have pages of their own behind their cards. What is unavailable is listed there by room and by integration_
- Jede Batterie zeigt ihren Verlauf über ein halbes Jahr und meldet, wenn sie ungewöhnlich schnell leer wird  
  _Every battery shows its last half year and says so when it empties unusually fast_
- Die Tafel nennt die Version von Home Assistant, ein Tipp auf CPU, RAM oder Speicher öffnet den Verlauf  
  _The head names the Home Assistant version, and a tap on CPU, RAM or storage opens its history_

### Geändert / Changed

- Batterien heißen nach ihrem Gerät und zeigen die Ladung als Ring. CPU, RAM und Speicher stehen nur noch in der Tafel  
  _Batteries are named after their device and show their charge as a ring. CPU, RAM and storage are only in the head now_
- Karten sind eine Spalte breit und stehen ohne Lücken untereinander, solange niemand die Seite anders eingerichtet hat  
  _Cards are one column wide and stack without gaps unless someone arranged the page differently_

### Behoben / Fixed

- Der Systemmonitor zeigt IP-Adressen ganz und den letzten Start in Worten  
  _The system monitor shows whole IP addresses and the last start in words_

## F111 — 2026-12-24

**Aktivität der Rollläden besser lesbar** · _Blinds: activity easier to read_

### Behoben / Fixed

- In der Aktivität eines Rollladens ist der Punkt für „Geschlossen“ jetzt hell. Vorher war er kaum von „Offen“ zu unterscheiden  
  _In a blind’s activity the dot for “Closed” is now pale. Before, it could hardly be told from “Open”_

## F110 — 2026-12-24

**Szenen: die Seite wie in der App** · _Scenes: the page as in the app_

### Neu / Added

- Die Seite „Szenen“ zeigt, welche Szene gerade „Aktiv“ ist und wie viele Geräte jede schaltet. Die Tafel nennt die letzte Szene mit Farbe, Raum und Zeit  
  _The Scenes page shows which scene is “Active” and how many devices each one switches. The head names the last scene with its colour, room and time_
- Ein Tipp auf den Raumnamen öffnet den Raum, ein Tipp auf einen Eintrag der letzten Aktivität die Details der Szene  
  _A tap on the room name opens the room, a tap on an entry of the recent activity the details of the scene_

### Geändert / Changed

- Szenen sehen auf der Übersicht, im Raum und auf ihrer Seite gleich aus. Der Raumname steht nicht mehr doppelt im Namen, lange Namen gehen über zwei Zeilen  
  _Scenes look the same on the overview, in a room and on their page. The room is no longer repeated in the name, and long names take two lines_
- Räume stehen ohne Lücken untereinander, und nach einer Woche steht das Datum statt der Zahl der Tage  
  _Rooms stack without gaps, and after a week the date replaces the number of days_
- Ohne Szenen steht dort, wie man welche anlegt, statt einer Tafel mit Nullen  
  _Without scenes the page says how to add some instead of showing zeros_

### Behoben / Fixed

- Eine Szene, die nicht verfügbar ist, sagt das und lässt sich nicht mehr auslösen  
  _A scene that is unavailable says so and can no longer be activated_

## F109 — 2026-12-24

**System: Batterien ohne Meldung** · _System: batteries that report nothing_

### Neu / Added

- Die Karte „Batterien“ nennt jetzt auch die Batterien, von denen Home Assistant keinen Ladestand bekommt, zum Beispiel „7 ohne Meldung“. Ein Tipp zeigt ihre Namen, ein weiterer den Verlauf  
  _The Batteries card now also counts the batteries that send Home Assistant no charge, such as “7 not reporting”. A tap shows their names, another one the history_

### Behoben / Fixed

- Tage stehen ausgeschrieben da: „Vor 191 Tagen“ statt „Vor 191T“  
  _Days are written out: “191 days ago” instead of “191d ago”_
- Die Batterien heißen so, wie du sie geschrieben hast („iPad“ statt „IPad“), und zeigen ihre eigenen Namen aus den Einstellungen  
  _Batteries are spelled the way you wrote them (“iPad”, not “IPad”) and show their own names from the settings_

## F108 — 2026-12-23

**Szenen: passende Symbole und Räume zuerst** · _Scenes: fitting symbols, rooms first_

### Geändert / Changed

- Szenen bekommen auch bei deutschen Namen ein passendes Symbol mit Farbe, zum Beispiel „Schlafen“, „Kochen“, „Heimkommen“ oder „Filmabend“  
  _Scenes get a fitting symbol and colour for German names too, and for more kinds such as cooking, leaving or coming home_
- Die Seite „Szenen“ zeigt zuerst die Räume mit ihren Szenen und darunter die letzte Aktivität. Eine eigene Reihenfolge bleibt  
  _The Scenes page shows the rooms with their scenes first and the recent activity below. Your own order stays_

### Behoben / Fixed

- Eigene Namen von Szenen stehen jetzt auch auf der Seite „Szenen“  
  _Your own names for scenes now show on the Scenes page, too_
- „Heute genutzt“ über der letzten Aktivität zählt nur noch die Szenen von heute. Eine nicht erreichbare Szene gilt nicht mehr als genutzt  
  _“Used today” above the recent activity counts only today’s scenes. An unavailable scene no longer counts as used_

## F107 — 2026-12-23

**Haustür: eigene Seite unter „Sicherheit“** · _Front door: a page of its own in “Security”_

### Neu / Added

- Kennt Home Assistant einen Türcontroller mit ESPHome, steht die Haustür auf „Sicherheit“ direkt unter dem Überblick, mit „Öffnen“. Ein Tipp auf die Zeile öffnet ihre Seite  
  _When Home Assistant knows a door controller running ESPHome, the front door is right below the overview in “Security”, with “Open”. Tapping the row opens its page_
- Die Seite zeigt das Bild der Klingel, ob verriegelt ist, wer zuletzt geöffnet und wann es geklingelt hat  
  _The page shows the doorbell picture, whether the door is locked, who opened it last and when the bell rang_
- Dort stellst du auch ein, wie hell Namensschild und Klingelknopf bei Dunkelheit leuchten. Admins sehen dazu den Zustand der Technik und starten den Controller neu  
  _It also sets how bright the name plate and the bell button are in the dark. Admins also see the state of the hardware and restart the controller_
- Ohne Türcontroller ändert sich nichts  
  _Without a door controller nothing changes_

## F106 — 2026-12-23

**Automationen: „heute ausgeführt“ zählt richtig** · _Automations: “ran today” counts correctly_

### Behoben / Fixed

- „Heute ausgeführt“ über der letzten Aktivität zählt alle Automationen, die heute gelaufen sind. Bisher zählte es die Zeilen der Liste, also höchstens 8 und auch solche von gestern  
  _“Ran today” above the recent activity counts every automation that ran today. Until now it counted the rows of the list, so 8 at most, including those from yesterday_

## F105 — 2026-12-23

**Rollläden in Grau** · _Blinds in grey_

### Geändert / Changed

- Im Detail eines Rollladens sind Symbol, Verlauf und Aktivität grau. Gelb steht für Licht, Orange für Heizen  
  _In a blind’s details the symbol, history and activity are grey. Yellow stands for light, orange for heating_

## F104 — 2026-12-23

**Einstellungen: Liste nicht mehr abgeschnitten** · _Settings: list no longer cut off_

### Behoben / Fixed

- In breiten Fenstern bleibt die Liste links stehen, wenn du die Seite daneben scrollst; vorher war sie unten mitten in einer Karte abgeschnitten  
  _In wide windows the list on the left stays in place while you scroll the page beside it; before, it was cut off at the bottom in the middle of a card_
- Titel und Suchfeld der Liste bleiben dabei lesbar  
  _The title and the search field of the list stay readable_

## F103 — 2026-12-23

**Pool: nicht erreichbare Pumpe** · _Pool: pump that cannot be reached_

### Geändert / Changed

- Der Pool-Modus heißt überall „Aus“, „Automatik“ und „Manuell“, in der Sprache der Oberfläche statt im Wortlaut aus Home Assistant  
  _The pool mode reads “Off”, “Automatic” and “Manual” everywhere, in the interface language instead of the wording from Home Assistant_

### Behoben / Fixed

- Antwortet die Poolpumpe nicht, steht dort „Nicht verfügbar“ statt „Aus“, mit dem Grund darunter  
  _When the pool pump does not respond, it says “Unavailable” instead of “Off”, with the reason below_
- „Manuell“ und die Schalter der Verwaltung sind so lange gesperrt; Modus, Filterzeit und Zeitplan gehen weiter  
  _“Manual” and the admin switches are locked until it is back; mode, filter time and schedule keep working_

## F102 — 2026-12-23

**Pool: Zeitplan zeigt sich richtig** · _Pool: the schedule shows correctly_

### Behoben / Fixed

- Der Pool-Zeitplan erscheint in der Minute, in der er schaltet, nicht mehr als ausgeschaltet  
  _The pool schedule no longer shows as off during the minute in which it switches_
- Ein Pool-Zeitplan ohne Zeiten kündigt keine „Nächste Aktion“ mehr an  
  _A pool schedule without times no longer announces a “Next action”_

## F101 — 2026-12-22

**Türen, Fenster und Schlösser ohne Verbindung** · _Doors, windows and locks without a connection_

### Behoben / Fixed

- Eine Tür oder ein Fenster ohne Verbindung galt als geschlossen. Jetzt steht dort gelb „Nicht erreichbar“, in der Übersicht, im Fenster „Türen & Fenster“, auf der Seite „Sicherheit“ und im Raum  
  _A door or window without a connection counted as closed. It now says “Not reachable” in amber, in the overview, the “Doors & windows” window, on the Security page and in the room_
- Ein Schloss ohne Verbindung heißt „Nicht erreichbar“ statt „Störung“. „Störung“ steht nur noch da, wenn ein Schloss klemmt  
  _A lock without a connection says “Not reachable” instead of “Fault”. “Fault” now only appears when a lock is jammed_

## F100 — 2026-12-22

**Eigene Gerätenamen überall** · _Your own device names everywhere_

### Behoben / Fixed

- Ein Name, den du in den Einstellungen vergeben hast, steht jetzt auch in den Fenstern der Übersicht, in Hinweisen, auf der Seite „Sicherheit“ und in Rückfragen wie „Haustür öffnen?“. Vorher stand dort der Name aus Home Assistant  
  _A name you set in the settings now also appears in the overview’s windows, in hints, on the Security page and in questions like “Open the front door?”. Before, the name from Home Assistant was shown there_

## F99 — 2026-12-22

**Einstellungen als kurze Liste mit Unterseiten** · _Settings as a short list with pages of their own_

### Neu / Added

- Oben steht, wer angemeldet ist, ob die Verbindung steht, wie viele Räume und Geräte es gibt und was neu ist. Die Suche findet jede Einstellung, „Gong“ führt zum Beispiel zur Klingel  
  _At the top you see who is signed in, whether the connection is up, how many rooms and devices there are and what is new. The search finds every setting, “chime” for example leads to the doorbell_
- Räume sortierst du durch Ziehen am Griff, das Auge blendet einen Raum aus  
  _Sort rooms by dragging the handle, the eye hides a room_

### Geändert / Changed

- Jede Zeile führt auf eine eigene Seite: Für dich, Zuhause und für Admins die Verwaltung. Auf dem iPad im Querformat und am Computer stehen Liste und Seite nebeneinander  
  _Every row opens a page of its own: For you, Home and, for admins, Administration. On an iPad in landscape and on a computer the list and the page stand side by side_
- Hell, Dunkel oder Automatisch wählt jedes Gerät selbst, ein Admin gibt es nicht mehr vor. Bisherige Geräte behalten ihr Aussehen, neue beginnen mit Automatisch  
  _Every device picks light, dark or automatic itself, an admin no longer sets it. Devices you already use keep their look, new ones start with automatic_
- Für die Akzentfarbe gibt es acht Farben statt eines Reglers, eine früher eingestellte eigene Farbe bleibt  
  _The accent colour has eight colours instead of a slider, a colour you set earlier stays_
- Der Schalter „Bearbeiten“ ist weg: Admins bearbeiten jede Seite über ihren Knopf „Bearbeiten“, nur dann erscheinen ausgeblendete Geräte. Die Seite „Geräte“ hat dafür jetzt auch einen  
  _The “Editing” switch is gone: admins edit every page with its own “Edit” button, and only then do hidden devices show. The Devices page now has one, too_

## F98 — 2026-12-22

**Sicherheit: „Alle entriegeln“ entfällt** · _Security: no more “Unlock all”_

### Geändert / Changed

- Der Knopf „Alle entriegeln“ auf der Seite „Sicherheit“ ist weg, weil er auch einen Türöffner ausgelöst hätte. Einzelne Schlösser entriegelst du wie bisher in der Liste, mit Rückfrage; „Alle verriegeln“ bleibt  
  _The “Unlock all” button on the Security page is gone, because it would also have triggered a door opener. Single locks are still unlocked in the list, with a confirmation; “Lock all” stays_

## F97 — 2026-12-22

**Klingeln in der Kamera-Zeitleiste** · _Doorbell presses on the camera timeline_

### Neu / Added

- Jedes Klingeln ist in Sentinel ein eigenes Ereignis „Klingel“ mit Glocke und Bild. Es steht in der Zeitleiste und in der Ereignisliste der Klingelkamera ganz vorn und hat einen eigenen Filter. Die Wiedergabe beginnt 10 Sekunden vor dem Klingeln  
  _Every doorbell press is its own Sentinel event "Doorbell" with a bell and a picture. It sits first on the doorbell camera's timeline and in its event list and has its own filter. Playback starts 10 seconds before the press_

## F96 — 2026-12-22

**Klingel auf Lautsprechern** · _Doorbell on speakers_

### Neu / Added

- Unter Einstellungen → Klingel wählen Admins Lautsprecher (Sonos und andere, die Durchsagen können) und eine Lautstärke. HAPulse richtet dafür eine Automation in Home Assistant ein: beim Klingeln spielt der Gong als Durchsage, auch wenn kein HAPulse offen ist, und laufende Musik geht danach weiter  
  _Under Settings → Doorbell admins pick speakers (Sonos and others that can announce) and a volume. HAPulse sets up an automation in Home Assistant for it: when someone rings, the chime plays as an announcement even when no HAPulse is open, and music carries on afterwards_

## F95 — 2026-12-22

**Kamera-Ereignisse öffnen ohne Hänger** · _Camera events open without a hang_

### Behoben / Fixed

- Ein Kamera-Ereignis oder eine Kamera bleibt beim Öffnen nicht mehr gelegentlich 12 Sekunden beim Laden stehen  
  _Opening a camera event or a camera no longer sometimes stays on loading for 12 seconds_

## F94 — 2026-12-22

**Klingel: Ton an einer Stelle** · _Doorbell: sound in one place_

### Neu / Added

- Admins stellen unter Einstellungen → Klingel ein, wo es klingelt: den Gong der Klingel (Reolink Chime) an oder aus, seine Lautstärke und „Anhören“, den Gong auf Wand-Displays mit Lautstärke und den Gong auf Handys und Computern  
  _Under Settings → Doorbell admins set where it rings: the doorbell’s own chime (Reolink Chime) on or off, its volume and “Play”, the chime on wall displays with a volume, and the chime on phones and computers_

### Geändert / Changed

- Das Klingelfenster erscheint auf jedem Gerät, auf dem HAPulse offen ist; „Bei Klingeln anzeigen“ am Gerät entfällt, nur „Wand-Display“ bleibt  
  _The doorbell window appears on every device with HAPulse open; “Show when someone rings” per device is gone, only “Wall display” stays_

## F93 — 2026-12-22

**Assistent: Freigabe nach Serverfehler** · _Assistant: approval after a server error_

### Behoben / Fixed

- Nach einem Serverfehler beim Freigeben fragt der Chat erst beim Assistenten nach, wie die Änderung ausgegangen ist, statt „Freigeben“ wieder anzubieten  
  _After a server error while approving, the chat first asks the assistant how the change ended instead of offering “Approve” again_
- Eine ausgeführte Änderung gilt nicht mehr als fehlgeschlagen, wenn danach nur das Protokoll nicht geschrieben werden kann  
  _A change that ran no longer counts as failed when only its log entry cannot be written afterwards_

## F92 — 2026-12-21

**Energiewerte immer in kWh** · _Energy values always in kWh_

### Behoben / Fixed

- Zähler, die in Wh messen, erscheinen auf der Energie-Seite und in den Karten nicht mehr tausendfach zu groß, auch die Kosten stimmen dann  
  _Meters that count in Wh no longer show 1000 times too large on the energy page and cards, and their costs are right too_

## F91 — 2026-12-19

**Klingel weckt das Wandtablet** · _The doorbell wakes the wall tablet_

### Neu / Added

- Beim Klingeln beendet HAPulse im Fully Kiosk Browser den Bildschirmschoner, damit das Klingelbild zu sehen ist  
  _When it rings, HAPulse ends the screensaver of the Fully Kiosk Browser so the ring window can be seen_
- Der Gong klingt dort auch ohne vorheriges Antippen  
  _The chime sounds there without a tap first_

## F90 — 2026-12-19

**Flüssiger auf Wandtablets** · _Smoother on wall tablets_

### Geändert / Changed

- Scrollen, Menüs und Seitenwechsel stocken auf schwachen Geräten deutlich weniger: Kleine Änderungen berechnen nicht mehr die ganze Seite neu  
  _Scrolling, menus and page changes stutter far less on slow devices: small changes no longer restyle the whole page_
- Meldungen aus Home Assistant machen auf der Übersicht weniger Arbeit  
  _Updates from Home Assistant cause less work on the overview_

## F89 — 2026-12-19

**Türklingel** · _Doorbell_

### Neu / Added

- Wenn es klingelt, zeigt HAPulse auf jedem offenen Gerät das Bild der Tür wie einen eingehenden Anruf, mit Gong und runden Knöpfen für Antworten (Schnellantworten der Klingel), Öffnen und Schließen  
  _When the doorbell rings, HAPulse shows the picture of the door on every open device like an incoming call, with a chime and round buttons to reply (the doorbell’s quick replies), open and close_
- Hat die Tür ein Schloss in Home Assistant, öffnet „Öffnen“ sie nach einer Rückfrage  
  _If the door has a lock in Home Assistant, “Open” unlocks it after a confirmation_
- Verpasste Klingeln stehen mit Bild unter „Hinweise“, die Klingeln der letzten Tage in einer Liste mit Bildern, von dort direkt zur Aufnahme  
  _Missed rings show with a picture under “Hints”, the rings of the last days in a list with pictures, from there straight to the recording_
- HAPulse findet Klingeln in Home Assistant und die passende Kamera selbst; Admins schalten sie unter Einstellungen → Klingel nur noch ein oder aus  
  _HAPulse finds doorbells in Home Assistant and the matching camera by itself; admins only switch them on or off under Settings → Doorbell_
- Einstellungen → Dieses Gerät → Wand-Display: der Bildschirm bleibt an und beim Klingeln läuft das Live-Bild sofort (für Wand-iPads)  
  _Settings → This device → Wall display: the screen stays on and the live picture starts at once when someone rings (for wall iPads)_

## F88 — 2026-12-17

**Nur noch Glas** · _Glass only_

### Geändert / Changed

- Den Stil „Klassisch“ gibt es nicht mehr: HAPulse zeigt immer Glas, auch beim allerersten Start auf einem neuen Gerät  
  _The “Classic” style is gone: HAPulse always shows Glass, even on the very first start on a new device_
- Unter Einstellungen → Darstellung fallen die Zeile „Stil“ und die Farbwelten weg; Glas-Stärke, „Transparenz reduzieren“, Hell/Dunkel und die Akzentfarbe bleiben  
  _Settings → Appearance no longer has the “Style” row and the colour themes; glass strength, “Reduce transparency”, light/dark and the accent colour stay_

## F87 — 2026-12-16

**Verlauf der Batterie** · _Battery history_

### Neu / Added

- Im Fenster „Details“ der Batterie zeigt „Verlauf“ den Ladezustand der letzten 24 Stunden oder 7 Tage und darunter, wann sie geladen, entladen und geruht hat, mit Uhrzeit und „Reserve erreicht“  
  _In the battery’s “Details” window, “History” shows the charge over the last 24 hours or 7 days and, below it, when it charged, discharged and rested, with the time and “Reserve reached”_

## F86 — 2026-12-03

**Assistent schlägt Änderungen vor** · _Assistant proposes changes_

### Neu / Added

- Der Assistent kann Licht, Heizung, Rollläden, Helfer, Skripte und Automationen ändern, aber nur als Vorschlag: Erst wenn du auf „Freigeben“ tippst, wird er ausgeführt, vorher sichert der Dienst den jetzigen Stand  
  _The assistant can change lights, heating, covers, helpers, scripts and automations, but only as a proposal: it runs once you tap “Approve”, after the service has saved the current state_
- Schlösser, Alarmanlage, Garagentore und Löschen bleiben im Chat gesperrt  
  _Locks, the alarm, garage doors and deleting stay blocked in the chat_

## F85 — 2026-12-03

**Zustände ohne englische Wörter** · _States without English words_

### Behoben / Fixed

- Alarm, Schlösser und Rollläden zeigen ihren Zustand in deiner Sprache, auch solange die Wörter von Home Assistant noch laden  
  _Alarm, locks and covers show their state in your language, also while the words from Home Assistant are still loading_
- Lichtfenster: Helligkeit als „16 %“ wie auf den Kacheln  
  _Lights window: brightness as “16 %” like on the tiles_

## F84 — 2026-12-03

**Haus-Assistent** · _House assistant_

### Neu / Added

- Neue Seite „Assistent“: Fragen zum Haus stellen, die Antwort kommt live aus Home Assistant (Werte, Verläufe, Logbücher, Automationen). Der Assistent liest nur und schaltet nichts  
  _New page “Assistant”: ask questions about the house, answered live from Home Assistant (values, history, logbooks, automations). The assistant only reads and never switches anything_

## F83 — 2026-11-28

**Ereignisse starten am Anfang** · _Events start at the beginning_

### Behoben / Fixed

- Kameras: Beim Öffnen eines Ereignisses steht die Zeit, bis das Bild da ist, und das Ereignis beginnt am Anfang statt mittendrin (langsame Verbindung)  
  _Cameras: when an event is opened the time stands until the picture is there, and the event starts at its beginning instead of in the middle (slow connection)_

## F82 — 2026-11-25

**Kamerabilder ohne Flackern** · _Camera pictures without flicker_

### Behoben / Fixed

- Die Kamerakacheln wechseln ihr Standbild ohne schwarzes Aufblitzen: Das nächste Bild lädt verdeckt und erscheint erst, wenn es fertig ist (Safari)  
  _Camera tiles change their snapshot without a black flash: the next picture loads hidden and shows only once it is ready (Safari)_

## F81 — 2026-11-25

**Übersicht ohne Leerraum** · _Overview without empty space_

### Geändert / Changed

- Glas, ab 900 px: Jede Karte der Übersicht ist so hoch wie ihr Inhalt, die nächste rückt direkt darunter nach; Reihenfolge und Breiten bleiben  
  _Glas, from 900 px: every overview card is as tall as its content and the next one closes up below it; order and widths stay_
- Glas: Leere Bereiche (keine Lieblingsszenen, keine aktiven Geräte) sind ausgeblendet, im Bearbeiten-Modus bleiben sie sichtbar  
  _Glas: empty sections (no favourite scenes, no active devices) are hidden; they stay visible in edit mode_

## F80 — 2026-11-24

**Akku: Uhrzeit mit Tag** · _Battery: time with its day_

### Geändert / Changed

- Die Akku-Karte und das Akku-Fenster schreiben „Uhr“ hinter die Zeit und sagen „morgen“, wenn der Akku erst am nächsten Tag die Reserve erreicht, z. B. „reicht bis morgen ca. 8:00 Uhr“  
  _The battery card and window say “tomorrow” when the battery reaches its reserve only on the next day, e.g. “lasts until about 8:00 AM tomorrow”_

## F79 — 2026-11-24

**Pool: Feinschliff am Handy** · _Pool: phone polish_

### Behoben / Fixed

- Glas am Handy: Die Plus-Knöpfe neben dem Ring der Pool-Karten ragen nicht mehr über den Rand  
  _Glas on phones: the plus buttons next to the ring of the pool cards no longer reach past the edge_
- Die Uhrzeit bei „Fertig bis“ bricht nicht mehr in zwei Zeilen um, z. B. „08:00 PM“  
  _The “Done by” time no longer wraps onto two lines, e.g. “08:00 PM”_

## F78 — 2026-11-23

**Pool: Filterzeit und Akku** · _Pool: filter time and battery_

### Neu / Added

- Neue Karte „Filterzeit“ auf der Pool-Seite: Laufzeit heute gegen das Tagesziel, was noch fehlt und wann die Pumpe spätestens startet; Ziel und „Fertig bis“ lassen sich einstellen  
  _New “Filter time” card on the pool page: today’s runtime against the daily target, what is left and when the pump starts at the latest; the target and “Done by” can be set_
- Neue Karte „Sonne & Akku“: Ladestand des Akkus, ab wann die Pumpe bei vollem Akku läuft und wann sie wieder aufhört, dazu die Sonnenschwelle  
  _New “Sun & battery” card: the battery’s charge, from when the pump runs on a full battery and when it stops again, plus the sun threshold_
- Läuft die Pumpe im Modus Automatik, zeigt die Kopfkarte den Grund, z. B. „Grund: Akku voll“  
  _When the pump runs in automatic mode, the header card shows why, e.g. “Reason: Battery full”_

### Geändert / Changed

- Das Pool-Fenster zeigt Filterzeit und Ladestand statt Solarleistung und Laufzeit; die Sonnenleistung kommt vom Akku  
  _The pool window shows the filter time and the battery’s charge instead of solar power and runtime; the sun power comes from the battery_
- Die Pool-Seite zeigt vorn nur noch, was man im Alltag einstellt: „Sonne & Akku“ und der Zeitplan öffnen sich über „Details“ oben in der Karte „Filterzeit“  
  _The pool page now shows up front only what you set day to day: “Sun & battery” and the schedule open from “Details” at the top of the “Filter time” card_

## F77 — 2026-11-19

**Energie: „Jetzt“ als Haus** · _Energy: “Now” as a house_

### Geändert / Changed

- Im Stil Glas zeigt die Karte „Jetzt“ ein kleines Haus-Modell: Solarmodule auf dem Dach, Akku und Strommast daneben; die Leitungen leuchten in der Farbe, woher der Strom kommt, und Punkte laufen in seine Richtung  
  _In the Glas style the “Now” card shows a small house model: solar panels on the roof, battery and power pole beside it; the wires light up in the colour of where the power comes from, and dots move the way it flows_

## F76 — 2026-11-19

**Akku: Leistung auf der Karte** · _Battery: power on the card_

### Geändert / Changed

- Die Karte „Batterie“ zeigt beim Laden und Entladen auch die Leistung, z. B. „Lädt · 130 W“  
  _The “Battery” card also shows the power while charging or discharging, e.g. “Charging · 130 W”_
- „Voll um …“ steht nur noch, wenn der Akku heute noch voll wird; Solarstrom endet am Abend, eine Zeit für morgen wäre geraten  
  _“Full at …” only shows when the battery fills up today; solar power stops in the evening, so a time tomorrow would be a guess_

## F75 — 2026-11-18

**Akku: Fenster mit Modus, Ladebereich und Steuerung** · _Battery: window with mode, charge range and control_

### Neu / Added

- Die Karte „Batterie“ der Energie-Seite hat oben „Details“: ein Fenster mit dem Zustand jetzt, dem Modus (Automatisch oder Manuell, je mit einem Satz, was er tut) und dem Ladebereich mit „Laden bis“, Reserve und der nutzbaren Energie  
  _The energy page’s “Battery” card has “Details” at the top: a window with the state now, the mode (Automatic or Manual, each with a line on what it does) and the charge range with “Charge up to”, the reserve and the usable energy_
- Dort lassen sich Modus, „Laden bis“ und Reserve auch einstellen (Regler wie in iOS, ✓ speichert); ein neuer Modus fragt vorher, denn Home Assistant übernimmt dann die Steuerung von der App der Batterie  
  _The mode, “Charge up to” and the reserve can be set there too (sliders like in iOS, ✓ saves); a new mode asks first, since Home Assistant then takes over control from the battery’s app_
- Bei „Manuell“ steuert HAPulse die Batterie selbst: dauerhaft (Ruhen, Laden oder Entladen mit einer Leistung) oder nach einem täglichen Zeitplan, den Home Assistant schaltet; die Zeiten stellt man am 24-Stunden-Ring ein wie beim Heizplan, Laden grün, Entladen orange  
  _With “Manual” HAPulse steers the battery itself: permanently (idle, charge or discharge with a power) or on a daily schedule that Home Assistant switches; the times are set on the 24-hour ring like the heating plan’s, charging green, discharging orange_
- Beim Entladen sagt das Fenster, dass ohne Strommesser ins Netz geht, was das Haus nicht verbraucht, beim Laden, dass auch Strom aus dem Netz kommt  
  _When discharging the window says that without a power meter whatever the house does not use goes into the grid, when charging that power also comes from the grid_
- Hat die Batterie die laufende Zeit des Zeitplans nicht übernommen, sagen es Karte und Fenster, mit „Erneut senden“  
  _If the battery has not taken the schedule’s current time, the card and the window say so, with “Send again”_

### Geändert / Changed

- Das Diagramm „Ladezustand heute“ füllt die Karte bis unten, auch neben einer höheren Karte  
  _The “Charge today” chart fills the card to the bottom, also beside a taller card_

## F74 — 2026-11-18

**Akku: Ladegrenze, Reserve und Modus** · _Battery: charge limit, reserve and mode_

### Neu / Added

- Ist der Heimakku über eine bekannte Integration eingebunden (bisher „AECC Battery“), zeigt die Karte „Akku“ der Energie-Seite unter dem Zustand Modus, Ladegrenze und Reserve, im Diagramm „Ladezustand heute“ eine Linie für die Reserve und beim Entladen „reicht bis ca.“  
  _When the home battery comes from a known integration (so far “AECC Battery”), the energy page’s “Battery” card shows its mode, charge limit and reserve under the state, a line for the reserve in the “Charge today” chart and “lasts until about” while discharging_

### Geändert / Changed

- „Voll“ gilt dann ab der Ladegrenze des Akkus statt erst bei 100 %, und „voll um ca.“ rechnet bis dorthin; an der Reserve steht „Reserve erreicht“, auch in der Akku-Zeile der Übersicht  
  _“Full” then means the battery’s charge limit instead of 100 %, and “full at about” counts to it; at the reserve it says “Reserve reached”, also in the overview’s battery line_

## F73 — 2026-11-12

**Luftentfeuchter nach Raum benannt** · _Dehumidifiers named by room_

### Geändert / Changed

- Die Luftentfeuchter in der Karte „Klima“ der Übersicht heißen wie ihr Raum („Bad“ statt „Luftentfeuchter Bad“), so wie die Thermostate darüber; stehen in einem Raum mehrere, behalten sie ihre eigenen Namen  
  _The dehumidifiers in the overview’s “Climate” card are named after their room (“Bathroom” instead of “Dehumidifier Bathroom”), like the thermostats above; several in one room keep their own names_

## F72 — 2026-11-12

**Luftentfeuchter in der Übersicht** · _Dehumidifiers on the overview_

### Neu / Added

- Die Karte „Klima“ der Übersicht zeigt unter den Thermostaten die Luftentfeuchter: je Gerät, was es gerade tut („Entfeuchtung“, „Leerlauf“ oder „Aus“), und die aktuelle Luftfeuchte; ein Tipp öffnet das Gerät mit Ziel-Luftfeuchte, Ein und Aus. „Klima – Alle anzeigen“ zeigt sie nach den Thermostaten  
  _The overview’s “Climate” card lists the dehumidifiers under the thermostats: what each device is doing (“Drying”, “Idle” or “Off”) and the current humidity; a tap opens the device with its target humidity, On and Off. “Climate – See All” shows them after the thermostats_

## F71 — 2026-11-12

**Luftentfeuchter im Raum** · _Dehumidifiers in the room_

### Neu / Added

- Luftentfeuchter und Luftbefeuchter stehen auf der Raumseite unter „Klima“ als eigene Karte, in beiden Stilen: was das Gerät gerade tut („Entfeuchtung“ oder „Leerlauf“, wenn es trocken genug ist), die aktuelle und die Ziel-Luftfeuchte mit − und + sowie Ein und Aus  
  _Dehumidifiers and humidifiers have their own card under “Climate” on the room page, in both styles: what the device is doing (“Drying”, or “Idle” when the room is dry enough), the current and the target humidity with − and +, and On and Off_

## F70 — 2026-11-04

**Heizplan unter „Klima – Alle anzeigen“** · _Heating plan in “Climate – See All”_

### Neu / Added

- Auf der Übersicht zeigt „Klima – Alle anzeigen“ unter jedem Thermostat mit Heizplan eine schmale Zeile: was gerade gilt und bis wann, darunter der heutige Tag als Balken; ein Tipp öffnet den Heizplan des Raums  
  _On the overview, “Climate – See All” shows a slim row under every thermostat with a heating plan: what holds now and until when, today as a bar under it; a tap opens the room’s heating plan_

## F69 — 2026-10-28

**Raumtemperatur aus der richtigen Quelle** · _Room temperature from the right source_

### Neu / Added

- Für Administratoren: Auf der Raumseite im Bearbeiten-Modus lässt sich wählen, woher die Raumtemperatur kommt, „Automatisch“ oder ein bestimmter Temperatursensor bzw. ein Thermostat des Raums  
  _For administrators: on the room page in edit mode you can choose where the room temperature comes from, “Automatic” or a specific temperature sensor or thermostat of the room_

### Behoben / Fixed

- Mit gewählter Quelle zeigen Raumkacheln, der Raum oben auf der Übersicht und der Raumseite sowie die Klima-Karte deren Wert, etwa das Thermostat statt des Backofens in der Küche  
  _With a chosen source, the room tiles, the room at the top of the overview and the room page and the climate card show its value, for example the thermostat instead of the oven in the kitchen_

## F68 — 2026-10-26

**Systemmonitor: klare Namen, eine Liste** · _System monitor: clear names, one list_

### Geändert / Changed

- Die Werte im Systemmonitor heißen ohne den Gerätenamen davor, also „Prozessornutzung“ statt „System Monitor Prozessornutzung“, in beiden Stilen  
  _The system monitor’s values are named without the device name in front, “Processor use” instead of “System Monitor Processor use”, in both styles_
- In Glas ist der Systemmonitor eine Liste wie die Batterien daneben, ohne Kacheln und Zwischentitel; Speichergrößen stehen in GB statt MiB  
  _In Glass the system monitor is a list like the batteries beside it, without tiles and group titles; sizes are shown in GB instead of MiB_

## F67 — 2026-10-26

**Pool-Zeitplan: Überschrift über der Karte** · _Pool schedule: title above the card_

### Geändert / Changed

- In Glas steht „Zeitplan“ auf der Pool-Seite jetzt wie die anderen Überschriften über der Karte; der Schalter ist die erste Zeile in der Karte („Zeitplan aktiv“)  
  _In Glass, “Schedule” on the pool page now stands above its card like the other titles; the switch is the first row inside the card (“Schedule on”)_

## F66 — 2026-10-25

**Pool-Zeiten wie im Heizplan** · _Pool times like the heating plan_

### Geändert / Changed

- Die Zeiten des Pool-Zeitplans stellt man jetzt so ein wie die Zeiten im Heizplan: die Tage als runde Knöpfe, ein 24-Stunden-Ring zum Ziehen und „An ab“ / „Aus ab“ für jede Laufzeit  
  _The pool schedule’s times are now set like the times of a heating plan: the days as round buttons, a 24-hour ring to drag and “On from” / “Off from” for each run_
- Laufzeiten, die aneinanderstoßen, werden beim Speichern zu einer; höchstens 10 Laufzeiten am Tag  
  _Runs that touch become one when saved; at most 10 runs a day_
- In Glas ist das ein Fenster mit × und ✓, in Klassisch ein Dialog mit Abbrechen und „Zeitplan speichern“  
  _In Glass it is a window with × and ✓, in Classic a dialog with Cancel and “Save schedule”_
- Die Karte „Zeitplan“ zeigt die Laufzeit pro Tag in Stunden und Minuten statt als Dezimalzahl  
  _The “Schedule” card shows the run time per day in hours and minutes instead of a decimal number_

## F65 — 2026-10-25

**Große Fenster wieder mit Abstand oben** · _Large windows with their gap at the top again_

### Geändert / Changed

- Große Fenster in Glas beginnen wieder mit etwas Abstand unter dem oberen Rand, wie vor F63; der runde Zurück-Knopf bleibt  
  _Large windows in Glass start a little below the top edge again, as before F63; the round back button stays_

## F64 — 2026-10-25

**Heizplan per Knopf einrichten** · _Set up a heating plan with one button_

### Neu / Added

- Für Administratoren: Hat ein Raum ein Thermostat, aber keinen Heizplan, steht unter „Klima“ die Karte „Heizplan einrichten“, und die Übersicht zeigt den Hinweis „Heizplan fehlt“  
  _For administrators: when a room has a thermostat but no heating plan, “Climate” shows the card “Set up heating plan” and the overview shows the hint “Heating plan missing”_
- „Einrichten“ legt in Home Assistant die Automation, den Zeitplan und die Temperaturen Komfort und Eco an, mit Bereich, Label und Kategorie wie in den übrigen Räumen; Thermostate und Fenster sind wählbar, ein Gerät, das auch kühlen kann, ist nicht vorgewählt  
  _“Set up” creates the automation, the schedule and the comfort and eco temperatures in Home Assistant, with area, label and category as in the other rooms; thermostats and windows can be chosen, a device that can also cool is not chosen in advance_
- „Nicht einrichten“ merkt sich, dass der Raum keinen Plan haben soll, und nimmt den Hinweis weg; „Doch einrichten“ macht das rückgängig  
  _“Don’t set up” remembers that the room should have no plan and removes the hint; “Set up anyway” undoes it_
- Fehlt in Home Assistant etwas für die Einrichtung, nennt das Fenster es vorher; bricht sie ab, macht ein neuer Versuch dort weiter, ohne etwas doppelt anzulegen  
  _When Home Assistant lacks something for the setup, the window says so first; when a setup stops, trying again continues there without creating anything twice_

## F63 — 2026-10-25

**Fenster in Glas wie in iOS 26** · _Windows in Glass like in iOS 26_

### Geändert / Changed

- Eine Seite in einem Fenster (etwa die Zeiten im Heizplan, „Entriegeln?“ oder „Garage öffnen?“) geht mit einem runden Zurück-Knopf zurück, so wie das × ein Fenster schließt  
  _A page in a window (such as the times of a heating plan, “Unlock?” or “Open garage?”) goes back with a round back button, the way the × closes a window_
- Ein großes Fenster reicht bis knapp unter den oberen Rand; der Kopf der Seite dahinter mit seinem Zurück-Knopf ist nicht mehr zu sehen  
  _A large window reaches just below the top edge; the head of the page behind it with its back button no longer shows_
- Die Zeiten im Heizplan zeigen nur noch die Tage als Titel, ohne „Heizplan · Raum“ darunter  
  _The times of a heating plan show only the days as their title, without “Heating plan · room” below_

## F62 — 2026-10-24

**Komfortzeiten im Heizplan ändern** · _Change the comfort times of a heating plan_

### Neu / Added

- Im Fenster „Zeitplan und Temperaturen“ öffnet ein Tipp auf eine Gruppe von Tagen ihre Zeiten: Tage wählen, am 24-Stunden-Ring ziehen oder die Uhrzeit eintippen, in Schritten von 5 Minuten  
  _In the window “Schedule and temperatures” a tap on a group of days opens its times: choose the days, drag on the 24-hour ring or type the time, in steps of 5 minutes_
- Eine zweite Zeit am Tag hinzufügen, eine Zeit entfernen oder alle Zeiten der gewählten Tage löschen; „Zeiten für weitere Tage“ legt Zeiten für Tage ohne Komfortzeit an  
  _Add a second time of the day, remove a time or delete all times of the chosen days; “Times for other days” sets times for days without a comfort time_
- Der Haken speichert die Zeiten sofort in Home Assistant, auch ohne Administratorrechte; nimmt Home Assistant sie nicht an, bleibt die Seite offen mit „Erneut versuchen“  
  _The check mark saves the times in Home Assistant at once, also without administrator rights; when Home Assistant does not take them, the page stays open with “Try again”_

## F61 — 2026-10-24

**Heizplan in jedem Raum** · _Heating plan in every room_

### Neu / Added

- In Räumen mit Heizplan steht unter „Klima“ die Karte „Heizplan“: was gerade gilt und bis wann, der heutige Tag als Balken mit den Komfortzeiten, Komfort- und Eco-Temperatur und ein Schalter für den Plan  
  _Rooms with a heating plan show the card “Heating plan” under “Climate”: what applies now and until when, today as a bar with the comfort times, the comfort and eco temperatures and a switch for the plan_
- „Zeitplan und Temperaturen“ öffnet ein Fenster mit dem Schalter, Komfort und Eco zum Einstellen und den Komfortzeiten, nach gleichen Tagen gruppiert  
  _“Schedule and temperatures” opens a window with the switch, comfort and eco to set and the comfort times grouped by equal days_
- Ausschalten fragt vorher, denn dann sind auch Fenster- und Frostschutz des Raums aus; die Karte sagt, wenn ein Fenster offen ist oder das Thermostat dem Plan nicht folgt  
  _Switching off asks first, as the room’s window and frost protection are off then too; the card says when a window is open or the thermostat does not follow the plan_
- Alle Benutzer können das bedienen, auch ohne Administratorrechte in Home Assistant  
  _Every user can do this, also without administrator rights in Home Assistant_

## F60 — 2026-10-24

**Automationen nach den Kategorien aus Home Assistant** · _Automations grouped by Home Assistant’s categories_

### Geändert / Changed

- Die Gruppen unter Automationen tragen die Kategorie, die eine Automation in Home Assistant hat, wie dessen eigene Automationsliste; Automationen ohne Kategorie bleiben nach dem ersten Wort ihres Namens gruppiert  
  _The groups on the automations page carry the category an automation has in Home Assistant, like its own automation list; automations without a category stay grouped by the first word of their name_
- Eine Gruppe, die dadurch einen neuen Namen bekommt, steht einmalig wieder sichtbar an ihrem Standardplatz, auch wenn sie vorher ausgeblendet oder verschoben war; ebenso nach dem Umbenennen einer Kategorie in Home Assistant  
  _A group that gets a new name this way shows up once more at its default place, even if it was hidden or moved before; the same after renaming a category in Home Assistant_

## F59 — 2026-10-24

**Thermostat in der Raumkarte zählt jeden Tipp** · _Thermostat in the room card counts every tap_

### Behoben / Fixed

- Plus und Minus an der Thermostat-Pille der Raumkarte zählen jeden Tipp und zeigen den neuen Wert sofort, wie die Klima-Karte; vorher schickten schnelle Tipps immer denselben Wert, bis das Thermostat geantwortet hatte  
  _Plus and minus on the room card’s thermostat pill count every tap and show the new value at once, like the climate card; quick taps used to send the same value until the thermostat had answered_
- Die Pille hält Schrittweite, Mindest- und Höchstwert des Thermostats ein und ist gesperrt, wenn es keine einzelne Solltemperatur meldet (etwa im Bereichsmodus)  
  _The pill keeps to the thermostat’s step, minimum and maximum and is disabled when it reports no single target temperature (e.g. in range mode)_

## F58 — 2026-10-23

**Pool: aufgeräumt auf breiten Bildschirmen** · _Pool: tidy on wide screens_

### Geändert / Changed

- Die Karte „Solar-Automatik“ steht in einer schmalen Spalte mittig untereinander wie „Manueller Betrieb“, statt mit leerer rechter Hälfte  
  _The card “Solar automation” stacks centred in a narrow column like “Manual run”, instead of leaving its right half empty_
- „Laufzeit pro Tag“ ist auf Tablet und Desktop zwei Spalten breit, auf sehr breiten Bildschirmen der Rest der Zeile; im Stil Glas steht der Wert des Tages groß oben in der Karte  
  _“Runtime per day” is two columns wide on tablet and desktop, the rest of the row on very wide screens; in Glass the day’s value stands large at the top of the card_

## F57 — 2026-10-22

**Energie: Balken stehen wieder unten** · _Energy: bars stand on the base again_

### Behoben / Fixed

- Die Balken der Karten „Verbrauch“ und „Solar“ füllen ihre Spalte auch bei kleinen Werten unter 1 kWh und schweben nicht mehr über der Grundlinie  
  _The bars of the cards “Consumption” and “Solar” fill their column also for small values below 1 kWh and no longer float above the base line_

## F56 — 2026-10-21

**Energie: jetzt und Batterie** · _Energy: now and battery_

### Neu / Added

- Die Karte „Jetzt“ sagt in einem Satz, was gerade passiert, und zeigt den Fluss von Solar, Batterie und Netz zum Haus, zur Batterie und ins Netz  
  _The card “Now” says in one sentence what is happening and shows the flow from solar, battery and grid to the home, the battery and the grid_
- Die Karte „Batterie“ zeigt den Ladezustand, ob sie lädt oder entlädt, wann sie ungefähr voll ist und den Ladezustand des Tages  
  _The card “Battery” shows the charge, whether it charges or discharges, when it will be about full and the charge of the day_
- Die Energiekarte der Übersicht rechnet ihre Balken wie die Energieseite, zeigt die Batterie als Teil der Balken und darunter ihren Ladezustand  
  _The overview’s energy card computes its bars like the energy page, shows the battery as part of the bars and its charge below them_

## F55 — 2026-10-21

**Energie: Verbrauch nach Herkunft, Solar nach Ziel** · _Energy: consumption by origin, solar by destination_

### Geändert / Changed

- Die Karte „Verbrauch“ ersetzt „Quellen“: wie viel Prozent aus eigenem Strom kamen, die Anteile Solar, Batterie und Netz und die Balken nach Herkunft  
  _The card “Consumption” replaces “Sources”: how much came from your own power, the shares of solar, battery and grid and the bars by origin_
- Die Karte „Solar“ zeigt, wie viel Prozent selbst genutzt wurden und wohin der Solarstrom ging (Haus, Batterie, Netz), auch je Stunde  
  _The card “Solar” shows how much was used yourself and where the solar power went (home, battery, grid), also per hour_
- Der Kopf der Energieseite vergleicht mit dem Vorzeitraum, zeigt die Batterie als Paar geladen und entladen und in Glas den PV-Ertrag unter dem Hausverbrauch  
  _The head of the energy page compares with the period before, shows the battery as a pair charged and discharged and, in Glas, the solar yield below the home consumption_

## F54 — 2026-10-21

**Energie: Netzkosten mit Einspeisevergütung** · _Energy: grid cost with feed-in compensation_

### Behoben / Fixed

- Die Netzkosten ziehen die Einspeisevergütung auch im aktuellen Format der Home-Assistant-Energieeinstellungen ab  
  _The grid cost subtracts the feed-in compensation also in the current format of the Home Assistant energy settings_

## F53 — 2026-10-19

**Kameras: Zeitanzeige beim Spulen** · _Cameras: time display while scrubbing_

### Behoben / Fixed

- Beim schnellen Spulen durch Aufnahmen, vor allem rückwärts, springt die Zeitanzeige nicht mehr vor und zurück  
  _When scrubbing quickly through recordings, above all backwards, the time display no longer jumps back and forth_

## F52 — 2026-10-19

**Kameras: Sprünge in kurze Aufnahmelücken** · _Cameras: jumps into short recording gaps_

### Behoben / Fixed

- Ein Sprung in eine der kurzen Lücken zwischen zwei Aufnahmen spielt ab der nächsten Aufnahme, statt „Keine Aufnahme“ zu zeigen  
  _A jump into one of the short gaps between two recordings plays from the next recording instead of showing "No recording"_
- Die Ersatz-Wiedergabe von Aufnahmen (wenn die normale nicht verfügbar ist) bleibt beim Start nicht mehr gelegentlich stehen  
  _The fallback playback of recordings (when the normal one is unavailable) no longer occasionally freezes at the start_

## F51 — 2026-10-18

**Ereignisse der letzten 24 Stunden** · _Events of the last 24 hours_

### Geändert / Changed

- Glas: Die NVR-Karte auf der Übersicht zeigt in der Bilderreihe alle Ereignisse der letzten 24 Stunden statt nur der letzten vier  
  _Glass: the NVR card on the overview shows every event of the last 24 hours in its row of pictures instead of only the latest four_
- Die Ereignis-Leiste auf der Sicherheitsseite zeigt ebenfalls alle Ereignisse der letzten 24 Stunden statt der letzten 20  
  _The event strip on the Security page also shows every event of the last 24 hours instead of the latest 20_
- Auch an Tagen mit mehr als 200 Ereignissen reichen die Ereignisse bis 24 Stunden zurück (mit dem aktuellen Sentinel)  
  _Even on days with more than 200 events the events reach back 24 hours (with the current Sentinel)_

## F50 — 2026-10-18

**Ereignis ohne Zurückspringen** · _Events without the jump back_

### Behoben / Fixed

- Kamera: Nach dem Tippen auf ein Ereignis zeigt das Standbild schon den Moment, an dem die Wiedergabe beginnt. Das Video springt beim Start nicht mehr ein paar Sekunden zurück  
  _Camera: after tapping an event the still picture already shows the moment the playback starts. The video no longer jumps back a few seconds when it starts_

## F49 — 2026-10-15

**Kamera ohne Seitenleiste** · _Camera without the sidebar_

### Geändert / Changed

- Glas: Auf dem Computer und dem iPad quer verschwindet die helle Seitenleiste, solange eine Kamera offen ist. Die Seite ist durchgehend dunkel und das Bild größer, die Zeile mit den Chips bleibt  
  _Glass: on a computer and a landscape iPad the light sidebar goes while a camera is open. The page is dark throughout and the picture larger; the row with the chips stays_

## F48 — 2026-10-14

**Rollläden einzeln aus der Übersicht** · _Single blinds from the overview_

### Geändert / Changed

- Glas: Die Rollläden-Karte und das Fenster „Alle anzeigen“ zeigen das Rollo-Symbol wie die übrige App statt „≡“, das wie ein Menü-Knopf aussah  
  _Glass: the blinds card and its "See all" window show the blind symbol like the rest of the app instead of "≡", which looked like a menu button_
- Glas: Ein Tipp auf das Rollo-Bild oder den Raumnamen der Rollläden-Karte öffnet die Rollläden dieses Raums einzeln, jeder mit Auf, Stopp und Zu  
  _Glass: a tap on the blinds card's picture or room name opens that room's blinds one by one, each with open, stop and close_

## F47 — 2026-10-14

**Rollläden-Karte wie in Apples Home** · _Blinds card as in Apple Home_

### Geändert / Changed

- Glas: Die Rollläden-Karte der Übersicht zeigt auf dem Handy statt des Rings ein kleines Fenster, dessen Rollo so weit unten ist wie im Raum, und daneben genau einen Zustand: „Offen“, „Geschlossen“ oder zum Beispiel „40 % offen“  
  _Glass: on the phone, the blinds card on the overview shows a little window instead of the ring, its blind drawn down as far as in the room, and beside it one state: "Open", "Closed" or for example "40% open"_
- Glas: Die Raumliste unter der Rollläden-Karte erscheint erst ab zwei Räumen und zählt wie überall sonst, wie weit offen  
  _Glass: the room list under the blinds card only appears with two or more rooms and counts how far open, as everywhere else_

## F46 — 2026-10-12

**Sentinel auf dem Desktop wie auf dem Handy** · _Sentinel on the desktop as on the phone_

### Geändert / Changed

- Glas: Die NVR-Karte auf der Übersicht und die NVR-Seite sehen auf dem Desktop jetzt aus wie auf dem Handy: große Kamerabilder mit Glas-Kapsel (Aufnahmepunkt, Name, Zustand) und die Ereignisse als Bilderreihe  
  _Glass: the NVR card on the overview and the NVR page now look on the desktop as on the phone: large camera pictures with a glass capsule (recording dot, name, state) and the events as a row of pictures_
- Glas: Mit der Maus blättern runde Pfeil-Knöpfe an den Enden die Kamera- und Ereignisreihe weiter  
  _Glass: with a mouse, round arrow buttons at the ends page through the camera and event rows_

## F45 — 2026-10-12

**Kopf-Tafeln in Glas** · _Head panels in Glass_

### Geändert / Changed

- Glas: Die großen Karten oben auf Geräte, System, Energie, Sicherheit, NVR, Automationen und Szenen sind jetzt einheitlich: oben der Zustand groß mit Symbol im Kreis, darunter die Werte in einem Raster mit feinen Linien statt grauer Kacheln  
  _Glass: the large cards at the top of Devices, System, Energy, Security, NVR, Automations and Scenes now share one look: the state large with its symbol in a circle on top, below it the values in a grid with fine lines instead of grey tiles_
- Glas: Farbe nur, wo etwas abweicht, offene Türen und Fenster gelb, offene Schlösser und Garagentore rot, alles Geschlossene und alle Zählwerte grau; die Karten haben keinen farbigen Schleier mehr  
  _Glass: colour only where something differs, open doors and windows yellow, open locks and garage doors red, everything closed and every count grey; the cards no longer have a coloured wash_
- Glas: System zeigt CPU, RAM und Speicher als Ringe, darunter Hinweise zu schwachen Batterien und nicht verfügbaren Geräten  
  _Glass: System shows CPU, RAM and storage as rings, below them notes about low batteries and unavailable devices_

## F44 — 2026-10-11

**NVR-Seite wie die Karte** · _NVR page like the card_

### Geändert / Changed

- Glas: Die NVR-Seite sieht aus wie die NVR-Karte der Übersicht, erst die Kameras als große Bilder, dann die Ereignisse mit Uhrzeit, Art und Kamera; am Desktop stehen die Ereignisse als Liste neben den Kameras  
  _Glass: the NVR page looks like the overview’s NVR card, first the cameras as large pictures, then the events with time, kind and camera; on the desktop the events are a list beside the cameras_
- Glas: Ereignisse von gestern oder früher zeigen den Tag vor der Uhrzeit, auch auf der NVR-Karte  
  _Glass: events from yesterday or earlier show the day before the time, on the NVR card too_
- Glas: Auf großen Bildschirmen sind die Kameranamen auch über hellen Bildern gut lesbar, der Verlauf darunter ist dunkler  
  _Glass: on large screens the camera names stay readable over bright pictures too, the shade under them is darker_
- Kamera-Kacheln der NVR-Karte (und in Glas der NVR-Seite) laden ein fehlgeschlagenes Bild alle 30 Sekunden neu, etwa wenn eine Kamera wieder online ist  
  _Camera tiles on the NVR card (and in Glass on the NVR page) load a failed picture again every 30 seconds, for example once a camera is back online_

## F43 — 2026-10-11

**Zurück aus der Kamera** · _Back from a camera_

### Geändert / Changed

- Glas: Zurück aus einer Kamera führt dorthin, wo du sie geöffnet hast (Übersicht, Sicherheit, Raum oder NVR), an dieselbe Stelle der Seite; das Bild schrumpft dabei in seine Kachel zurück  
  _Glass: back from a camera returns to where you opened it (overview, security, a room or NVR), at the same place on the page, with the picture shrinking back into its tile_
- Kamera-Kacheln in beiden Stilen: beim Zurückkommen steht sofort das letzte Bild darin, bis das neue geladen ist  
  _Camera tiles in both styles: when you come back they show the last picture at once, until the new one has loaded_

## F42 — 2026-10-11

**Kameraseite oben scharf** · _Camera page sharp at the top_

### Behoben / Fixed

- Glas am Handy: auf der Kameraseite liegt die Statusleiste auf dem Schwarz hinter dem Bild; Bild, Knöpfe und Name oben werden nicht mehr verwischt  
  _Glass on the phone: on the camera page the status bar sits on the black behind the picture; the picture, the buttons and the name at the top are no longer blurred_

## F41 — 2026-10-10

**Stil Glas** · _Glass style_

### Geändert / Changed

- Glas ist fertig: der Stil heißt nur noch „Glas“, nicht mehr „Glas (Vorschau)“; die Stil-Zeile sehen alle, ändern dürfen Stil, Stärke und „Transparenz reduzieren“ nur Admins  
  _Glass is done: the style is just called “Glass”, no longer “Glass (preview)”; everybody sees the style row, only admins change the style, the strength and “Reduce transparency”_
- Glas: Seitenwechsel über Tab-Leiste, Seitenleiste und Mehr-Menü blenden weich über, die neue Seite steigt leicht auf; eine Kamera öffnet sich aus ihrer Kachel heraus; bei reduzierter Bewegung nur eine kurze Überblendung  
  _Glass: page changes from the tab bar, the sidebar and the More menu cross-fade while the new page rises a little; a camera opens out of its tile; with reduced motion only a short cross-fade_
- Glas auf Handy und iPad: nach einem Tipp bleibt keine Hover-Tönung mehr stehen  
  _Glass on the phone and the iPad: no hover tint stays behind after a tap_
- Glas besser lesbar: Fenster im hellen Modus weiß, der aktive Tab auf einer deckenden Linse, Kameranamen auf einer dunkleren Kapsel, Fenster über der Kameraseite dunkel, Fokusringe auch auf Bildern und farbigen Flächen deutlich  
  _Glass easier to read: windows white in light mode, the active tab on an opaque lens, camera names on a darker capsule, windows over the camera page dark, focus rings clear also on pictures and coloured surfaces_
- Glas am Handy: die Kameraseite ist auch unter der Statusleiste dunkel, oben schimmert nichts Helles mehr über dem Bild  
  _Glass on the phone: the camera page is dark under the status bar too, no light shimmer above the picture any more_
- Glas: die Sentinel-Übersicht beginnt mit einem ruhigen Kopf (Zustand groß, Werte als Kapseln), „Ereignisse“ und „Kameras“ tragen ihr Symbol im Titel, der Speicherhinweis steht als Fußnote; „Sentinel öffnen“, „Räume“ und „Einrichtung“ liegen im Menü „⋯“  
  _Glass: the Sentinel overview starts with a calm header (the state large, the values as capsules), “Events” and “Cameras” carry their symbol in the title, the storage notice is a footnote; “Open Sentinel”, “Rooms” and “Setup” are in the “⋯” menu_
- Glas: „Clip herunterladen“ ist eine schwebende Glasleiste über dem Bild mit „Von“ und „Bis“ als Segment und rundem Schließen-Knopf; am Handy bleibt das Bild randlos  
  _Glass: “Download clip” is a floating glass bar over the picture with “From” and “To” as a segment and a round close button; on the phone the picture stays edge to edge_
- Clip-Leiste in beiden Stilen: das × bleibt in seiner Zeile, auch bei breiten Uhrzeiten (12-Stunden-Uhr)  
  _Clip bar in both styles: the × stays on its line, also with wide times (12-hour clock)_
- Glas am iPad quer: neben dem offenen Detail bleiben die Knöpfe oben ganz, die Wetteranzeige wird kürzer oder weicht, die Chip-Leiste zeigt keine angeschnittenen Chips  
  _Glass on the iPad in landscape: beside the open detail the buttons at the top stay whole, the weather pill gets shorter or gives way, the chip strip shows no cut-off chips_

## F40 — 2026-10-10

**Vorschau Glas: Kameras** · _Glass preview: cameras_

### Geändert / Changed

- Glas auf dem Handy und dem iPad hochkant: die Kameraseite füllt den Bildschirm, das Bild beginnt am oberen Rand, Zurück und Name liegen darüber, Tab- und Chip-Leiste weichen und kommen beim Zurückgehen wieder; die Seite ist dunkel, auch im hellen Modus  
  _Glass on the phone and an upright iPad: the camera page fills the screen, the picture starts at the top edge with back and the name over it, the tab and chip bars step aside and come back when you go back; the page is dark, also in light mode_
- Glas: Steuerkapsel, Ton, Datum, Zoom und LIVE als Glas über Bild und Zeitleiste, Zeitleiste und Ereignisse als Segment, neben dem Namen LIVE oder die Uhrzeit des Bildes; ab 900 Pixel Breite das Bild mit runden Ecken und die Zeitleiste als dunkle Fläche neben der Seitenleiste  
  _Glass: control capsule, sound, date, zoom and LIVE as glass over the picture and the timeline, timeline and events as a segment, next to the name LIVE or the picture’s time; from 900 pixels wide the picture with round corners and the timeline as a dark surface next to the sidebar_
- Glas: Sentinel-Übersicht, Sicherheit und Räume mit Kamera-Kacheln wie die Kamera-Karte der Übersicht, Ereignisleiste, Diagramm und Speicher im Glas-Look; die Einrichtung wählt Token oder Konto per Segment, Datum und Uhrzeit wählt man in einem Glas-Fenster  
  _Glass: the Sentinel overview, security and rooms with camera tiles like the overview’s camera card, events strip, chart and storage in the glass look; the setup picks token or account with a segment, date and time are picked in a glass window_
- Sentinel-Übersicht in beiden Stilen: die Zahl der Segmente und der Ereignisse von heute mit Tausenderpunkt („48.210“), die Knöpfe oben nennen ihren Namen auch beim Darüberfahren mit der Maus  
  _Sentinel overview in both styles: the number of segments and today’s events with digit grouping (“48,210”), the buttons at the top also show their name on mouse hover_

## F39 — 2026-10-10

**Texte richtig geschrieben** · _Texts written properly_

### Behoben / Fixed

- Texte beginnen groß, Nomen und Namen sind richtig geschrieben (etwa „Türen & Fenster“, „Niemand zu Hause“, „Home Assistant“), in beiden Stilen und allen sieben Sprachen; vorher zeigte Glas nur den ersten Buchstaben groß und Klassisch viele Texte klein  
  _Texts start with a capital and names are spelled right (for example “Doors & windows”, “Home Assistant”), in both styles and all seven languages; before, Glass only raised the first letter and Classic showed many texts in lower case_

## F38 — 2026-10-10

**Vorschau Glas: übrige Seiten und Menüs** · _Glass preview: the other pages and menus_

### Geändert / Changed

- Glas: alle übrigen Seiten im Glas-Look (Raum, Sicherheit, Pool, Energie, Musik, Geräte, Automationen, Szenen, System, Einstellungen, Anmeldung) mit Kartentiteln über der Fläche, ruhigen Kopfkarten und Listen wie in den iOS-Einstellungen  
  _Glass: all remaining pages in the glass look (room, security, pool, energy, music, devices, automations, scenes, system, settings, sign-in) with card titles above the cards, calm header cards and lists like in the iOS settings_
- Glas: iOS-Schalter in allen Listen, Segmente für Zeitraum, Pool-Modus, Stil, Hell/Dunkel und Ansicht, dazu runde Stepper, Auswahl-Pillen, Regler und Eingabefelder im Glas-Look  
  _Glass: iOS switches in every list, segments for the period, pool mode, style, light/dark and view, plus round steppers, choice pills, sliders and text fields in the glass look_
- Glas im Raum: Licht- und Schalter-Kacheln schalten als Ganzes, Klima mit Soll-Kapsel − / +, Rollläden mit einem kleinen Rollo nach der Position; ebenso in den Fenstern „Klima“ und „Rollläden“  
  _Glass in a room: light and switch tiles switch as a whole, climate with a target capsule − / +, blinds with a little blind that follows the position; the same in the “Climate” and “Blinds” windows_
- Glas ab 900 Pixel Breite: Bearbeiten mit den Größen S, M und L auch auf Sicherheit, Energie, Automationen, Szenen und System  
  _Glass from 900 pixels wide: edit with the sizes S, M and L also on security, energy, automations, scenes and system_
- Glas: die Fenster der Chips nennen oben, was der Chip sagt („5 an“); das Mehr-Menü zeigt den Energieverbrauch von heute, die Zahl der Szenen und den Systemzustand, das Räume-Menü den Zustand jedes Raums wie die Raumkacheln  
  _Glass: the chips’ windows say at the top what the chip says (“5 on”); the More menu shows today’s energy use, the number of scenes and the system state, the rooms menu each room’s state like the room tiles_

## F37 — 2026-10-10

**Klima: richtige Temperatureinheit** · _Climate: the right temperature unit_

### Behoben / Fixed

- Klima: HAPulse übernimmt die Temperatureinheit aus Home Assistant; Thermostate mit hohem Höchstwert (etwa 90 °C) galten vorher als Fahrenheit, in Glas stand „°F“ und der Bogen der Klima-Karte blieb in beiden Stilen leer  
  _Climate: HAPulse takes the temperature unit from Home Assistant; thermostats with a high maximum (about 90 °C) counted as Fahrenheit before, Glass showed “°F” and the climate card’s ring stayed empty in both styles_

## F36 — 2026-10-09

**Hinweise und aktive Szenen; Vorschau Glas: Übersicht** · _Notices and active scenes; Glass preview: overview_

### Neu / Added

- Übersicht: neue Karte „Hinweise“, nur wenn etwas abweicht (Alarm, Wasser, Rauch, offene Garage oder offenes Schloss, offene Fenster, Türen ab 10 Minuten, Störungen, Kameras ohne Aufnahme, die Tonne von heute oder morgen); ein Tipp öffnet das passende Fenster, im Bearbeiten-Modus lässt sie sich ausblenden  
  _Overview: a new “Notices” card, only when something deviates (alarm, water, smoke, an open garage door or lock, open windows, doors open for 10 minutes, faults, cameras not recording, the bin due today or tomorrow); a tap opens the matching window, in edit mode it can be hidden_
- Szenen-Kacheln zeigen nach dem Aktivieren „Aktiv“, sonst die Zahl ihrer Geräte; Home Assistant kennt diesen Zustand nicht, deshalb gilt eine Szene als aktiv, bis sich eines ihrer Geräte ändert (Rollläden dürfen zwei Minuten nachfahren), Szenen ohne Geräteliste nie  
  _Scene tiles show “Active” after you activate them, otherwise how many devices they have; Home Assistant has no such state, so a scene counts as active until one of its devices changes (blinds may keep moving for two minutes), scenes without a device list never_
- Energie-Karte: Netz und Solar gestapelt, mit der Zeile „PV-Ertrag“, wenn eine Solaranlage eingerichtet ist  
  _Energy card: grid and solar stacked, with a “PV yield” line when solar is set up_

### Geändert / Changed

- Glas: die ganze Übersicht im Glas-Look, Titel über den Karten, ein Ring um die aktive Szene, Lichtkreise im Hauptraum, Geräte als Kacheln (Handy) oder Zeilen mit Schalter (Computer), Klima und Rollläden mit Raumauswahl; ein hier ausgeschaltetes Gerät bleibt als „Aus“ stehen, bis die Seite neu lädt  
  _Glass: the whole overview in the glass look, titles above the cards, a ring around the active scene, light circles in the main room, devices as tiles (phone) or rows with a switch (computer), climate and blinds with a room choice; a device switched off here stays as “Off” until the page reloads_
- Glas: Energie für Tag, Woche oder Monat mit Verbrauchsbalken (Netz unten, eigener Solarstrom oben), dem Wert eines Balkens per Tipp und dem Vergleich mit dem Zeitraum davor  
  _Glass: energy for a day, week or month with consumption bars (grid at the bottom, your own solar power on top), the value of a bar on a tap and the comparison with the period before_
- Glas ab 900 Pixel Breite: im Bearbeiten-Modus hat jede Karte eine Leiste mit den Größen S, M und L, Verschieben, Ausblenden und „⋯“ für Spalten und Höhe  
  _Glass from 900 pixels wide: in edit mode every card has a bar with the sizes S, M and L, move, hide and “⋯” for columns and height_
- Glas: das Detail eines Lichts mit großem Helligkeitsregler, der Verlauf mit 24H, 7D und 30D; langes Drücken auf Szenen und Geräte der Übersicht öffnet das Kontextmenü mit „Raum öffnen“; die Chips oben zeigen ihre Art in Farbe  
  _Glass: a light’s detail with a large brightness control, the history with 24H, 7D and 30D; a long press on scenes and devices of the overview opens the context menu with “Open room”; the chips at the top show their kind in colour_

## F35 — 2026-10-08

**Vorschau Glas: Kontextmenü, Wischen, Inspector** · _Glass preview: context menu, swipe, inspector_

### Geändert / Changed

- Glas: langes Drücken auf eine Karte in einem Raum (am Computer Rechtsklick) öffnet ein Menü mit Details, Ein/Aus, Favoriten und Ausblenden; kurzes Tippen bleibt, wie es war  
  _Glass: a long press on a card in a room (a right click on a computer) opens a menu with details, on/off, favourites and hide; a short tap stays as it was_
- Glas: Zeilen nach links wischen, um eine Benachrichtigung zu verwerfen, ein Licht auszuschalten, eine Garage zu schließen oder ein Schloss zu verriegeln; die Aktion läuft erst beim Antippen, geöffnet und entriegelt wird nie per Wischen  
  _Glass: swipe a row to the left to dismiss a notification, turn a light off, close a garage door or lock a lock; the action runs only when you tap it, nothing is ever opened or unlocked by swiping_
- Glas ab 1100 Pixel Breite: Details öffnen rechts neben der Seite, die bedienbar bleibt; ein Tipp auf eine andere Karte wechselt den Inhalt  
  _Glass from 1100 pixels wide: details open on the right next to the page, which stays usable; tapping another card switches the content_

## F34 — 2026-10-08

**Vorschau Glas: Fenster** · _Glass preview: windows_

### Geändert / Changed

- Glas am Handy und am iPad hochkant: Fenster kommen als Blatt von unten und wachsen aus dem, was man angetippt hat; am Griff zieht man sie größer, kleiner oder nach unten weg, am Handy quer sind sie gleich groß  
  _Glass on the phone and on an upright iPad: windows come up as a sheet and grow out of what you tapped; drag the grabber to make them taller or smaller or to pull them down, on a phone in landscape they open tall right away_
- Glas ab 900 Pixel Breite (Desktop, iPad quer): Fenster schweben als Glas-Dialoge in passender Breite über der Seite  
  _Glass from 900 pixels wide (desktop, iPad in landscape): windows float over the page as glass dialogs with a fitting width_
- Glas: Rückfragen wie „Entriegeln“ oder „Garage öffnen“ sind eine eigene Seite im Fenster mit „Zurück“; der Ziffernblock des Alarms hat runde Tasten und wackelt bei falschem Code  
  _Glass: questions such as “Unlock” or “Open garage” are a page of their own inside the window with “Back”; the alarm keypad has round keys and shakes on a wrong code_
- Glas am Handy: Benachrichtigungen aus dem Avatar-Menü als Fenster, neueste zuerst, mit Uhrzeit, Verwerfen und „Alle verwerfen“  
  _Glass on the phone: notifications from the avatar menu as a window, newest first, with the time, dismiss and “Dismiss all”_
- Glas: Personen, Licht, Türen & Fenster, Garage, Schlösser, Alarm, Pool, Medien, Wetter und Müll im Glas-Look; der Neustart der Poolpumpe fragt im Fenster statt im Browser-Dialog  
  _Glass: people, lights, doors & windows, garage, locks, alarm, pool, media, weather and waste in the glass look; restarting the pool pump asks in a window instead of a browser dialog_

## F33 — 2026-10-07

**Vorschau Glas: ruhigere Tab-Leiste** · _Glass preview: calmer tab bar_

### Geändert / Changed

- Glas am Handy: die Linse der Tab-Leiste gleitet langsamer zum neuen Eintrag, und die Leiste schrumpft und wächst beim Scrollen ruhiger, damit man die Bewegung sieht  
  _Glass on the phone: the tab bar’s lens glides more slowly to the new entry, and the bar shrinks and grows more calmly when you scroll, so the motion can be seen_

## F32 — 2026-10-06

**Vorschau Glas: neuer Rahmen** · _Glass preview: new frame_

### Geändert / Changed

- Glas am Handy: die Tab-Leiste schwebt mit einer gleitenden Linse und schrumpft beim Scrollen nach unten zu einem Kreis; oben rechts öffnet der Avatar Benachrichtigungen, Bearbeiten und Einstellungen, auf Raumseiten führt oben links ein Knopf zurück  
  _Glass on the phone: the tab bar floats with a gliding lens and shrinks to a circle when you scroll down; at the top right the avatar opens notifications, edit and settings, on room pages a button at the top left goes back_
- Glas am Desktop und iPad: schwebende Seitenleiste mit den Gruppen Zuhause, Bereiche und System, oben Glas-Knöpfe für Benachrichtigungen und Bearbeiten  
  _Glass on desktop and iPad: a floating sidebar with the groups Home, Categories and System, glass buttons for notifications and edit at the top_
- Glas überall: große Seitentitel, am Handy werden sie beim Scrollen an einer weichen Kante zu einem kleinen Titel; Menüs, Verbindungsbanner und Fehlermeldungen im Glas-Look  
  _Glass everywhere: large page titles, which on the phone become a small title at a soft edge when you scroll; menus, the connection banner and error messages in the Glass look_

## F31 — 2026-10-06

**Vorschau: Stil „Glas“** · _Preview: “Glass” style_

### Neu / Added

- Für Admins: unter Einstellungen → Darstellung den Stil „Klassisch“ oder „Glas“ wählen; Glas ändert nur Aussehen und Bewegung (iOS-Farben, Systemschrift, reines Schwarz im Dunkelmodus), alle Funktionen bleiben, und bei der Verwaltung für alle gilt der Stil für jeden Nutzer  
  _For admins: choose the style “Classic” or “Glass” under Settings → Appearance; Glass only changes the look and the motion (iOS colours, system font, pure black in dark mode), every function stays, and with the shared administration the style applies to every user_
- Im Stil Glas: Glas-Stärke klar, getönt oder deckend und „Transparenz reduzieren“; Hell/Dunkel lässt sich weiterhin pro Gerät wählen  
  _In the Glass style: glass strength clear, tinted or opaque, and “Reduce transparency”; light/dark can still be chosen per device_

## F30 — 2026-10-06

**NVR: Clip speichern bleibt auf der Seite** · _NVR: saving a clip stays on the page_

### Behoben / Fixed

- NVR: „Speichern“ eines fertigen Clips lädt das Video jetzt herunter, statt es anstelle von HAPulse zu öffnen; sehr große Clips öffnen sich zum Speichern in einem neuen Tab  
  _NVR: “Save” on a finished clip now downloads the video instead of opening it in place of HAPulse; very large clips open in a new tab for saving_

## F29 — 2026-10-06

**NVR: Kameraseite passt aufs Handy** · _NVR: camera page fits the phone_

### Behoben / Fixed

- NVR: Auf dem Handy endet die Kameraseite jetzt über der Tab-Leiste; „Clip erstellen“ und die Datumsauswahl lagen vorher teils dahinter, bei kleinem Bildschirm wird dafür das Bild etwas kleiner  
  _NVR: On the phone the camera page now ends above the tab bar; “Create clip” and the date picker were partly behind it before, on a small screen the picture gets a little smaller for this_

## F28 — 2026-10-06

**NVR: Clips herunterladen** · _NVR: download clips_

### Neu / Added

- NVR: „Clip herunterladen“ auf der Kameraseite speichert ein Ereignis (mit 5 s davor und danach) oder einen frei gewählten Zeitraum „von bis“ als Video in Originalauflösung mit Ton, bis 30 Minuten; die Kanten setzt man, indem man die Zeitleiste unter der Abspiel-Linie verschiebt  
  _NVR: “Download clip” on the camera page saves an event (with 5 s before and after) or a freely chosen “from–to” range as a video in original resolution with sound, up to 30 minutes; you set the edges by moving the timeline under the playback line_
- NVR: Der fertige Clip lässt sich speichern und auf dem iPhone bis 100 MB direkt teilen, z. B. „Video sichern“ in Fotos; jedes Ereignis der Ereignisliste hat dafür einen eigenen Download-Knopf  
  _NVR: The finished clip can be saved and, on the iPhone up to 100 MB, shared directly, e.g. “Save Video” to Photos; every event in the event list has its own download button for this_

## F27 — 2026-10-05

**Fette Zahlen in echter Schriftstärke** · _Bold numbers in their real weight_

### Behoben / Fixed

- Zahlen in der Datenschrift (z. B. Pool-Ring, Wetter, Klima, Systemwerte, NVR-Kennzahlen) erscheinen in ihrer echten Stärke statt künstlich verdickt; halbfette Zahlen sehen nicht mehr aus wie normale  
  _Numbers in the data font (e.g. pool ring, weather, climate, system values, NVR figures) show in their real weight instead of artificially thickened; medium-weight numbers no longer look like regular ones_

## F26 — 2026-10-05

**NVR: „Sentinel öffnen“ an der Abspielposition** · _NVR: “Open in Sentinel” at the playback position_

### Behoben / Fixed

- NVR: „Sentinel öffnen“ auf der Kameraseite öffnet Sentinel wieder an der Stelle, die gerade läuft oder pausiert ist, statt live; ebenso „In Safari öffnen“ beim Bild-in-Bild-Hinweis der Home-Bildschirm-App  
  _NVR: “Open in Sentinel” on the camera page opens Sentinel at the moment that is playing or paused again instead of live; so does “Open in Safari” in the picture-in-picture note of the Home Screen app_

## F25 — 2026-10-05

**NVR: Hängende Aufnahme wird angezeigt** · _NVR: a stalled recording is shown_

### Neu / Added

- NVR: Schreibt eine Kamera keine Aufnahmen mehr, obwohl sie verbunden ist, zeigen Kachel, Statuspille, Startseiten-Karte und Sicherheitsseite „Aufnahme hängt“; Sentinel startet die Aufnahme selbst neu, die Anzeige verschwindet mit der nächsten Aufnahme  
  _NVR: when a camera stops writing recordings while still connected, its tile, the status pill, the home card and the security page show “Recording stalled”; Sentinel restarts the recording itself and the notice goes away with the next recording_

## F24 — 2026-10-05

**NVR: „gestern“ in der Ereignisleiste** · _NVR: “yesterday” in the events strip_

### Geändert / Changed

- NVR: In der Ereignisleiste steht bei Ereignissen von vor Mitternacht „gestern“ vor der Uhrzeit, bei älteren ein kurzes Datum; heutige zeigen weiter nur die Uhrzeit  
  _NVR: in the events strip, events from before midnight show “yesterday” in front of the time, older ones a short date; today’s still show the time only_

## F23 — 2026-10-04

**NVR: Ereigniszahl für den sichtbaren Tag** · _NVR: event count for the visible day_

### Geändert / Changed

- NVR: Die Zahl im Reiter „Ereignisse“ der Kameraseite zählt nur den Tag in der Mitte der Zeitleiste; auf heute passt sie zur Zahl auf der Kamerakachel, die Liste zeigt weiter alle geladenen Tage  
  _NVR: the number in the camera page’s Events tab counts only the day in the middle of the timeline; on today it matches the camera tile, the list still shows every loaded day_

## F22 — 2026-10-04

**NVR: Ereignis-Markierungen gruppiert** · _NVR: event markers grouped_

### Geändert / Changed

- NVR: Ereignisse, die auf der Zeitleiste der Kameraseite übereinander lägen, erscheinen als eine Markierung mit Zahl; ein Tippen zoomt in die Gruppe hinein und spielt von dort ab  
  _NVR: events that would overlap on the camera page timeline show as one marker with a count; a tap zooms into the group and plays from there_

## F21 — 2026-10-04

**NVR: Ereignisse der letzten 24 Stunden** · _NVR: events of the last 24 hours_

### Geändert / Changed

- NVR: Die Ereignisleiste auf der NVR-Seite zeigt jetzt die Ereignisse der letzten 24 Stunden statt nur der letzten 40  
  _NVR: the events strip on the NVR page now shows the events of the last 24 hours instead of only the last 40_

## F20 — 2026-10-04

**NVR: Dezimalkomma und neue Ereignisse beim Zurückschauen** · _NVR: decimal comma and new events while playing back_

### Geändert / Changed

- NVR: Die Kameraseite zeigt neue Ereignisse auch beim Zurückschauen, laufende Ereignisse wachsen weiter und das Aufnahmeband wird länger  
  _NVR: the camera page shows new events while you play back a recording too; running events keep growing and the recording band extends_

### Behoben / Fixed

- NVR: Speicherwerte erscheinen mit dem Dezimaltrennzeichen der eingestellten Sprache (Deutsch „7,7 GB“, Englisch „7.7 GB“)  
  _NVR: storage values use the decimal separator of the selected language (German "7,7 GB", English "7.7 GB")_

## F19 — 2026-10-02

**Kamerabild mit Abstand zum Titel** · _Camera picture clear of the title_

### Behoben / Fixed

- NVR: Auf kleinen Handy-Bildschirmen rutscht das Kamerabild nicht mehr unter den Titel, die Zeitleiste nimmt den restlichen Platz  
  _NVR: on small phone screens the camera picture no longer slides under the title; the timeline takes the remaining space_

## F18 — 2026-10-02

**LIVE-Marke gut lesbar** · _Readable LIVE label_

### Behoben / Fixed

- NVR: Die orange Abspiel-Linie verdeckt die LIVE-Marke in der Zeitleiste nicht mehr  
  _NVR: the orange playhead line no longer covers the LIVE label on the timeline_

## F17 — 2026-10-01

**Ruhiges Zoomen der Zeitleiste** · _Calm timeline zoom_

### Behoben / Fixed

- NVR: Beim Zoomen der Zeitleiste springt der Inhalt nicht mehr kurz weg  
  _NVR: zooming the timeline no longer makes its content jump for a moment_
- NVR: Wer während des Spulens oder in der Pause zoomt, bleibt an der gewählten Stelle, statt zum Video zurückzuspringen  
  _NVR: zooming while scrubbing or paused keeps the spot you picked instead of jumping back to the video_

## F16 — 2026-09-30

**Ruhige Zeitleiste beim Spulen** · _A calm timeline while scrubbing_

### Behoben / Fixed

- NVR: Beim Hinspulen bleibt der Zeiger der Zeitleiste an der gewählten Stelle, bis das Video dort normal läuft — er springt nicht mehr hin und her  
  _NVR: while the video fast-forwards to where you scrolled, the timeline pointer stays there until the video plays normally — no more jumping around_
- NVR: Das Video kommt genau dort an, wo man hingescrollt hat — vorher landete es manchmal 30 s daneben oder hielt bei weiten Strecken zu früh an  
  _NVR: the video arrives exactly where you scrolled — before, it sometimes landed 30 s off or stopped short on long distances_
- NVR: Das Datum beim Tageswechsel steht neben dem Aufnahmebalken statt darunter  
  _NVR: the date at midnight sits beside the recording bar instead of beneath it_

## F15 — 2026-09-29

**Ereignisse mit Dauer** · _Events with a duration_

### Neu / Added

- NVR: ein Ereignis zeigt, wie lange es ging — in der Zeitleiste als Balken bis zur letzten Bewegung, in der Liste als Dauer; ein laufendes Ereignis pulsiert und heißt „läuft“  
  _NVR: an event shows how long it lasted — a bar up to the last movement on the timeline, the duration in the list; a running event pulses and reads “running”_

## F14 — 2026-09-29

**Radfahrer zählen als Person** · _Cyclists count as persons_

### Geändert / Changed

- NVR: Ereignisse mit mehreren Klassen zeigen die wichtigste zuerst (Person vor Tier, Fahrrad und Fahrzeug) — ein Radfahrer ist eine Person  
  _NVR: events with several classes show the most important one first (person before animal, bike and vehicle) — a cyclist is a person_
- NVR: ein Klassenfilter blendet ein Ereignis nur aus, wenn alle seine Klassen aus sind; die Chips zählen jede enthaltene Klasse  
  _NVR: a class filter hides an event only when all of its classes are off; the chips count every class an event contains_

## F13 — 2026-09-28

**Fokus auf „Alles klar“** · _Focus on “Got it”_

### Behoben / Fixed

- „Was ist neu“ öffnet mit dem Fokus auf „Alles klar“ statt mit einem orangen Rahmen um das ganze Fenster  
  _What’s New opens with the focus on “Got it” instead of an orange frame around the whole window_
- Fenster, die sich ohne Klick öffnen, zeigen keinen Fokusrahmen mehr um das ganze Fenster  
  _Windows that open without a click no longer show a focus frame around the whole window_

## F12 — 2026-09-28

**Bild-in-Bild in der Home-Bildschirm-App** · _Picture-in-picture in the Home Screen app_

### Geändert / Changed

- Bild-in-Bild sperrt Apple in Home-Bildschirm-Apps auf iPhone und iPad — der Knopf sagt das jetzt und öffnet die Kamera auf Wunsch in Safari, wo es geht  
  _Apple blocks picture-in-picture in Home Screen apps on iPhone and iPad — the button now says so and can open the camera in Safari, where it works_

### Behoben / Fixed

- NVR: Die Speicherwarnung und der Hinweis „Kompatibilitätsmodus“ erschienen als interner Text statt übersetzt  
  _NVR: the storage warning and the “compatibility mode” label showed an internal key instead of the text_

## F11 — 2026-09-28

**Schloss-Chip und Feinschliff** · _Locks chip and polish_

### Neu / Added

- Chip „Schlösser“ in der Übersicht: ruhig, wenn alles verriegelt ist, rot bei einem offenen Schloss, gelb bei einer Störung — ein Tipp öffnet alle Schlösser zum Ver- und Entriegeln  
  _A “Locks” chip on the Overview: calm when everything is locked, red for an open lock, amber for a fault — a tap lists every lock to lock or unlock_
- Dieses „Was ist neu“ zeigt jetzt auch unsere eigenen Erweiterungen (F1 bis F11), auf Deutsch und Englisch  
  _This What’s New now also lists this fork’s own extensions (F1 to F11), in German and English_

### Geändert / Changed

- Ein blockiertes oder nicht erreichbares Schloss heißt überall „Störung“ statt „Alle verriegelt“ — im Chip, in der Sicherheitskarte und auf der Sicherheitsseite  
  _A jammed or unreachable lock reads “fault” everywhere instead of “All locked” — in the chip, the security card and on the Security page_
- Einstellungen: kurze Erklärung, dass „Darstellung“ für alle gilt und „Hell/Dunkel auf diesem Gerät“ nur hier  
  _Settings: a short note that “Appearance” applies to everyone and “Light/dark on this device” only here_

### Behoben / Fixed

- Pool: Die Restzeit im Manuell-Ring ragt nicht mehr in den Ring — die Einheit steht jetzt darunter („Min. übrig“)  
  _Pool: the remaining time no longer runs into the manual ring — the unit now sits below (“min left”)_
- Die Hell/Dunkel-Knöpfe sind gleich breit, „Vorgabe“ sitzt mittig, und am Handy passt die Leiste in die Zeile  
  _The light/dark buttons are equally wide, “Default” is centred, and on phones the toggle fits the row_
- NVR: Das Symbol „In Sentinel öffnen“ ist am Handy wieder zu sehen (vorher ein leerer Rahmen)  
  _NVR: the “Open in Sentinel” icon shows on phones again (it was an empty frame)_

## F10 — 2026-09-27

**Garagentore und schnellere Kameras** · _Garage doors and faster cameras_

### Neu / Added

- Garagentore und Tore werden wie Schlösser behandelt: eigener Bereich auf der Sicherheitsseite und im Raum, Chip „Garage“ in der Übersicht, Zeile in der Sicherheitskarte  
  _Garage doors and gates are handled like locks: their own section on the Security page and in rooms, a “Garage” chip on the Overview, a line in the security card_
- Öffnen fragt immer nach, Schließen geht sofort; ein offenes Tor ist rot, ein nicht erreichbares gelb  
  _Opening always asks first, closing is immediate; an open door is red, an unreachable one amber_

### Geändert / Changed

- Garagentore stehen nicht mehr bei den Rollläden  
  _Garage doors no longer appear among the blinds_
- Eine Kamera öffnet sofort mit dem Bild ihrer Kachel, Live startet ohne Wartezeit, und die Kacheln laden kleinere Bilder  
  _A camera opens with its tile picture at once, live starts without waiting, and the tiles load smaller pictures_

### Behoben / Fixed

- „Ereignisse heute“ und die Karte „Ereignisse pro Stunde“ zählen in deiner Zeitzone (vorher 2 Stunden verschoben)  
  _“Events today” and the events-per-hour chart count in your time zone (they were two hours off)_
- Scheitert die schnelle Live-Verbindung, läuft Live als Video weiter statt als Standbilder  
  _When the fast live connection fails, live keeps running as video instead of still pictures_

## F9 — 2026-09-26

**Einstellungen für alle** · _Settings for everyone_

### Neu / Added

- Ein HA-Admin übernimmt seine HAPulse-Einstellungen einmal für alle — alle Nutzer und Geräte folgen, nur Admins ändern sie; Favoriten und Sprache bleiben pro Person  
  _An HA admin takes over their HAPulse settings for everyone once — all users and devices follow, only admins change them; favourites and language stay per person_
- Hell/Dunkel pro Gerät, z. B. ein Wandtablet, das immer dunkel ist  
  _Light/dark per device, e.g. a wall tablet that is always dark_

### Geändert / Changed

- Seitenleiste: Übersicht, Räume, NVR und Pool stehen vorn  
  _Sidebar: Overview, Rooms, NVR and Pool come first_
- Ist Sentinel verbunden, kommen alle Kameras von dort; der Admin ordnet sie den Räumen zu  
  _Once Sentinel is connected, every camera comes from it; the admin assigns them to rooms_
- Zahlen folgen der Sprache: Dezimalkomma und Tausenderpunkt überall  
  _Numbers follow the language: decimal comma and thousands separators everywhere_
- Pool: Restzeit ab einer Stunde als Stunden, „Läuft bis morgen, 15:11“ über Mitternacht, Modus-Umschalter passt aufs Handy  
  _Pool: remaining time in hours from one hour on, “Runs until tomorrow, 15:11” past midnight, the mode switch fits on phones_

### Behoben / Fixed

- Die Raumliste der Klimakarte scrollt nicht mehr seitlich  
  _The climate card’s room list no longer scrolls sideways_

## F8 — 2026-09-26

**Zuverlässiger und sicherer** · _More reliable and safer_

### Geändert / Changed

- Entriegeln fragt immer nach; Schlösser mit Code bekommen ein Code-Feld  
  _Unlocking always asks first; locks with a code get a code field_
- NVR: Warnung, wenn das Aufnahme-Laufwerk fehlt  
  _NVR: a warning when the recording drive is missing_

### Behoben / Fixed

- Der Alarm lässt sich auch während der Ein- und Ausgangsverzögerung unscharf schalten  
  _The alarm can be disarmed during the entry and exit delay_
- Schlägt eine Aktion in Home Assistant fehl, erscheint eine Meldung statt nichts  
  _When an action fails in Home Assistant, a message appears instead of nothing_
- Nach einem Update lädt HAPulse fehlende Seitenteile neu statt einer leeren Seite; beim Start wird Home Assistant erneut versucht  
  _After an update HAPulse reloads missing page parts instead of showing a blank page; at start it retries Home Assistant_
- Regler senden beim Loslassen, Tastatur-Änderungen an Lampen kommen an, Klima-Schritte und Grenzen stimmen  
  _Sliders send on release, keyboard changes to lights arrive, climate steps and limits are respected_
- NVR hinter einem Reverse-Proxy funktioniert, ein fehlender Zugriff wird als Fehler angezeigt  
  _The NVR works behind a reverse proxy, and missing access is shown as an error_
- Kalendertage im NVR und das Pool-Laufzeit-Diagramm bleiben bei der Zeitumstellung richtig  
  _NVR calendar days and the pool runtime chart stay right across daylight-saving changes_

## F7 — 2026-09-25

**Flüssigere Wiedergabe** · _Smoother playback_

### Geändert / Changed

- Scrubben in der Zeitleiste fährt die Wiedergabe genau dorthin und bleibt stehen — kein Überschießen mehr beim schnellen Scrollen  
  _Scrubbing the timeline drives playback exactly there and stops — no more overshoot when scrolling fast_
- Bei Sprüngen bleibt das Standbild, bis das neue Video wirklich läuft — kein grauer Blitz  
  _On jumps the still stays until the new video really runs — no grey flash_
- Tempo-Knöpfe ändern die Geschwindigkeit an Ort und Stelle  
  _Speed buttons change the speed in place_
- Beim Öffnen einer Kamera erscheint sofort das Bild ihrer Kachel  
  _Opening a camera shows its tile picture at once_

### Behoben / Fixed

- Ein Ereignis aus der Übersicht öffnet die richtige Aufnahme statt „keine Aufnahme“  
  _An event opened from the overview lands on its recording instead of “no recording”_

## F6 — 2026-09-22

**Kameraseite und App-Symbol** · _Camera page and app icon_

### Neu / Added

- Sentinel mit einem Scrypted-Konto verbinden — Benutzername und Passwort werden einmal gegen einen Zugang getauscht  
  _Connect Sentinel with a Scrypted account — user name and password are exchanged for an access token once_
- Das gewählte App-Symbol ist auch das Symbol auf dem Home-Bildschirm und im Browser-Tab  
  _The chosen app symbol is also the home-screen and browser-tab icon_

### Geändert / Changed

- Die Kameraseite ist dieselbe wie in Sentinel; die Bühne schmiegt sich ans Bild  
  _The camera page is the same as in Sentinel; the stage hugs the picture_
- Die NVR-Karte steht in der Übersicht nach Müll und Sicherheit  
  _The NVR card sits after Waste and Security on the Overview_

## F5 — 2026-09-19

**Gemeinsamer Player mit Sentinel** · _One player with Sentinel_

### Geändert / Changed

- Player, Zeitleiste und Kacheln stammen aus demselben Paket wie Sentinels eigene Oberfläche — beide sehen gleich aus und verhalten sich gleich  
  _Player, timeline and tiles come from the same package as Sentinel’s own interface — both look and behave the same_
- Das Kamerabild ohne schwarze Balken, die Zeitleiste reicht bis oben  
  _The camera picture without black bars, the timeline reaches the top_

### Behoben / Fixed

- Einrichtung verständlicher, ein alter Ladefehler verschwindet nach dem Speichern  
  _Clearer setup, and a stale loading error clears after saving_
- Zugangs-Token landen nie in einem Einstellungs-Export  
  _Access tokens never end up in a settings export_

## F4 — 2026-09-12

**Sentinel NVR in HAPulse** · _Sentinel NVR in HAPulse_

### Neu / Added

- NVR-Seite für Sentinel NVR im HAPulse-Stil: Systemstatus, Ereignisse, Kameras mit Live und Aufnahmen, Ereignisse pro Stunde, Speicher  
  _An NVR page for Sentinel NVR in HAPulse style: system status, events, cameras with live and recordings, events per hour, storage_
- NVR-Bereich auf der Sicherheitsseite und NVR-Karte in der Übersicht  
  _An NVR section on the Security page and an NVR card on the Overview_
- Pool: manueller Betrieb mit wählbarer Dauer bis 24 Stunden, auch die Dauer für Siri und den Taster  
  _Pool: manual run with a chosen duration up to 24 hours, including the duration for Siri and the button_

## F3 — 2026-09-09

**Müllabholung** · _Waste collection_

### Neu / Added

- Karte „Müllabholung“ in der Übersicht: erkennt die Tonnen automatisch, die nächste zuerst, mit Countdown („Heute“, „in 3 Tagen“)  
  _A “Waste collection” card on the Overview: finds the bins automatically, next pickup first, with a countdown (“Today”, “in 3 days”)_
- Ein Tipp zeigt die nächsten Termine, verlegte Abholungen sind markiert  
  _A tap shows the upcoming dates, rescheduled pickups are marked_

## F2 — 2026-09-03

**Verlauf im Detailfenster** · _History in the detail view_

### Neu / Added

- Zeitbereich 24H / 7D / 30D im Detailfenster, die Wahl merkt sich HAPulse pro Person  
  _A 24H / 7D / 30D range in the detail view, remembered per person_

### Geändert / Changed

- Pool-Kacheln öffnen das Detailfenster mit Verlauf und Logbuch  
  _Pool tiles open the detail view with history and logbook_
- Das Pool-Laufzeit-Diagramm zeigt den Wert jedes Tages, und der Bereichswechsel blendet sanft über  
  _The pool runtime chart shows each day’s value, and switching the range cross-fades_

## F1 — 2026-08-25

**Pool-Seite** · _Pool page_

### Neu / Added

- Pool-Seite zur Steuerung der Poolpumpe: Status, Modus (Aus / Automatik / Manuell), Solar-Anzeige mit einstellbarer Schwelle, Manuell-Timer, Laufzeit und Verbrauch  
  _A Pool page to control the pool pump: status, mode (off / automatic / manual), a solar gauge with an adjustable threshold, manual timer, runtime and consumption_
- Grafischer Wochen-Zeitplan: Abschnitte ein- und ausschalten, Grenzen ziehen — auch am Handy  
  _A graphical weekly schedule: switch segments on and off, drag their edges — on phones too_
- Pool-Chip in der Übersicht mit Schnellzugriff  
  _A Pool chip on the Overview with quick controls_
- Diagramm der Pumpenlaufzeit pro Tag  
  _A chart of the pump runtime per day_
