/**
 * [fork] Release notes of THIS fork's own extensions — shown next to upstream's notes (changelog.ts) in the What's
 * New modal and in Settings → About, and rendered to CHANGELOG.fork.md by scripts/gen-fork-changelog.mjs.
 *
 * WHY A SEPARATE FILE: upstream's RELEASES use strict semver tied to the package.json version; a fork version in
 * there would collide with the next upstream release and conflict on every upstream merge. Fork releases therefore
 * count on their own ("F1", "F2", …) and live here, conflict-free. The package.json version stays upstream's.
 *
 * WHY GERMAN + ENGLISH: this household reads German; English is the fallback for every other UI language (the same
 * reasoning as upstream's English-only notes — no release waits for five more translations).
 *
 * ADDING A RELEASE: every user-visible fork change gets an entry in the same PR — prepend a release (version + 1,
 * date = merge day) or extend the newest one if it has not been deployed yet, then regenerate CHANGELOG.fork.md
 * (see docs/SYNC.md). Items: short, sentence case, no trailing period. test/forkChangelog.test.ts checks the shape.
 * Every release also says what it means for the native app (`app`), with a row in docs/GLEICHSTAND.md
 * (test/appParity.test.ts).
 */

import type { ChangeKind } from './changelog.js';

export interface ForkText {
  de: string;
  en: string;
}

export interface ForkReleaseSection {
  kind: ChangeKind;
  items: ForkText[];
}

/**
 * What a release means for the native iOS app: `same` — the app has it too, `later` — the app still lacks it or a part
 * of it, `web` — it only concerns the web. Reason and difference are in docs/GLEICHSTAND.md, in the row that names the
 * release.
 */
export type ForkAppState = 'same' | 'later' | 'web';

/** The first release after the app was started (2026-11-19); from here on every release needs `app`. */
export const FORK_APP_SINCE = 78;

export interface ForkRelease {
  /** Running number, shown as "F<n>". */
  version: number;
  /** Release date, `YYYY-MM-DD`. */
  date: string;
  title: ForkText;
  /** Required from `FORK_APP_SINCE` on. */
  app?: ForkAppState;
  sections: ForkReleaseSection[];
}

/** Newest first. */
export const FORK_RELEASES: ForkRelease[] = [
  {
    version: 163,
    date: '2027-01-02',
    title: { de: 'System endet auf einer Linie', en: 'System ends on one line' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Auf der Seite „System“ enden die Spalten auch mit wenigen Karten oder ohne Aktivität auf einer Linie',
            en: 'On the System page the columns end on one line with few cards or without any activity too',
          },
          {
            de: 'Im Browser mit sichtbarem Rollbalken enden die Spalten auf allen Seiten jetzt genau auf einer Linie',
            en: 'In a browser with a visible scroll bar the columns of every page now end exactly on one line',
          },
        ],
      },
    ],
  },
  {
    version: 162,
    date: '2027-01-02',
    title: { de: 'Graue Seiten auch mit festem Rollbalken', en: 'Grey pages with a fixed scroll bar too' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'An Rechnern, auf denen der Rollbalken immer zu sehen ist (üblich unter Windows), stehen beim Laden jetzt auch Übersicht, Räume, Szenen und Geräte grau so da wie beim letzten Öffnen',
            en: 'On computers that always show the scroll bar (usual on Windows) the overview, rooms, scenes and devices now also stand there in grey as they looked the last time',
          },
        ],
      },
    ],
  },
  {
    version: 161,
    date: '2027-01-02',
    title: { de: 'Seiten stehen sofort', en: 'Pages stand at once' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Energie: Nach dem Tippen stehen alle Karten sofort an ihrem Platz, nur die Werte sind kurz grau. Beim nächsten Öffnen sind gleich die letzten Werte da',
            en: 'Energy: after a tap all cards stand in their places at once, only the figures are grey for a moment. The next time the last figures are there right away',
          },
          {
            de: 'Alle Seiten zeigen beim Laden graue Formen wie der spätere Inhalt, durch die ein Licht läuft, statt Ladekreis oder Text. Das gilt auch beim Start und bei langsamer Verbindung',
            en: 'While loading every page shows grey shapes of what is to come with a light running through them, instead of a spinner or text. At the start and on a slow connection as well',
          },
          {
            de: 'Beim nächsten Start steht jede Seite in Grau genau so da, wie sie zuletzt aussah: dieselben Karten am selben Platz, mit dem Namen des Raums und der Haustür',
            en: 'At the next start every page stands there in grey just as it looked the last time: the same cards in the same places, with the name of the room and the front door',
          },
          {
            de: 'Auch in Karten und Fenstern: Verlauf eines Geräts, Laufzeit des Pools, Musik-Bibliothek, NVR, Automationen, Heizplan, Haustür und Akku',
            en: 'In cards and windows too: history of a device, runtime of the pool, music library, NVR, automations, heating plan, front door and battery',
          },
          {
            de: 'Im Web lädt HAPulse die übrigen Seiten im Hintergrund, der erste Tipp reagiert dadurch sofort',
            en: 'On the web HAPulse loads the other pages in the background, so the first tap responds at once',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Geräte im Web: kein künstlicher Ladebalken mehr bei jedem Öffnen',
            en: 'Devices on the web: no artificial loading bar on every visit any more',
          },
        ],
      },
    ],
  },
  {
    version: 160,
    date: '2027-01-01',
    title: { de: 'Karten enden auch mit wenigen Karten auf einer Linie', en: 'Few cards end on one line too' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Übersicht auf breiten Bildschirmen: Gibt es nur wenige Karten, etwa ohne Kamera und Rollläden, stehen sie in weniger Spalten und enden unten auf einer Linie',
            en: 'Overview on wide screens: with only a few cards, for example without a camera and blinds, they stand in fewer columns and end on one line',
          },
          {
            de: 'Alle Seiten: Die Spalten enden auch dann gleich, wenn eine Liste nur wenige Zeilen hat, zum Beispiel „Aktivität“ auf der Seite „System“',
            en: 'All pages: the columns also end together when a list has only a few rows, for example “Activity” on the System page',
          },
        ],
      },
    ],
  },
  {
    version: 159,
    date: '2026-12-31',
    title: { de: 'Zurück von der Anmeldeseite', en: 'Back from the sign-in page' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Wer auf der Anmeldeseite von Home Assistant im Browser zurückgeht, kann sich gleich noch einmal anmelden. Bisher blieb HAPulse bei „Verbindung wird hergestellt…“ stehen',
            en: 'If you go back in the browser from Home Assistant’s sign-in page, you can sign in again right away. Until now HAPulse stayed at “Connecting…”',
          },
        ],
      },
    ],
  },
  {
    version: 158,
    date: '2026-12-31',
    title: { de: 'Einfacher anmelden und Konto schützen', en: 'Signing in and protecting your account made easy' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Anmelden Schritt für Schritt: Das Zuhause ist schon ausgewählt, und HAPulse erklärt vorher, was gleich gefragt wird. Adresse, Zugriffstoken und Demo stehen hinter „Ich möchte zu einem anderen Zuhause“',
            en: 'Signing in step by step: your home is already chosen, and HAPulse explains beforehand what you will be asked. Address, access token and demo are behind “I want to open a different home”',
          },
          {
            de: 'Konto extra schützen (Zwei-Faktor): eine Seite für jeden Schritt, der kopierte Code wird mit einem Tipp eingesetzt, danach schaltet sich alles von selbst ein',
            en: 'Protecting your account (two-factor): one page for each step, the copied code goes in with one tap, then everything switches on by itself',
          },
          {
            de: '„Klappt nicht?“ hilft auf jeder Seite weiter, zum Beispiel wenn „Passwörter“ keine Anmeldung zeigt',
            en: '“Not working?” helps on every page, for example when “Passwords” shows no sign-in',
          },
          {
            de: 'Die App fragt jetzt nach, bevor sie dich abmeldet',
            en: 'The app now asks before it signs you out',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Code, der beim Einsetzen gerade abgelaufen ist, wird trotzdem angenommen',
            en: 'A code that has just expired while you were inserting it is accepted all the same',
          },
        ],
      },
    ],
  },
  {
    version: 157,
    date: '2026-12-31',
    title: { de: 'Das Haus als Symbol', en: 'The house as symbol' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'HAPulse zeigt jetzt überall das Haus, solange kein anderes Symbol gewählt ist: bei der Anmeldung, im Browser und als App-Icon. Die Pulslinie steht weiter unter „Name und Farbe“ zur Wahl',
            en: 'HAPulse now shows the house everywhere unless another symbol is chosen: at sign-in, in the browser and as the app icon. The pulse line can still be chosen under “Name and color”',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Texte im Fenster der Benachrichtigungen sind auch über bunten Karten gut zu lesen',
            en: 'The text in the notifications window is easy to read over colorful cards, too',
          },
        ],
      },
    ],
  },
  {
    version: 156,
    date: '2026-12-31',
    title: { de: 'Übersicht: Kein grauer Streifen beim Scrollen', en: 'Overview: no grey band while scrolling' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Beim Herunterscrollen der Übersicht lag oben ein grauer Streifen über den Farben der Tageszeit. Jetzt laufen sie dort durch',
            en: 'While scrolling the overview, a grey band covered the colours of the time of day at the top. Now they run through',
          },
        ],
      },
    ],
  },
  {
    version: 155,
    date: '2026-12-31',
    title: { de: 'Alles endet auf einer Linie', en: 'Everything ends on one line' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Computer und Tablet: Auf jeder Seite und in jedem Raum schließen die Karten unten gemeinsam ab, die Lücken dazwischen sind weg',
            en: 'Computer and tablet: on every page and in every room the cards end on one line, the gaps between them are gone',
          },
          {
            de: 'Listen zeigen so viele Zeilen, wie neben den anderen Karten Platz haben, der Rest steht hinter „Weitere anzeigen“ oder dem Titel',
            en: 'Lists show as many rows as fit beside the other cards, the rest is behind “Show more” or the title',
          },
          {
            de: 'Die Übersicht kommt ohne Räume aus, sie stehen unter „Räume“. Die Kameras stehen direkt unter den Hinweisen',
            en: 'The overview no longer lists the rooms, they are under “Rooms”. The cameras come right after the notices',
          },
        ],
      },
      {
        kind: 'added',
        items: [
          {
            de: 'Ein Tipp auf den Titel „Müllabholung“ zeigt alle Tonnen mit ihrem nächsten Termin',
            en: 'A tap on the title “Waste collection” shows all bins with their next date',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Energiekarte der Übersicht steht beim Öffnen sofort an ihrem Platz. Bisher kam sie später und schob die anderen Karten unter dem Finger weg',
            en: 'The overview’s energy card has its place as soon as the page opens. It used to come later and moved the other cards away under your finger',
          },
        ],
      },
    ],
  },
  {
    version: 154,
    date: '2026-12-30',
    title: { de: 'Nachrichten nachlesen', en: 'Read messages again' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Nachrichten, die der Assistent an dich weitergibt, stehen oben in den Benachrichtigungen, bis du sie löschst, höchstens die letzten 100. Nur du siehst deine',
            en: 'Messages the assistant passes on to you stand on top of the notifications until you delete them, at most the last 100. Only you see yours',
          },
          {
            de: 'Ein roter Punkt zeigt ungelesene, auch am Profilbild und an der Glocke. In der App führt ein Tipp auf die Mitteilung zur Nachricht',
            en: 'A red dot marks unread ones, also at the avatar and the bell. In the app a tap on the notification leads to the message',
          },
        ],
      },
    ],
  },
  {
    version: 153,
    date: '2026-12-30',
    title: { de: 'Anmelden: Zuhause auswählen', en: 'Sign-in: choose your home' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Auf der Anmeldeseite steht dein Zuhause schon zur Auswahl, die Adresse von Home Assistant muss niemand mehr eintippen',
            en: 'The sign-in page already offers your home, nobody has to type the address of Home Assistant any more',
          },
          {
            de: '„Andere Adresse“ führt weiter zum Adressfeld',
            en: '“Another address” still leads to the address field',
          },
        ],
      },
    ],
  },
  {
    version: 152,
    date: '2026-12-30',
    title: { de: 'Batterie: Korrekturen sind kein Laden', en: 'Battery: corrections are no charging' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Springt der Ladestand, ohne dass so viel Energie geflossen ist, steht im Verlauf der Batterie „Korrigiert von … auf …“ statt „Geladen“ oder „Entladen“, mit einer kurzen Erklärung darunter',
            en: 'When the charge jumps without that much energy having flowed, the battery\'s history says "Corrected from … to …" instead of "Charged" or "Discharged", with a short explanation below',
          },
        ],
      },
    ],
  },
  {
    version: 151,
    date: '2026-12-30',
    title: { de: 'Die Übersicht arbeitet weniger', en: 'The overview works less' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Meldungen aus Home Assistant, die auf der Übersicht nicht zu sehen sind, zum Beispiel von Ortungsgeräten und Messwerten, lösen dort keine Arbeit mehr aus. Das entlastet vor allem schwache Geräte wie das Wandtablet',
            en: 'Reports from Home Assistant that the overview does not show, such as trackers and readings, no longer cause work there. This relieves slow devices like the wall tablet most',
          },
        ],
      },
    ],
  },
  {
    version: 150,
    date: '2026-12-30',
    title: { de: 'Der Assistent hilft besser weiter', en: 'The assistant helps you further' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Der Assistent kann Jannick eine Nachricht schreiben. Du siehst den Text und schickst ihn mit „Senden“ ab, er kommt als Mitteilung aufs iPhone',
            en: 'The assistant can write Jannick a message. You see the words and send them with “Send”; they arrive as a notification on the iPhone',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Bei einer Störung sucht der Assistent zuerst die Ursache und nennt dann einen nächsten Schritt',
            en: 'When something is wrong, the assistant looks for the cause first and then names a next step',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Assistent: Der Text läuft nicht mehr unter dem Eingabefeld durch und über den Hinweis darunter',
            en: 'Assistant: the text no longer runs through below the input and over the line under it',
          },
          {
            de: 'Assistent: Zitate haben einen Balken am Rand statt eines „>“ vor jeder Zeile',
            en: 'Assistant: quotes have a bar at their side instead of a “>” before every line',
          },
        ],
      },
    ],
  },
  {
    version: 149,
    date: '2026-12-30',
    title: { de: 'Weichere Bewegungen wie in der App', en: 'Smoother movements, as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Kommt oder geht ein Hinweis, eine Mitteilung oder eine offene Tür, rücken die anderen Zeilen und Karten nach, statt zu springen',
            en: 'When a hint, a notification or an open door comes or goes, the other rows and cards move along instead of jumping',
          },
          {
            de: 'Schlösser, Türen, Personen, Garagentore und die Chips der Übersicht wechseln ihren Zustand weich',
            en: 'Locks, doors, people, garage doors and the overview\'s chips change their state softly',
          },
          {
            de: 'Assistent: neue Nachrichten kommen von unten, und die Seite gleitet mit der Antwort mit; wer nach oben scrollt, liest in Ruhe weiter',
            en: 'Assistant: new messages come up from below and the page glides along with the answer; whoever scrolls up can go on reading',
          },
          {
            de: 'Energie: die Zahlen zählen zum neuen Zeitraum, Balken und Verläufe zeichnen sich erst, wenn man sie sieht',
            en: 'Energy: the numbers count to the new period, bars and charts draw themselves once they are in view',
          },
          {
            de: 'Beim Start gehen die grauen Platzhalter weich in die Karten über',
            en: 'At the start the grey placeholders fade into the cards',
          },
          {
            de: 'Ist im Gerät „Bewegung reduzieren“ eingeschaltet, steht alles wie bisher sofort da',
            en: 'With "reduce motion" switched on in the device, everything stands there at once as before',
          },
        ],
      },
    ],
  },
  {
    version: 148,
    date: '2026-12-29',
    title: { de: 'Jede Karte hat ihre feste Größe', en: 'Every card has its fixed size' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Bearbeiten: S, M und L, das Fenster hinter „⋯“ und „Halb“ und „Ganz“ in den Räumen gibt es nicht mehr. Jede Karte hat eine feste, passende Breite und ist so hoch wie ihr Inhalt, in der App und im Web gleich',
            en: 'Edit mode: S, M and L, the window behind “⋯” and “Half” and “Full” in the rooms are gone. Every card has a fixed, fitting width and is as tall as its content, the same in the app and on the web',
          },
          {
            de: 'Ordnen, Ausblenden und „Auf Telefonen ausblenden“ bleiben. Früher eingestellte Größen haben keine Wirkung mehr',
            en: 'Arranging, hiding and “Hide on phones” stay. Sizes set earlier no longer have an effect',
          },
          {
            de: 'App auf dem iPad: Auf den Seiten Sicherheit und Energie füllen schmale Karten die Lücke neben den breiten',
            en: 'App on the iPad: on the Security and Energy pages narrow cards fill the gap beside the wide ones',
          },
        ],
      },
    ],
  },
  {
    version: 147,
    date: '2026-12-29',
    title: { de: 'Batterie: Laden je Tag', en: 'Battery: charging day by day' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Batterie-Fenster: Lädt die Batterie über mehrere Tage nur wenig, steht jeder Tag für sich in der Liste, zum Beispiel „Geladen von 87 % auf 88 %, Heute um 13:13“. Vorher wurde daraus eine Zeile, die nach einem einzigen Tag aussah',
            en: 'Battery window: when the battery charges only a little over several days, each day has its own row, for example “Charged from 87 % to 88 %, Today at 13:13”. Before, they were one row that read like a single day',
          },
        ],
      },
    ],
  },
  {
    version: 146,
    date: '2026-12-28',
    title: { de: 'Live-Anzeigen für Backofen und Garage', en: 'Live Activities for oven and garage' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'App: Heizt der Backofen vor oder steht die Garage länger als 10 Minuten offen, läuft das auf dem Sperrbildschirm und in der Dynamic Island mit. Die Garage lässt sich dort schließen',
            en: 'App: while the oven heats up, or when the garage stands open for more than 10 minutes, the Lock Screen and the Dynamic Island show it live. The garage can be closed from there',
          },
          {
            de: 'Einstellungen → Mitteilungen: Schalter „Live-Anzeigen“. Sie kommen, sobald der Dienst für Mitteilungen läuft',
            en: 'Settings → Notifications: switch “Live Activities”. They appear once the notification service runs',
          },
        ],
      },
    ],
  },
  {
    version: 145,
    date: '2026-12-28',
    title: { de: 'An der Klingel sprechen', en: 'Talk at the doorbell' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Im Klingelfenster gibt es den Knopf „Sprechen“: Ein Tipp startet Live-Bild, Ton und Mikrofon zusammen, ein zweiter schaltet das Mikrofon wieder aus',
            en: 'The doorbell window has a “Talk” button: one tap starts the live picture, the sound and the microphone together, a second tap turns the microphone off again',
          },
          {
            de: 'Auf der Kameraseite und der Haustür-Seite sitzt das Mikrofon unten links im Bild, gegenüber vom Ton',
            en: 'On the camera page and the front door page the microphone sits at the bottom left of the picture, opposite the sound',
          },
          {
            de: 'Der Knopf erscheint nur bei Klingeln, über die man sprechen kann. Im Browser braucht das Mikrofon eine https-Adresse',
            en: 'The button only appears for doorbells you can talk through. In the browser the microphone needs an https address',
          },
        ],
      },
    ],
  },
  {
    version: 144,
    date: '2026-12-27',
    title: { de: 'Mitteilungen auf iPhone und iPad', en: 'Notifications on iPhone and iPad' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Einstellungen → Mitteilungen: Jeder wählt selbst, was ihm die App meldet, wenn sie zu ist. Die Seite erscheint, sobald der Dienst für Mitteilungen läuft',
            en: 'Settings → Notifications: everybody chooses what the app tells them while it is closed. The page appears once the notification service runs',
          },
          {
            de: 'Für die Klingel lassen sich Bild, Ton und zwei Antworten wählen',
            en: 'For the doorbell you can choose the picture, the sound and two replies',
          },
          {
            de: 'Verbindungen → Mitteilungen zeigt Admins den Dienst und alle Geräte, auch die, die nichts bekommen',
            en: 'Connections → Notifications shows admins the service and all devices, including those that get nothing',
          },
        ],
      },
    ],
  },
  {
    version: 143,
    date: '2026-12-27',
    title: { de: 'Zwei-Faktor einrichten', en: 'Set up two-factor sign-in' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Wer sich nur mit Passwort anmeldet, kann Zwei-Faktor jetzt direkt in HAPulse einrichten. Auf iPhone und iPad sichert ein Tipp den Code in „Passwörter“',
            en: 'Anyone who signs in with a password alone can now set up two-factor sign-in right in HAPulse. On iPhone and iPad one tap saves the code in “Passwords”',
          },
          {
            de: 'HAPulse erinnert höchstens einmal am Tag daran, „Später“ schließt das Fenster. Bis es eingerichtet ist, steht es auch in den Hinweisen auf der Übersicht',
            en: 'HAPulse reminds you at most once a day, “Later” closes the window. Until it is set up, it is also listed under the notices on the overview',
          },
          {
            de: 'Ein- und ausschalten lässt es sich jederzeit in den Einstellungen unter „Konto und Verbindung“',
            en: 'You can switch it on and off at any time in the settings under “Account and connection”',
          },
        ],
      },
    ],
  },
  {
    version: 142,
    date: '2026-12-27',
    title: { de: 'Webseiten-Symbol in deiner Farbe', en: 'Website icon in your colour' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Das Symbol der Webseite nimmt neben dem gewählten Symbol jetzt auch die Akzentfarbe an, wie das Icon der App. Ein schon auf dem Startbildschirm abgelegtes Symbol ändert sich erst, wenn du es neu ablegst',
            en: 'The website’s icon now takes the accent colour as well as the chosen symbol, like the app’s icon. One that is already on the home screen only changes when you add it again',
          },
        ],
      },
    ],
  },
  {
    version: 141,
    date: '2026-12-27',
    title: { de: 'Kameras: Bei einem Sprung läuft das Video zum Ziel', en: 'Cameras: a jump runs to its place' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Springst du in einer laufenden Aufnahme, läuft das Video schnell bis zum Ziel, wie in der App. Liegt es mehr als eine Stunde entfernt, springt es wie bisher',
            en: 'When you jump inside a playing recording, the video runs fast to that place, as in the app. If it is more than an hour away, it cuts to it as before',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Am Wandtablet hat das Kamerabild links und rechts keinen schwarzen Rand mehr',
            en: 'The camera picture has no black edges on the wall tablet any more',
          },
          {
            de: 'Kameras: Die Taste n geht auch zweimal schnell hintereinander zum übernächsten Ereignis',
            en: 'Cameras: the key n pressed twice quickly goes on to the event after next',
          },
          {
            de: 'Klingel: Scheitert das Ausschalten der Lautsprecher, steht dabei, dass sie weiter läuten. Der Knopf heißt dann „Ausschalten“ statt „Einrichten“',
            en: 'Doorbell: if switching the speakers off fails, the page says that they go on ringing. The button then reads “Turn off” instead of “Set up”',
          },
        ],
      },
    ],
  },
  {
    version: 140,
    date: '2026-12-27',
    title: { de: 'Letzte Angleichungen an die App', en: 'Last steps towards the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Haustür: Das Fenster eines Fingers sagt, wann er zuletzt geöffnet hat',
            en: 'Front door: a finger’s window says when it opened last',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Karte der Kameras auf der Übersicht geht am Tablet und am Computer über die ganze Breite, solange du keine eigene Breite eingestellt hast',
            en: 'The camera card on the overview takes the full width on tablets and computers unless you have set a width of your own',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          { de: 'Im Hauptraum steht „Licht aus“ statt „Licht Aus“', en: 'The main room says “Lights off” instead of “Lights Off”' },
        ],
      },
    ],
  },
  {
    version: 139,
    date: '2026-12-27',
    title: { de: 'Leiste oben am Wandtablet', en: 'Top bar on the wall tablet' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Der Pfeil am Ende der Leiste liegt am Wandtablet nicht mehr auf dem nächsten Seitennamen',
            en: 'On the wall tablet the arrow at the end of the bar no longer sits on the next page’s name',
          },
        ],
      },
    ],
  },
  {
    version: 138,
    date: '2026-12-27',
    title: { de: 'Offene Seiten aktualisieren sich selbst', en: 'Open pages update themselves' },
    app: 'web',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Bleibt HAPulse offen, etwa am Wandtablet, holt es sich eine neue Version selbst. Es wartet, bis fünf Minuten niemand tippt und nichts offen ist, höchstens eine Stunde',
            en: 'When HAPulse stays open, as on a wall tablet, it picks up a new version by itself. It waits until nobody has touched it for five minutes and nothing is open, one hour at most',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: '„Was ist neu“ öffnet sich auf einem Wand-Display nicht mehr von selbst. Du findest es unter „Über HAPulse“',
            en: '“What’s new” no longer opens by itself on a wall display. You find it under “About HAPulse”',
          },
        ],
      },
    ],
  },
  {
    version: 137,
    date: '2026-12-27',
    title: { de: 'Kameraseite wie in der App', en: 'Camera page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Zeitleiste: Ereignisse sind Balken, so lang wie sie dauern. Mit zwei Fingern zoomst du hinein',
            en: 'Timeline: events are bars as long as they last. Zoom in with two fingers',
          },
          {
            de: 'Clip: Er beginnt am gezeigten Bild, du ziehst nur noch die Zeitleiste bis zum Ende',
            en: 'Clip: it begins at the picture shown, you only pull the timeline to where it ends',
          },
          {
            de: 'Tablet im Hochformat: Zeitleiste und Ereignisse stehen nebeneinander unter dem Bild',
            en: 'Tablet held upright: timeline and events side by side below the picture',
          },
          {
            de: 'Datum und Uhrzeit: aufgeräumter Kalender mit großer Uhrzeit, „Live“ hat einen eigenen Knopf',
            en: 'Date and time: a tidier calendar with a large time, “Live” has its own button',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Nach einem Sprung bleibt die Zeitleiste beim Zoomen an ihrer Stelle',
            en: 'After a jump the timeline stays in place when you zoom',
          },
          {
            de: 'Handy: Beim Scrollen über dunkle Bilder bleibt der kleine runde Knopf der Leiste gut lesbar',
            en: 'Phone: the small round button of the bar stays readable while you scroll over dark pictures',
          },
        ],
      },
    ],
  },
  {
    version: 136,
    date: '2026-12-27',
    app: 'same',
    title: { de: 'Tablet im Hochformat', en: 'Tablets held upright' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Auf einem Tablet im Hochformat stehen alle Seiten oben in einer Leiste, wie in der App auf dem iPad. Die Leiste unten und „Mehr“ entfallen dort',
            en: 'On a tablet held upright every page is in one bar at the top, as in the app on the iPad. The bar at the bottom and “More” are gone there',
          },
          {
            de: 'Die Räume öffnen sich dort als kleine Liste unter „Räume“, und die Hinweise der Übersicht stehen zu zweit nebeneinander',
            en: 'The rooms open there as a small list below “Rooms”, and the hints of the overview stand two in a row',
          },
        ],
      },
    ],
  },
  {
    version: 135,
    date: '2026-12-27',
    app: 'same',
    title: { de: 'Kleine Korrekturen: Start, Klingel, Linien', en: 'Small fixes: start, doorbell, lines' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Eine Seite, die man direkt öffnet, wartet auf die Geräte, statt kurz „Noch nichts zu sichern“ zu zeigen',
            en: 'A page opened directly waits for the devices instead of saying for a moment that there is nothing',
          },
          {
            de: 'Klingel: Läuten die Lautsprecher weiter, obwohl die Klingel aus ist, steht das in den Einstellungen und lässt sich dort ausschalten',
            en: 'Doorbell: if the speakers go on ringing although the doorbell is off, the settings say so and turn them off',
          },
          {
            de: 'Kleinigkeiten: Die Linien der Müllabholung enden vor dem Kartenrand, der Stern verdeckt in „Gerät anpassen“ keinen langen Namen mehr, und Rahmen um ausgewählte Zeilen folgen den runden Ecken',
            en: 'Details: the lines of the waste card end before its edge, the star no longer covers a long name in “Customize device”, and the frame around a focused row follows the round corners',
          },
        ],
      },
    ],
  },
  {
    version: 134,
    date: '2026-12-27',
    app: 'same',
    title: { de: 'Start ohne Ladekreis', en: 'Starting without a spinner' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Übersicht steht beim Öffnen sofort da: mit Begrüßung, Leiste und grauen Formen, bis die Werte aus Home Assistant kommen',
            en: 'The overview is there at once when you open it: with the greeting, the bar and grey shapes until the values arrive from Home Assistant',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Der Hinweis „Verbindung verloren“ verdeckt auf der Übersicht nicht mehr die Begrüßung',
            en: 'The notice “Connection lost” no longer covers the greeting on the overview',
          },
        ],
      },
    ],
  },
  {
    version: 133,
    date: '2026-12-27',
    app: 'same',
    title: { de: 'Menüs, Listen und Klingel wie in der App', en: 'Menus, lists and doorbell as in the app' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'In Menüs steht das Symbol vor dem Text, ohne Trennlinien dazwischen',
            en: 'In menus the symbol stands in front of the words, without lines in between',
          },
          {
            de: 'Trennlinien in Listen enden überall vor dem Kartenrand',
            en: 'Lines in lists end before the card’s edge everywhere',
          },
          {
            de: 'Einstellungen → Klingel: Die Lautstärke steht direkt unter ihrem Schalter, ein Haken zeigt, ob die Lautsprecher in Home Assistant eingerichtet sind',
            en: 'Settings → Doorbell: the volume stands right below its switch, a tick shows whether the speakers are set up in Home Assistant',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ist eine Klingel ausgeschaltet, klingeln auch ihre Lautsprecher nicht mehr',
            en: 'When a doorbell is switched off, its speakers no longer ring either',
          },
          {
            de: 'Der letzte Lautsprecher lässt sich abwählen, ohne dass „nicht erreichbar“ erscheint. Bleibt in Home Assistant eine alte Automation zurück, sagt HAPulse es',
            en: 'The last speaker can be deselected without “not reachable” appearing. If an old automation stays behind in Home Assistant, HAPulse says so',
          },
          {
            de: 'Geräte: Die vier Zahlen oben stehen neben einem offenen Gerät zwei und zwei statt drei und eine',
            en: 'Devices: beside an open device the four numbers at the top stand two and two instead of three and one',
          },
        ],
      },
    ],
  },
  {
    version: 132,
    date: '2026-12-27',
    app: 'same',
    title: { de: 'Heizplan einrichten wie in der App', en: 'Set up a heating plan as in the app' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Das Fenster „Heizplan einrichten“ ist kürzer und klarer: Thermostate und Fenster zum Abhaken, zwei Temperaturen, ein Knopf',
            en: 'The window “Set up heating plan” is shorter and clearer: thermostats and windows to tick, two temperatures, one button',
          },
          {
            de: 'Beim Einrichten hakt HAPulse jeden Schritt ab. Klappt einer nicht, steht dort welcher, und ein neuer Versuch macht da weiter',
            en: 'While setting up, HAPulse ticks off every step. If one fails it says which, and a new try continues there',
          },
          {
            de: 'Am Ende geht es mit einem Tipp direkt zu den Zeiten',
            en: 'At the end one tap leads straight to the times',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Hat der Raum inzwischen von einem anderen Gerät aus einen Heizplan bekommen, wird er nicht mehr überschrieben',
            en: 'If the room has got a heating plan from another device meanwhile, it is no longer overwritten',
          },
        ],
      },
    ],
  },
  {
    version: 131,
    date: '2026-12-27',
    title: { de: 'Räume und Geräte verwalten wie in der App', en: 'Managing rooms and devices as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Unter Einstellungen → Geräte ist jeder Raum eine eigene Seite. „Ausgeblendet“ und „Favoriten“ stehen gesammelt darüber',
            en: 'Under Settings → Devices every room is a page of its own. “Hidden” and “Favourites” stand together above them',
          },
          {
            de: 'Ein Tipp auf ein Gerät öffnet „Gerät anpassen“ mit Name, Favorit und „In HAPulse zeigen“. Eine kleine Kachel zeigt vorher, wie es aussieht',
            en: 'A tap on a device opens “Edit device” with name, favourite and “Show in HAPulse”. A small tile shows beforehand how it looks',
          },
          {
            de: 'Die Suche findet Geräte auch über ihren Namen in Home Assistant und ohne Rücksicht auf Akzente',
            en: 'The search also finds devices by their name in Home Assistant, and accents do not matter',
          },
        ],
      },
    ],
  },
  {
    version: 130,
    date: '2026-12-27',
    title: { de: 'Verwaltung in den Einstellungen wie in der App', en: 'Management in the settings as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Neue Seite „Verbindungen“ für Admins: Zuhause, Kameras, Musik und Assistent auf einen Blick. Was fehlt, richtest du dort ein, auch einen eigenen Music-Assistant-Server',
            en: 'New page “Connections” for admins: home, cameras, music and assistant at a glance. What is missing is set up there, a Music Assistant server of your own too',
          },
          {
            de: '„Sicherung laden“ zeigt vorher, was sich ändert, und lässt sich zurücknehmen, solange HAPulse offen ist',
            en: '“Load backup” shows beforehand what changes, and can be taken back while HAPulse stays open',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: '„Einstellungen für alle“ zeigt, für wen sie gelten und wer zuletzt etwas geändert hat. Die Sicherung steht für Admins jetzt dort',
            en: '“Settings for everyone” shows whom they apply to and who changed something last. For admins the backup is there now',
          },
          {
            de: '„Name und Farbe“ auf einer Seite: Name, Akzentfarbe und Symbol mit einer kleinen Vorschau. Die Akzentfarbe stand bisher unter „Darstellung“',
            en: '“Name and color” on one page: name, accent colour and symbol with a small preview. The accent colour used to be under “Appearance”',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Eine geladene Sicherung setzt keine Adressen mehr zurück. „Für alle im Haus“ lässt sich nur noch einschalten, wenn dieses Gerät alle Zugänge kennt; vorher konnten andere Admins ihre verlieren',
            en: 'A loaded backup no longer resets addresses. “For everybody at home” can only be switched on when this device knows every access token; before, other admins could lose theirs',
          },
        ],
      },
    ],
  },
  {
    version: 129,
    date: '2026-12-27',
    title: { de: 'Wetter und Alarm wie in der App', en: 'Weather and alarm as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Wetter: Unter der Begrüßung steht auch, wann es sich ändert, zum Beispiel „Regen ab 17 Uhr“',
            en: 'Weather: the line below the greeting also says when it changes, such as “Rain from 5 PM”',
          },
          {
            de: 'Das Wetter-Fenster zeigt die Stunden als Kurve, die Tage als Balken, dazu Sonne, Wind, UV und Luftdruck',
            en: 'The weather window shows the hours as a curve, the days as bars, plus sun, wind, UV and pressure',
          },
          {
            de: 'Alarm: Die Arten stehen als Liste mit Häkchen, im Fenster darüber ein großes Schild mit dem Zustand',
            en: 'Alarm: the modes are a list with a check mark, in the window below a large shield with the state',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Hauptraum: Auf schmalen Handys ragt der Pausenknopf nicht mehr über den Rand der Karte',
            en: 'Main room: on narrow phones the pause button no longer sticks out of the card',
          },
        ],
      },
    ],
  },
  {
    version: 128,
    date: '2026-12-27',
    title: { de: 'Klima, Rollläden und Hauptraum zum Anfassen', en: 'Climate, blinds and main room to get hold of' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Klima: Die Zieltemperatur lässt sich am Ring ziehen, die Räume stehen als Leiste zum Wischen darunter',
            en: 'Climate: drag the target temperature on the ring, the rooms are a strip to swipe below it',
          },
          {
            de: 'Rollläden: Ein Bild des Fensters zeigt, wie weit der Rollladen unten ist, und lässt sich ziehen',
            en: 'Blinds: a picture of the window shows how far the blind is down, and you can pull it',
          },
          {
            de: 'Hauptraum: Der Raumname steht als Titel über der Karte und öffnet den Raum',
            en: 'Main room: the room’s name is the title above the card and opens the room',
          },
          {
            de: 'Das Fenster „Klima“ zeigt auch die Luftfeuchte, das Fenster „Rollläden“ ordnet nach Räumen',
            en: 'The “Climate” window shows the humidity too, the “Blinds” window is sorted by room',
          },
          {
            de: 'Klima und Rollläden stehen nicht mehr auf der Übersicht, wenn es keine passenden Geräte gibt',
            en: 'Climate and blinds are no longer on the overview when there are no such devices',
          },
        ],
      },
    ],
  },
  {
    version: 127,
    date: '2026-12-27',
    title: { de: 'Übersicht mit Begrüßung und Tageslicht', en: 'Overview with a greeting and daylight' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Übersicht begrüßt dich mit Datum und Vornamen, der Hintergrund oben folgt der Tageszeit',
            en: 'The overview greets you with the date and your first name, the background at the top follows the time of day',
          },
          {
            de: 'Die Chips haben zwei Zeilen und einen Kreis, der bei einem Zustand Farbe bekommt',
            en: 'The chips have two lines and a circle that takes a colour when there is something to tell',
          },
          {
            de: 'Die Kartentitel sind größer und selbst antippbar, der Link „Alle anzeigen“ daneben entfällt',
            en: 'The card titles are larger and open their page themselves, the link “See all” beside them is gone',
          },
          {
            de: 'Die Chips stehen nur noch auf der Übersicht, das Wetter dort unter der Begrüßung',
            en: 'The chips are on the overview only, the weather is below the greeting there',
          },
        ],
      },
      {
        kind: 'added',
        items: [
          {
            de: 'Neuer Chip „Klima“ mit den Temperaturen vom kältesten bis zum wärmsten Raum',
            en: 'New chip “Climate” with the temperatures from the coldest to the warmest room',
          },
        ],
      },
    ],
  },
  {
    version: 126,
    date: '2026-12-26',
    title: { de: 'Räume: jedes Gerät eine Kachel', en: 'Rooms: a tile for every device' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Jedes Gerät im Raum ist eine Kachel wie auf der Übersicht: Tippen schaltet, gedrückt halten oder Rechtsklick öffnet das Menü mit den Details',
            en: 'Every device in a room is a tile like on the overview: a tap switches it, a long press or right click opens the menu with the details',
          },
          {
            de: 'Helligkeit, Farbe, Heizmodus, Lautstärke und Wiedergabe stehen in den Details, die Zieltemperatur weiter direkt auf der Kachel',
            en: 'Brightness, colour, heating mode, volume and playback are in the details, the target temperature stays on the tile',
          },
          {
            de: 'Schlösser und Garagentore öffnen erst die Details, dort wird wie bisher nachgefragt',
            en: 'Locks and garage doors open their details first, where the question before opening stays',
          },
          {
            de: 'Oben steht der Raumname mit Temperatur und Feuchte, das Licht des Raums schaltet man neben der Überschrift „Licht“',
            en: 'The room name stands at the top with temperature and humidity, the lights of the room are switched beside the "Lights" heading',
          },
          {
            de: 'Kurze Abschnitte stehen auf Tablet und Desktop nebeneinander, die Chips oben nur noch auf den Hauptseiten',
            en: 'Short sections stand side by side on tablet and desktop, the chips at the top only on the main pages',
          },
        ],
      },
    ],
  },
  {
    version: 125,
    date: '2026-12-26',
    title: { de: 'Energie: Werte im Diagramm ablesen', en: 'Energy: read values off the charts' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Mit dem Finger seitlich über ein Diagramm fahren oder die Maus darauf halten zeigt Zeitpunkt und Wert, bei Verbrauch, Solar und Ladezustand',
            en: 'Drawing a finger sideways over a chart or pointing the mouse at it shows the time and the value, for consumption, solar and the charge level',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Jede Karte ist so hoch wie ihr Inhalt, die nächste rückt nach',
            en: 'Every card is as tall as its content, the next one moves up',
          },
          {
            de: 'Gerätenamen haben mehr Platz, und ihre Balken beginnen alle an derselben Stelle',
            en: 'Device names have more room, and their bars all start at the same place',
          },
        ],
      },
    ],
  },
  {
    version: 124,
    date: '2026-12-26',
    title: { de: 'Übersicht: Energie einrichten im neuen Stil', en: 'Overview: energy setup in the new style' },
    app: 'web',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Ist in Home Assistant noch kein Energie-Dashboard eingerichtet, zeigt die Übersicht denselben Hinweis wie die Seite „Energie“. Die alte Energiekarte ist entfernt',
            en: 'If Home Assistant has no energy dashboard yet, the overview shows the same note as the Energy page. The old energy card is gone',
          },
        ],
      },
    ],
  },
  {
    version: 123,
    date: '2026-12-24',
    title: { de: 'Sicherheit: keine Lücke mehr am Desktop', en: 'Security: no gap on the desktop any more' },
    app: 'same', // since F148 the app fills the gap too
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Personen, Türen und Fenster stehen auf breiten Bildschirmen wieder neben dem Alarm statt erst unter den Kameras',
            en: 'On wide screens people, doors and windows are beside the alarm again instead of below the cameras',
          },
        ],
      },
    ],
  },
  {
    version: 122,
    date: '2026-12-24',
    title: { de: 'Haustür: Fingerabdrücke, Gäste und Türkontakt', en: 'Front door: fingerprints, guests and door contact' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Fingerabdrücke je Person ansehen, umbenennen, löschen und neu anlernen. Beim Anlernen füllt sich ein Kreis mit jedem Auflegen, wie der Ring am Sensor',
            en: 'See, rename, delete and enrol fingerprints for each person. While enrolling, a circle fills with every touch, like the ring at the sensor',
          },
          {
            de: 'Gäste mit Ablaufdatum: bis heute Abend, eine Woche, bis zu einem Tag oder ohne Ende. Läuft einer ab, erscheint ein Hinweis auf der Übersicht',
            en: 'Guests with an end date: until tonight, one week, until a day or without an end. When one runs out, the overview shows a hint',
          },
          {
            de: 'Mit einem Türkontakt zeigt die Seite „Tür offen“, und der Summer läuft, bis die Tür aufgeht. Den Kontakt wählst du unter „Technik“',
            en: 'With a door contact the page shows “Door open”, and the buzzer runs until the door opens. You choose the contact under “Technical”',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ohne Verbindung sagt „Öffnen“ das sofort. Vorher konnte die Tür verspätet aufgehen, sobald die Verbindung zurück war',
            en: 'Without a connection, “Open” says so at once. Before, the door could open late, as soon as the connection was back',
          },
        ],
      },
    ],
  },
  {
    version: 121,
    date: '2026-12-24',
    title: { de: 'Wetter: Vorhersage wieder da', en: 'Weather: the forecast is back' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Das Wetterfenster zeigt wieder die Vorhersage für die nächsten Tage, Home Assistant liefert sie inzwischen auf einem anderen Weg',
            en: 'The weather window shows the forecast for the next days again, Home Assistant now delivers it in a different way',
          },
          {
            de: 'Niederschlag unter 10 mm steht mit einer Nachkommastelle da, zum Beispiel 0,5 mm',
            en: 'Precipitation below 10 mm has one decimal, for example 0.5 mm',
          },
        ],
      },
    ],
  },
  {
    version: 120,
    date: '2026-12-24',
    title: { de: 'Sicherheit: wie in der App', en: 'Security: as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Jede Karte ist so hoch wie ihr Inhalt, die nächste rückt nach',
            en: 'Every card is as tall as its content, the next one moves up',
          },
          {
            de: 'Die Kameras haben eine Überschrift, der Raum steht unter dem Namen',
            en: 'The cameras have a heading, the room is below the name',
          },
          {
            de: 'Die Zahl neben Türen, Fenstern und Bewegung ist farbig, sobald etwas offen ist oder sich bewegt',
            en: 'The number beside doors, windows and motion is coloured as soon as something is open or moving',
          },
          {
            de: 'Lange Namen von Türen, Fenstern und Meldern brechen um statt abgeschnitten zu werden',
            en: 'Long names of doors, windows and detectors wrap instead of being cut off',
          },
        ],
      },
    ],
  },
  {
    version: 119,
    date: '2026-12-24',
    title: { de: 'Übersicht: wie in der App', en: 'Overview: as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Jeder Raum ist ein Abschnitt mit seinen Lichtern, Schaltern, Lüftern und Medien als Kacheln: links schalten, rechts öffnen',
            en: 'Every room is a section with its lights, switches, fans and players as tiles: switch on the left, open on the right',
          },
          {
            de: 'Favoriten: alle deine Favoriten, auch die ausgeschalteten',
            en: 'Favourites: all of your favourites, also those that are off',
          },
          {
            de: 'Sicherheit: Schlösser, Garage, Fenster und Türen öffnen ihr Fenster',
            en: 'Security: locks, garage, windows and doors open their window',
          },
          {
            de: 'Aktivität: ein Tipp öffnet das Gerät',
            en: 'Activity: a tap opens the device',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Oben steht der Name deines Zuhauses statt der Begrüßung',
            en: "The top shows your home's name instead of the greeting",
          },
          {
            de: 'Hinweise, Sicherheit, Müllabholung und Aktivität sehen auf Handy, Tablet und Desktop gleich aus',
            en: 'Hints, security, waste collection and activity look the same on phone, tablet and desktop',
          },
        ],
      },
    ],
  },
  {
    version: 118,
    date: '2026-12-24',
    title: { de: 'Musik: die Seite wie in der App', en: 'Music: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: '„Wo soll es spielen?“: Lautsprecher zusammen spielen lassen oder die Musik samt Warteschlange umziehen',
            en: '"Where should it play?": let speakers play together or move the music with its queue',
          },
          {
            de: 'Die ganze Warteschlange auch ohne direkte Verbindung zu Music Assistant (ab Home Assistant 2026.12)',
            en: 'The whole queue even without a direct connection to Music Assistant (Home Assistant 2026.12 and later)',
          },
          {
            de: 'Die Suche findet Künstler, Alben, Titel, Playlists und Radio zugleich',
            en: 'The search finds artists, albums, titles, playlists and radio at once',
          },
          {
            de: 'Unter Alben und Titeln steht, von wem sie sind',
            en: 'Albums and titles show who they are by',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Der Kopf trägt die Farben des Covers, das in der Pause kleiner wird; die Bibliothek steht in Regalen, „Alle“ öffnet eine eigene Seite',
            en: 'The head takes the colours of the cover, which shrinks in a pause; the library stands in shelves, "All" opens a page of its own',
          },
          {
            de: 'Musik steht im Kopf vor dem Fernsehton, und wen man gerade bedient, der bleibt dort',
            en: 'Music goes before the television\'s sound in the head, and the speaker you are using stays there',
          },
          {
            de: 'Die Lautstärke eines Raums behält den Unterschied zwischen seinen Lautsprechern; wer sie verstellt, hebt die Stummschaltung auf',
            en: 'The volume of a room keeps the difference between its speakers; changing it ends the muting',
          },
          {
            de: 'Pausierte Musik bleibt beim Umziehen pausiert',
            en: 'Paused music stays paused when it moves',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Lautsprecher, den Home Assistant über Sonos und über Music Assistant kennt, steht nur noch einmal da',
            en: 'A speaker that Home Assistant knows through Sonos and through Music Assistant is listed only once',
          },
          {
            de: 'Titel, die der Lautsprecher schon festhält, lassen sich nicht mehr ziehen und springen nicht mehr zurück',
            en: 'Titles the speaker already holds can no longer be dragged and no longer jump back',
          },
          {
            de: 'System: „Nicht verfügbar“, „Batterien“ und „Aktivität“ nutzen auf dem Tablet im Hochformat die ganze Breite',
            en: 'System: "Unavailable", "Batteries" and "Activity" use the full width on an upright tablet',
          },
        ],
      },
    ],
  },
  {
    version: 117,
    date: '2026-12-24',
    title: { de: 'Pool: die Seite wie in der App', en: 'Pool: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Am Ring eines Zeitplans lässt sich eine ganze Laufzeit verschieben, auch bei Heizung und Akku',
            en: 'On the ring of a schedule a whole period can be moved, also for the heating and the battery',
          },
          {
            de: 'Laufzeit pro Tag: mit dem Finger über die Balken fahren zeigt jeden Tag',
            en: 'Runtime per day: a finger drawn across the bars shows each day',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Läuft die Pumpe, bewegt sich das Wasser in ihrem Symbol, und daneben steht die Laufzeit von heute',
            en: 'While the pump runs, the water in its symbol moves, with today\'s runtime beside it',
          },
          {
            de: 'Werte ändern überall mit − und + in einer Kapsel, Erklärungen stehen unter der Karte',
            en: 'Values change with − and + in one capsule everywhere, explanations stand below the card',
          },
          {
            de: 'Zeitplan auf einen Blick: Tage, Zeiten und ein Balken für den Tag, ein Tipp öffnet ihn zum Bearbeiten',
            en: 'The schedule at a glance: days, times and a bar for the day, a tap opens it for editing',
          },
          {
            de: 'Auf Tablet und Desktop zwei Spalten, die Laufzeit pro Tag darunter über die ganze Breite',
            en: 'Two columns on tablet and desktop, the runtime per day below across the full width',
          },
          {
            de: 'Ist die Pumpe in 14 Tagen nicht gelaufen, entfällt das leere Diagramm',
            en: 'When the pump has not run for 14 days, the empty chart is gone',
          },
        ],
      },
    ],
  },
  {
    version: 116,
    date: '2026-12-24',
    title: { de: 'Geteilte Zugänge bleiben aktuell', en: 'Shared logins stay up to date' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ersetzt oder entfernt ein Admin den geteilten Zugang zu Music Assistant oder Sentinel, stellt ein noch offenes Browserfenster eines Admins den alten nicht mehr wieder her',
            en: 'When an admin replaces or removes the shared login for Music Assistant or Sentinel, an admin’s browser window that is still open no longer puts the old one back',
          },
        ],
      },
    ],
  },
  {
    version: 115,
    date: '2026-12-24',
    title: { de: 'Geräte: die Seite wie in der App', en: 'Devices: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Im Gerätefenster öffnet ein Tipp auf den Namen die Details mit Verlauf',
            en: 'In a device\'s window a tap on a name opens the details with their history',
          },
          {
            de: 'Ein Gerät, von dem nichts erreichbar ist, zeigt „Nicht verfügbar“. Ausgeblendete Geräte lassen sich über das Menü oben rechts wieder zeigen',
            en: 'A device that does not answer at all says "Unavailable". Hidden devices can be shown again from the menu at the top right',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Geräte stehen je Raum in einer Liste, auf Wunsch als Kacheln. Geräte ohne Raum haben eine eigene Seite, die Suche findet sie trotzdem',
            en: 'The devices are listed by room, or as tiles. Devices without a room have a page of their own, the search still finds them',
          },
          {
            de: 'Symbol und Farbe zeigen, was das Gerät ist und gerade tut: Licht gelb, Heizen orange, Wiedergabe blau, offenes Schloss rot',
            en: 'Symbol and colour show what the device is and does: light yellow, heating orange, playing blue, an open lock red',
          },
          {
            de: 'Das Gerätefenster ist aufgeräumt: Namen ohne den Gerätenamen davor, Favorit und Ausblenden erst nach „Bearbeiten“',
            en: 'The device\'s window is tidier: names without the device\'s in front, favourite and hide only after "Edit"',
          },
        ],
      },
    ],
  },
  {
    version: 114,
    date: '2026-12-24',
    title: { de: 'Automationen: die Seite wie in der App', en: 'Automations: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Der heutige Tag als Balken: wie oft in jeder Stunde etwas gelaufen ist. Ein Tipp auf eine Stunde nennt die häufigste Automation',
            en: 'Today as bars: how much ran in every hour. A tap on an hour names the busiest automation',
          },
          {
            de: 'Letzte Aktivität sagt in Worten, was eine Automation ausgelöst hat. „Alle“ zeigt jeden Lauf des Tages nach Stunden',
            en: 'Recent activity says in words what started an automation. "All" shows every run of the day by the hour',
          },
          {
            de: 'Ein Tipp auf eine Automation öffnet ihr Fenster mit Schalter, Tagesverlauf, Auslösern und den letzten Läufen',
            en: 'A tap on an automation opens its window with the switch, its day, its triggers and the latest runs',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Suche und Filter stehen im Seitenkopf. In ihrer eigenen Kategorie steht eine Automation ohne deren Namen davor, mit Uhrzeit statt „vor 5 Min.“',
            en: 'Search and filter are in the page head. Within its own category an automation drops that name in front and shows a time instead of "5m ago"',
          },
          {
            de: 'Eine Automation, die Home Assistant nicht laden konnte, heißt „Nicht verfügbar“ und zählt nicht mehr als deaktiviert',
            en: 'An automation Home Assistant could not load says "Unavailable" and no longer counts as disabled',
          },
          {
            de: 'Karten sind eine Spalte breit und stehen ohne Lücken untereinander, solange niemand die Seite anders eingerichtet hat',
            en: 'Cards are one column wide and stack without gaps as long as nobody arranged the page otherwise',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Szenen auf einem Tablet im Hochformat: keine Lücken mehr unter kürzeren Räumen',
            en: 'Scenes on an upright tablet: no more gaps below shorter rooms',
          },
        ],
      },
    ],
  },
  {
    version: 113,
    date: '2026-12-24',
    title: { de: 'Sicherheit bearbeiten und Zurück von der Kamera', en: 'Editing security and the way back from a camera' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Sicherheit bearbeiten: Die Leiste der Haustür liegt nicht mehr auf der Karte',
            en: 'Editing security: the front door\'s bar no longer covers its card',
          },
          {
            de: 'Zurück von der Kamera springt die Übersicht nicht mehr, wenn ein Raum noch keinen Heizplan hat',
            en: 'Going back from a camera no longer moves the overview when a room has no heating plan yet',
          },
          {
            de: 'Zeitplan und Messquellen färben sich unter dem Mauszeiger nicht mehr wie ein Knopf',
            en: 'Schedule and sources no longer tint under the mouse pointer like a button',
          },
        ],
      },
    ],
  },
  {
    version: 112,
    date: '2026-12-24',
    title: { de: 'System: die Seite wie in der App', en: 'System: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Aktivität, Batterien und nicht verfügbare Geräte haben eigene Seiten hinter ihren Karten. Was nicht verfügbar ist, steht dort nach Raum und nach Integration',
            en: 'Activity, batteries and unavailable devices have pages of their own behind their cards. What is unavailable is listed there by room and by integration',
          },
          {
            de: 'Jede Batterie zeigt ihren Verlauf über ein halbes Jahr und meldet, wenn sie ungewöhnlich schnell leer wird',
            en: 'Every battery shows its last half year and says so when it empties unusually fast',
          },
          {
            de: 'Die Tafel nennt die Version von Home Assistant, ein Tipp auf CPU, RAM oder Speicher öffnet den Verlauf',
            en: 'The head names the Home Assistant version, and a tap on CPU, RAM or storage opens its history',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Batterien heißen nach ihrem Gerät und zeigen die Ladung als Ring. CPU, RAM und Speicher stehen nur noch in der Tafel',
            en: 'Batteries are named after their device and show their charge as a ring. CPU, RAM and storage are only in the head now',
          },
          {
            de: 'Karten sind eine Spalte breit und stehen ohne Lücken untereinander, solange niemand die Seite anders eingerichtet hat',
            en: 'Cards are one column wide and stack without gaps unless someone arranged the page differently',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Der Systemmonitor zeigt IP-Adressen ganz und den letzten Start in Worten',
            en: 'The system monitor shows whole IP addresses and the last start in words',
          },
        ],
      },
    ],
  },
  {
    version: 111,
    date: '2026-12-24',
    title: { de: 'Aktivität der Rollläden besser lesbar', en: 'Blinds: activity easier to read' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'In der Aktivität eines Rollladens ist der Punkt für „Geschlossen“ jetzt hell. Vorher war er kaum von „Offen“ zu unterscheiden',
            en: 'In a blind’s activity the dot for “Closed” is now pale. Before, it could hardly be told from “Open”',
          },
        ],
      },
    ],
  },
  {
    version: 110,
    date: '2026-12-24',
    title: { de: 'Szenen: die Seite wie in der App', en: 'Scenes: the page as in the app' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Die Seite „Szenen“ zeigt, welche Szene gerade „Aktiv“ ist und wie viele Geräte jede schaltet. Die Tafel nennt die letzte Szene mit Farbe, Raum und Zeit',
            en: 'The Scenes page shows which scene is “Active” and how many devices each one switches. The head names the last scene with its colour, room and time',
          },
          {
            de: 'Ein Tipp auf den Raumnamen öffnet den Raum, ein Tipp auf einen Eintrag der letzten Aktivität die Details der Szene',
            en: 'A tap on the room name opens the room, a tap on an entry of the recent activity the details of the scene',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Szenen sehen auf der Übersicht, im Raum und auf ihrer Seite gleich aus. Der Raumname steht nicht mehr doppelt im Namen, lange Namen gehen über zwei Zeilen',
            en: 'Scenes look the same on the overview, in a room and on their page. The room is no longer repeated in the name, and long names take two lines',
          },
          {
            de: 'Räume stehen ohne Lücken untereinander, und nach einer Woche steht das Datum statt der Zahl der Tage',
            en: 'Rooms stack without gaps, and after a week the date replaces the number of days',
          },
          {
            de: 'Ohne Szenen steht dort, wie man welche anlegt, statt einer Tafel mit Nullen',
            en: 'Without scenes the page says how to add some instead of showing zeros',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Eine Szene, die nicht verfügbar ist, sagt das und lässt sich nicht mehr auslösen',
            en: 'A scene that is unavailable says so and can no longer be activated',
          },
        ],
      },
    ],
  },
  {
    version: 109,
    date: '2026-12-24',
    title: { de: 'System: Batterien ohne Meldung', en: 'System: batteries that report nothing' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Die Karte „Batterien“ nennt jetzt auch die Batterien, von denen Home Assistant keinen Ladestand bekommt, zum Beispiel „7 ohne Meldung“. Ein Tipp zeigt ihre Namen, ein weiterer den Verlauf',
            en: 'The Batteries card now also counts the batteries that send Home Assistant no charge, such as “7 not reporting”. A tap shows their names, another one the history',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Tage stehen ausgeschrieben da: „Vor 191 Tagen“ statt „Vor 191T“',
            en: 'Days are written out: “191 days ago” instead of “191d ago”',
          },
          {
            de: 'Die Batterien heißen so, wie du sie geschrieben hast („iPad“ statt „IPad“), und zeigen ihre eigenen Namen aus den Einstellungen',
            en: 'Batteries are spelled the way you wrote them (“iPad”, not “IPad”) and show their own names from the settings',
          },
        ],
      },
    ],
  },
  {
    version: 108,
    date: '2026-12-23',
    title: { de: 'Szenen: passende Symbole und Räume zuerst', en: 'Scenes: fitting symbols, rooms first' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Szenen bekommen auch bei deutschen Namen ein passendes Symbol mit Farbe, zum Beispiel „Schlafen“, „Kochen“, „Heimkommen“ oder „Filmabend“',
            en: 'Scenes get a fitting symbol and colour for German names too, and for more kinds such as cooking, leaving or coming home',
          },
          {
            de: 'Die Seite „Szenen“ zeigt zuerst die Räume mit ihren Szenen und darunter die letzte Aktivität. Eine eigene Reihenfolge bleibt',
            en: 'The Scenes page shows the rooms with their scenes first and the recent activity below. Your own order stays',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Eigene Namen von Szenen stehen jetzt auch auf der Seite „Szenen“',
            en: 'Your own names for scenes now show on the Scenes page, too',
          },
          {
            de: '„Heute genutzt“ über der letzten Aktivität zählt nur noch die Szenen von heute. Eine nicht erreichbare Szene gilt nicht mehr als genutzt',
            en: '“Used today” above the recent activity counts only today’s scenes. An unavailable scene no longer counts as used',
          },
        ],
      },
    ],
  },
  {
    version: 107,
    date: '2026-12-23',
    title: { de: 'Haustür: eigene Seite unter „Sicherheit“', en: 'Front door: a page of its own in “Security”' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Kennt Home Assistant einen Türcontroller mit ESPHome, steht die Haustür auf „Sicherheit“ direkt unter dem Überblick, mit „Öffnen“. Ein Tipp auf die Zeile öffnet ihre Seite',
            en: 'When Home Assistant knows a door controller running ESPHome, the front door is right below the overview in “Security”, with “Open”. Tapping the row opens its page',
          },
          {
            de: 'Die Seite zeigt das Bild der Klingel, ob verriegelt ist, wer zuletzt geöffnet und wann es geklingelt hat',
            en: 'The page shows the doorbell picture, whether the door is locked, who opened it last and when the bell rang',
          },
          {
            de: 'Dort stellst du auch ein, wie hell Namensschild und Klingelknopf bei Dunkelheit leuchten. Admins sehen dazu den Zustand der Technik und starten den Controller neu',
            en: 'It also sets how bright the name plate and the bell button are in the dark. Admins also see the state of the hardware and restart the controller',
          },
          {
            de: 'Ohne Türcontroller ändert sich nichts',
            en: 'Without a door controller nothing changes',
          },
        ],
      },
    ],
  },
  {
    version: 106,
    date: '2026-12-23',
    title: { de: 'Automationen: „heute ausgeführt“ zählt richtig', en: 'Automations: “ran today” counts correctly' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: '„Heute ausgeführt“ über der letzten Aktivität zählt alle Automationen, die heute gelaufen sind. Bisher zählte es die Zeilen der Liste, also höchstens 8 und auch solche von gestern',
            en: '“Ran today” above the recent activity counts every automation that ran today. Until now it counted the rows of the list, so 8 at most, including those from yesterday',
          },
        ],
      },
    ],
  },
  {
    version: 105,
    date: '2026-12-23',
    title: { de: 'Rollläden in Grau', en: 'Blinds in grey' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Im Detail eines Rollladens sind Symbol, Verlauf und Aktivität grau. Gelb steht für Licht, Orange für Heizen',
            en: 'In a blind’s details the symbol, history and activity are grey. Yellow stands for light, orange for heating',
          },
        ],
      },
    ],
  },
  {
    version: 104,
    date: '2026-12-23',
    title: { de: 'Einstellungen: Liste nicht mehr abgeschnitten', en: 'Settings: list no longer cut off' },
    app: 'web',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'In breiten Fenstern bleibt die Liste links stehen, wenn du die Seite daneben scrollst; vorher war sie unten mitten in einer Karte abgeschnitten',
            en: 'In wide windows the list on the left stays in place while you scroll the page beside it; before, it was cut off at the bottom in the middle of a card',
          },
          {
            de: 'Titel und Suchfeld der Liste bleiben dabei lesbar',
            en: 'The title and the search field of the list stay readable',
          },
        ],
      },
    ],
  },
  {
    version: 103,
    date: '2026-12-23',
    title: { de: 'Pool: nicht erreichbare Pumpe', en: 'Pool: pump that cannot be reached' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Antwortet die Poolpumpe nicht, steht dort „Nicht verfügbar“ statt „Aus“, mit dem Grund darunter',
            en: 'When the pool pump does not respond, it says “Unavailable” instead of “Off”, with the reason below',
          },
          {
            de: '„Manuell“ und die Schalter der Verwaltung sind so lange gesperrt; Modus, Filterzeit und Zeitplan gehen weiter',
            en: '“Manual” and the admin switches are locked until it is back; mode, filter time and schedule keep working',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Der Pool-Modus heißt überall „Aus“, „Automatik“ und „Manuell“, in der Sprache der Oberfläche statt im Wortlaut aus Home Assistant',
            en: 'The pool mode reads “Off”, “Automatic” and “Manual” everywhere, in the interface language instead of the wording from Home Assistant',
          },
        ],
      },
    ],
  },
  {
    version: 102,
    date: '2026-12-23',
    title: { de: 'Pool: Zeitplan zeigt sich richtig', en: 'Pool: the schedule shows correctly' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Der Pool-Zeitplan erscheint in der Minute, in der er schaltet, nicht mehr als ausgeschaltet',
            en: 'The pool schedule no longer shows as off during the minute in which it switches',
          },
          {
            de: 'Ein Pool-Zeitplan ohne Zeiten kündigt keine „Nächste Aktion“ mehr an',
            en: 'A pool schedule without times no longer announces a “Next action”',
          },
        ],
      },
    ],
  },
  {
    version: 101,
    date: '2026-12-22',
    title: { de: 'Türen, Fenster und Schlösser ohne Verbindung', en: 'Doors, windows and locks without a connection' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Eine Tür oder ein Fenster ohne Verbindung galt als geschlossen. Jetzt steht dort gelb „Nicht erreichbar“, in der Übersicht, im Fenster „Türen & Fenster“, auf der Seite „Sicherheit“ und im Raum',
            en: 'A door or window without a connection counted as closed. It now says “Not reachable” in amber, in the overview, the “Doors & windows” window, on the Security page and in the room',
          },
          {
            de: 'Ein Schloss ohne Verbindung heißt „Nicht erreichbar“ statt „Störung“. „Störung“ steht nur noch da, wenn ein Schloss klemmt',
            en: 'A lock without a connection says “Not reachable” instead of “Fault”. “Fault” now only appears when a lock is jammed',
          },
        ],
      },
    ],
  },
  {
    version: 100,
    date: '2026-12-22',
    title: { de: 'Eigene Gerätenamen überall', en: 'Your own device names everywhere' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Name, den du in den Einstellungen vergeben hast, steht jetzt auch in den Fenstern der Übersicht, in Hinweisen, auf der Seite „Sicherheit“ und in Rückfragen wie „Haustür öffnen?“. Vorher stand dort der Name aus Home Assistant',
            en: 'A name you set in the settings now also appears in the overview’s windows, in hints, on the Security page and in questions like “Open the front door?”. Before, the name from Home Assistant was shown there',
          },
        ],
      },
    ],
  },
  {
    version: 99,
    date: '2026-12-22',
    title: { de: 'Einstellungen als kurze Liste mit Unterseiten', en: 'Settings as a short list with pages of their own' },
    app: 'later',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Oben steht, wer angemeldet ist, ob die Verbindung steht, wie viele Räume und Geräte es gibt und was neu ist. Die Suche findet jede Einstellung, „Gong“ führt zum Beispiel zur Klingel',
            en: 'At the top you see who is signed in, whether the connection is up, how many rooms and devices there are and what is new. The search finds every setting, “chime” for example leads to the doorbell',
          },
          {
            de: 'Räume sortierst du durch Ziehen am Griff, das Auge blendet einen Raum aus',
            en: 'Sort rooms by dragging the handle, the eye hides a room',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Jede Zeile führt auf eine eigene Seite: Für dich, Zuhause und für Admins die Verwaltung. Auf dem iPad im Querformat und am Computer stehen Liste und Seite nebeneinander',
            en: 'Every row opens a page of its own: For you, Home and, for admins, Administration. On an iPad in landscape and on a computer the list and the page stand side by side',
          },
          {
            de: 'Hell, Dunkel oder Automatisch wählt jedes Gerät selbst, ein Admin gibt es nicht mehr vor. Bisherige Geräte behalten ihr Aussehen, neue beginnen mit Automatisch',
            en: 'Every device picks light, dark or automatic itself, an admin no longer sets it. Devices you already use keep their look, new ones start with automatic',
          },
          {
            de: 'Für die Akzentfarbe gibt es acht Farben statt eines Reglers, eine früher eingestellte eigene Farbe bleibt',
            en: 'The accent colour has eight colours instead of a slider, a colour you set earlier stays',
          },
          {
            de: 'Der Schalter „Bearbeiten“ ist weg: Admins bearbeiten jede Seite über ihren Knopf „Bearbeiten“, nur dann erscheinen ausgeblendete Geräte. Die Seite „Geräte“ hat dafür jetzt auch einen',
            en: 'The “Editing” switch is gone: admins edit every page with its own “Edit” button, and only then do hidden devices show. The Devices page now has one, too',
          },
        ],
      },
    ],
  },
  {
    version: 98,
    date: '2026-12-22',
    title: { de: 'Sicherheit: „Alle entriegeln“ entfällt', en: 'Security: no more “Unlock all”' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Der Knopf „Alle entriegeln“ auf der Seite „Sicherheit“ ist weg, weil er auch einen Türöffner ausgelöst hätte. Einzelne Schlösser entriegelst du wie bisher in der Liste, mit Rückfrage; „Alle verriegeln“ bleibt',
            en: 'The “Unlock all” button on the Security page is gone, because it would also have triggered a door opener. Single locks are still unlocked in the list, with a confirmation; “Lock all” stays',
          },
        ],
      },
    ],
  },
  {
    version: 97,
    date: '2026-12-22',
    title: { de: 'Klingeln in der Kamera-Zeitleiste', en: 'Doorbell presses on the camera timeline' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Jedes Klingeln ist in Sentinel ein eigenes Ereignis „Klingel“ mit Glocke und Bild. Es steht in der Zeitleiste und in der Ereignisliste der Klingelkamera ganz vorn und hat einen eigenen Filter. Die Wiedergabe beginnt 10 Sekunden vor dem Klingeln',
            en: 'Every doorbell press is its own Sentinel event "Doorbell" with a bell and a picture. It sits first on the doorbell camera\'s timeline and in its event list and has its own filter. Playback starts 10 seconds before the press',
          },
        ],
      },
    ],
  },
  {
    version: 96,
    date: '2026-12-22',
    title: { de: 'Klingel auf Lautsprechern', en: 'Doorbell on speakers' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Unter Einstellungen → Klingel wählen Admins Lautsprecher (Sonos und andere, die Durchsagen können) und eine Lautstärke. HAPulse richtet dafür eine Automation in Home Assistant ein: beim Klingeln spielt der Gong als Durchsage, auch wenn kein HAPulse offen ist, und laufende Musik geht danach weiter',
            en: 'Under Settings → Doorbell admins pick speakers (Sonos and others that can announce) and a volume. HAPulse sets up an automation in Home Assistant for it: when someone rings, the chime plays as an announcement even when no HAPulse is open, and music carries on afterwards',
          },
        ],
      },
    ],
  },
  {
    version: 95,
    date: '2026-12-22',
    title: { de: 'Kamera-Ereignisse öffnen ohne Hänger', en: 'Camera events open without a hang' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Kamera-Ereignis oder eine Kamera bleibt beim Öffnen nicht mehr gelegentlich 12 Sekunden beim Laden stehen',
            en: 'Opening a camera event or a camera no longer sometimes stays on loading for 12 seconds',
          },
        ],
      },
    ],
  },
  {
    version: 94,
    date: '2026-12-22',
    title: { de: 'Klingel: Ton an einer Stelle', en: 'Doorbell: sound in one place' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Admins stellen unter Einstellungen → Klingel ein, wo es klingelt: den Gong der Klingel (Reolink Chime) an oder aus, seine Lautstärke und „Anhören“, den Gong auf Wand-Displays mit Lautstärke und den Gong auf Handys und Computern',
            en: 'Under Settings → Doorbell admins set where it rings: the doorbell’s own chime (Reolink Chime) on or off, its volume and “Play”, the chime on wall displays with a volume, and the chime on phones and computers',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Das Klingelfenster erscheint auf jedem Gerät, auf dem HAPulse offen ist; „Bei Klingeln anzeigen“ am Gerät entfällt, nur „Wand-Display“ bleibt',
            en: 'The doorbell window appears on every device with HAPulse open; “Show when someone rings” per device is gone, only “Wall display” stays',
          },
        ],
      },
    ],
  },
  {
    version: 93,
    date: '2026-12-22',
    title: { de: 'Assistent: Freigabe nach Serverfehler', en: 'Assistant: approval after a server error' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Nach einem Serverfehler beim Freigeben fragt der Chat erst beim Assistenten nach, wie die Änderung ausgegangen ist, statt „Freigeben“ wieder anzubieten',
            en: 'After a server error while approving, the chat first asks the assistant how the change ended instead of offering “Approve” again',
          },
          {
            de: 'Eine ausgeführte Änderung gilt nicht mehr als fehlgeschlagen, wenn danach nur das Protokoll nicht geschrieben werden kann',
            en: 'A change that ran no longer counts as failed when only its log entry cannot be written afterwards',
          },
        ],
      },
    ],
  },
  {
    version: 92,
    date: '2026-12-21',
    title: { de: 'Energiewerte immer in kWh', en: 'Energy values always in kWh' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Zähler, die in Wh messen, erscheinen auf der Energie-Seite und in den Karten nicht mehr tausendfach zu groß, auch die Kosten stimmen dann',
            en: 'Meters that count in Wh no longer show 1000 times too large on the energy page and cards, and their costs are right too',
          },
        ],
      },
    ],
  },
  {
    version: 91,
    date: '2026-12-19',
    title: { de: 'Klingel weckt das Wandtablet', en: 'The doorbell wakes the wall tablet' },
    app: 'web',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Beim Klingeln beendet HAPulse im Fully Kiosk Browser den Bildschirmschoner, damit das Klingelbild zu sehen ist',
            en: 'When it rings, HAPulse ends the screensaver of the Fully Kiosk Browser so the ring window can be seen',
          },
          {
            de: 'Der Gong klingt dort auch ohne vorheriges Antippen',
            en: 'The chime sounds there without a tap first',
          },
        ],
      },
    ],
  },
  {
    version: 90,
    date: '2026-12-19',
    title: { de: 'Flüssiger auf Wandtablets', en: 'Smoother on wall tablets' },
    app: 'web',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Scrollen, Menüs und Seitenwechsel stocken auf schwachen Geräten deutlich weniger: Kleine Änderungen berechnen nicht mehr die ganze Seite neu',
            en: 'Scrolling, menus and page changes stutter far less on slow devices: small changes no longer restyle the whole page',
          },
          {
            de: 'Meldungen aus Home Assistant machen auf der Übersicht weniger Arbeit',
            en: 'Updates from Home Assistant cause less work on the overview',
          },
        ],
      },
    ],
  },
  {
    version: 89,
    date: '2026-12-19',
    title: { de: 'Türklingel', en: 'Doorbell' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Wenn es klingelt, zeigt HAPulse auf jedem offenen Gerät das Bild der Tür wie einen eingehenden Anruf, mit Gong und runden Knöpfen für Antworten (Schnellantworten der Klingel), Öffnen und Schließen',
            en: 'When the doorbell rings, HAPulse shows the picture of the door on every open device like an incoming call, with a chime and round buttons to reply (the doorbell’s quick replies), open and close',
          },
          {
            de: 'Hat die Tür ein Schloss in Home Assistant, öffnet „Öffnen“ sie nach einer Rückfrage',
            en: 'If the door has a lock in Home Assistant, “Open” unlocks it after a confirmation',
          },
          {
            de: 'Verpasste Klingeln stehen mit Bild unter „Hinweise“, die Klingeln der letzten Tage in einer Liste mit Bildern, von dort direkt zur Aufnahme',
            en: 'Missed rings show with a picture under “Hints”, the rings of the last days in a list with pictures, from there straight to the recording',
          },
          {
            de: 'HAPulse findet Klingeln in Home Assistant und die passende Kamera selbst; Admins schalten sie unter Einstellungen → Klingel nur noch ein oder aus',
            en: 'HAPulse finds doorbells in Home Assistant and the matching camera by itself; admins only switch them on or off under Settings → Doorbell',
          },
          {
            de: 'Einstellungen → Dieses Gerät → Wand-Display: der Bildschirm bleibt an und beim Klingeln läuft das Live-Bild sofort (für Wand-iPads)',
            en: 'Settings → This device → Wall display: the screen stays on and the live picture starts at once when someone rings (for wall iPads)',
          },
        ],
      },
    ],
  },
  {
    version: 88,
    date: '2026-12-17',
    title: { de: 'Nur noch Glas', en: 'Glass only' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Den Stil „Klassisch“ gibt es nicht mehr: HAPulse zeigt immer Glas, auch beim allerersten Start auf einem neuen Gerät',
            en: 'The “Classic” style is gone: HAPulse always shows Glass, even on the very first start on a new device',
          },
          {
            de: 'Unter Einstellungen → Darstellung fallen die Zeile „Stil“ und die Farbwelten weg; Glas-Stärke, „Transparenz reduzieren“, Hell/Dunkel und die Akzentfarbe bleiben',
            en: 'Settings → Appearance no longer has the “Style” row and the colour themes; glass strength, “Reduce transparency”, light/dark and the accent colour stay',
          },
        ],
      },
    ],
  },
  {
    version: 87,
    date: '2026-12-16',
    title: { de: 'Verlauf der Batterie', en: 'Battery history' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Im Fenster „Details“ der Batterie zeigt „Verlauf“ den Ladezustand der letzten 24 Stunden oder 7 Tage und darunter, wann sie geladen, entladen und geruht hat, mit Uhrzeit und „Reserve erreicht“',
            en: 'In the battery’s “Details” window, “History” shows the charge over the last 24 hours or 7 days and, below it, when it charged, discharged and rested, with the time and “Reserve reached”',
          },
        ],
      },
    ],
  },
  {
    version: 86,
    date: '2026-12-03',
    title: { de: 'Assistent schlägt Änderungen vor', en: 'Assistant proposes changes' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Der Assistent kann Licht, Heizung, Rollläden, Helfer, Skripte und Automationen ändern, aber nur als Vorschlag: Erst wenn du auf „Freigeben“ tippst, wird er ausgeführt, vorher sichert der Dienst den jetzigen Stand',
            en: 'The assistant can change lights, heating, covers, helpers, scripts and automations, but only as a proposal: it runs once you tap “Approve”, after the service has saved the current state',
          },
          {
            de: 'Schlösser, Alarmanlage, Garagentore und Löschen bleiben im Chat gesperrt',
            en: 'Locks, the alarm, garage doors and deleting stay blocked in the chat',
          },
        ],
      },
    ],
  },
  {
    version: 85,
    date: '2026-12-03',
    title: { de: 'Zustände ohne englische Wörter', en: 'States without English words' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Alarm, Schlösser und Rollläden zeigen ihren Zustand in deiner Sprache, auch solange die Wörter von Home Assistant noch laden',
            en: 'Alarm, locks and covers show their state in your language, also while the words from Home Assistant are still loading',
          },
          {
            de: 'Lichtfenster: Helligkeit als „16 %“ wie auf den Kacheln',
            en: 'Lights window: brightness as “16 %” like on the tiles',
          },
        ],
      },
    ],
  },
  {
    version: 84,
    date: '2026-12-03',
    title: { de: 'Haus-Assistent', en: 'House assistant' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Neue Seite „Assistent“: Fragen zum Haus stellen, die Antwort kommt live aus Home Assistant (Werte, Verläufe, Logbücher, Automationen). Der Assistent liest nur und schaltet nichts',
            en: 'New page “Assistant”: ask questions about the house, answered live from Home Assistant (values, history, logbooks, automations). The assistant only reads and never switches anything',
          },
        ],
      },
    ],
  },
  {
    version: 83,
    date: '2026-11-28',
    title: { de: 'Ereignisse starten am Anfang', en: 'Events start at the beginning' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Kameras: Beim Öffnen eines Ereignisses steht die Zeit, bis das Bild da ist, und das Ereignis beginnt am Anfang statt mittendrin (langsame Verbindung)',
            en: 'Cameras: when an event is opened the time stands until the picture is there, and the event starts at its beginning instead of in the middle (slow connection)',
          },
        ],
      },
    ],
  },
  {
    version: 82,
    date: '2026-11-25',
    title: { de: 'Kamerabilder ohne Flackern', en: 'Camera pictures without flicker' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Kamerakacheln wechseln ihr Standbild ohne schwarzes Aufblitzen: Das nächste Bild lädt verdeckt und erscheint erst, wenn es fertig ist (Safari)',
            en: 'Camera tiles change their snapshot without a black flash: the next picture loads hidden and shows only once it is ready (Safari)',
          },
        ],
      },
    ],
  },
  {
    version: 81,
    date: '2026-11-25',
    title: { de: 'Übersicht ohne Leerraum', en: 'Overview without empty space' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas, ab 900 px: Jede Karte der Übersicht ist so hoch wie ihr Inhalt, die nächste rückt direkt darunter nach; Reihenfolge und Breiten bleiben',
            en: 'Glas, from 900 px: every overview card is as tall as its content and the next one closes up below it; order and widths stay',
          },
          {
            de: 'Glas: Leere Bereiche (keine Lieblingsszenen, keine aktiven Geräte) sind ausgeblendet, im Bearbeiten-Modus bleiben sie sichtbar',
            en: 'Glas: empty sections (no favourite scenes, no active devices) are hidden; they stay visible in edit mode',
          },
        ],
      },
    ],
  },
  {
    version: 80,
    date: '2026-11-24',
    title: { de: 'Akku: Uhrzeit mit Tag', en: 'Battery: time with its day' },
    app: 'same',
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Akku-Karte und das Akku-Fenster schreiben „Uhr“ hinter die Zeit und sagen „morgen“, wenn der Akku erst am nächsten Tag die Reserve erreicht, z. B. „reicht bis morgen ca. 8:00 Uhr“',
            en: 'The battery card and window say “tomorrow” when the battery reaches its reserve only on the next day, e.g. “lasts until about 8:00 AM tomorrow”',
          },
        ],
      },
    ],
  },
  {
    version: 79,
    date: '2026-11-24',
    title: { de: 'Pool: Feinschliff am Handy', en: 'Pool: phone polish' },
    app: 'same',
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Glas am Handy: Die Plus-Knöpfe neben dem Ring der Pool-Karten ragen nicht mehr über den Rand',
            en: 'Glas on phones: the plus buttons next to the ring of the pool cards no longer reach past the edge',
          },
          {
            de: 'Die Uhrzeit bei „Fertig bis“ bricht nicht mehr in zwei Zeilen um, z. B. „08:00 PM“',
            en: 'The “Done by” time no longer wraps onto two lines, e.g. “08:00 PM”',
          },
        ],
      },
    ],
  },
  {
    version: 78,
    date: '2026-11-23',
    title: { de: 'Pool: Filterzeit und Akku', en: 'Pool: filter time and battery' },
    app: 'same',
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Neue Karte „Filterzeit“ auf der Pool-Seite: Laufzeit heute gegen das Tagesziel, was noch fehlt und wann die Pumpe spätestens startet; Ziel und „Fertig bis“ lassen sich einstellen',
            en: 'New “Filter time” card on the pool page: today’s runtime against the daily target, what is left and when the pump starts at the latest; the target and “Done by” can be set',
          },
          {
            de: 'Neue Karte „Sonne & Akku“: Ladestand des Akkus, ab wann die Pumpe bei vollem Akku läuft und wann sie wieder aufhört, dazu die Sonnenschwelle',
            en: 'New “Sun & battery” card: the battery’s charge, from when the pump runs on a full battery and when it stops again, plus the sun threshold',
          },
          {
            de: 'Läuft die Pumpe im Modus Automatik, zeigt die Kopfkarte den Grund, z. B. „Grund: Akku voll“',
            en: 'When the pump runs in automatic mode, the header card shows why, e.g. “Reason: Battery full”',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Das Pool-Fenster zeigt Filterzeit und Ladestand statt Solarleistung und Laufzeit; die Sonnenleistung kommt vom Akku',
            en: 'The pool window shows the filter time and the battery’s charge instead of solar power and runtime; the sun power comes from the battery',
          },
          {
            de: 'Die Pool-Seite zeigt vorn nur noch, was man im Alltag einstellt: „Sonne & Akku“ und der Zeitplan öffnen sich über „Details“ oben in der Karte „Filterzeit“',
            en: 'The pool page now shows up front only what you set day to day: “Sun & battery” and the schedule open from “Details” at the top of the “Filter time” card',
          },
        ],
      },
    ],
  },
  {
    version: 77,
    date: '2026-11-19',
    title: { de: 'Energie: „Jetzt“ als Haus', en: 'Energy: “Now” as a house' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Im Stil Glas zeigt die Karte „Jetzt“ ein kleines Haus-Modell: Solarmodule auf dem Dach, Akku und Strommast daneben; die Leitungen leuchten in der Farbe, woher der Strom kommt, und Punkte laufen in seine Richtung',
            en: 'In the Glas style the “Now” card shows a small house model: solar panels on the roof, battery and power pole beside it; the wires light up in the colour of where the power comes from, and dots move the way it flows',
          },
        ],
      },
    ],
  },
  {
    version: 76,
    date: '2026-11-19',
    title: { de: 'Akku: Leistung auf der Karte', en: 'Battery: power on the card' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Karte „Batterie“ zeigt beim Laden und Entladen auch die Leistung, z. B. „Lädt · 130 W“',
            en: 'The “Battery” card also shows the power while charging or discharging, e.g. “Charging · 130 W”',
          },
          {
            de: '„Voll um …“ steht nur noch, wenn der Akku heute noch voll wird; Solarstrom endet am Abend, eine Zeit für morgen wäre geraten',
            en: '“Full at …” only shows when the battery fills up today; solar power stops in the evening, so a time tomorrow would be a guess',
          },
        ],
      },
    ],
  },
  {
    version: 75,
    date: '2026-11-18',
    title: { de: 'Akku: Fenster mit Modus, Ladebereich und Steuerung', en: 'Battery: window with mode, charge range and control' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Die Karte „Batterie“ der Energie-Seite hat oben „Details“: ein Fenster mit dem Zustand jetzt, dem Modus (Automatisch oder Manuell, je mit einem Satz, was er tut) und dem Ladebereich mit „Laden bis“, Reserve und der nutzbaren Energie',
            en: 'The energy page’s “Battery” card has “Details” at the top: a window with the state now, the mode (Automatic or Manual, each with a line on what it does) and the charge range with “Charge up to”, the reserve and the usable energy',
          },
          {
            de: 'Dort lassen sich Modus, „Laden bis“ und Reserve auch einstellen (Regler wie in iOS, ✓ speichert); ein neuer Modus fragt vorher, denn Home Assistant übernimmt dann die Steuerung von der App der Batterie',
            en: 'The mode, “Charge up to” and the reserve can be set there too (sliders like in iOS, ✓ saves); a new mode asks first, since Home Assistant then takes over control from the battery’s app',
          },
          {
            de: 'Bei „Manuell“ steuert HAPulse die Batterie selbst: dauerhaft (Ruhen, Laden oder Entladen mit einer Leistung) oder nach einem täglichen Zeitplan, den Home Assistant schaltet; die Zeiten stellt man am 24-Stunden-Ring ein wie beim Heizplan, Laden grün, Entladen orange',
            en: 'With “Manual” HAPulse steers the battery itself: permanently (idle, charge or discharge with a power) or on a daily schedule that Home Assistant switches; the times are set on the 24-hour ring like the heating plan’s, charging green, discharging orange',
          },
          {
            de: 'Beim Entladen sagt das Fenster, dass ohne Strommesser ins Netz geht, was das Haus nicht verbraucht, beim Laden, dass auch Strom aus dem Netz kommt',
            en: 'When discharging the window says that without a power meter whatever the house does not use goes into the grid, when charging that power also comes from the grid',
          },
          {
            de: 'Hat die Batterie die laufende Zeit des Zeitplans nicht übernommen, sagen es Karte und Fenster, mit „Erneut senden“',
            en: 'If the battery has not taken the schedule’s current time, the card and the window say so, with “Send again”',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Das Diagramm „Ladezustand heute“ füllt die Karte bis unten, auch neben einer höheren Karte',
            en: 'The “Charge today” chart fills the card to the bottom, also beside a taller card',
          },
        ],
      },
    ],
  },
  {
    version: 74,
    date: '2026-11-18',
    title: { de: 'Akku: Ladegrenze, Reserve und Modus', en: 'Battery: charge limit, reserve and mode' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Ist der Heimakku über eine bekannte Integration eingebunden (bisher „AECC Battery“), zeigt die Karte „Akku“ der Energie-Seite unter dem Zustand Modus, Ladegrenze und Reserve, im Diagramm „Ladezustand heute“ eine Linie für die Reserve und beim Entladen „reicht bis ca.“',
            en: 'When the home battery comes from a known integration (so far “AECC Battery”), the energy page’s “Battery” card shows its mode, charge limit and reserve under the state, a line for the reserve in the “Charge today” chart and “lasts until about” while discharging',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: '„Voll“ gilt dann ab der Ladegrenze des Akkus statt erst bei 100 %, und „voll um ca.“ rechnet bis dorthin; an der Reserve steht „Reserve erreicht“, auch in der Akku-Zeile der Übersicht',
            en: '“Full” then means the battery’s charge limit instead of 100 %, and “full at about” counts to it; at the reserve it says “Reserve reached”, also in the overview’s battery line',
          },
        ],
      },
    ],
  },
  {
    version: 73,
    date: '2026-11-12',
    title: { de: 'Luftentfeuchter nach Raum benannt', en: 'Dehumidifiers named by room' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Luftentfeuchter in der Karte „Klima“ der Übersicht heißen wie ihr Raum („Bad“ statt „Luftentfeuchter Bad“), so wie die Thermostate darüber; stehen in einem Raum mehrere, behalten sie ihre eigenen Namen',
            en: 'The dehumidifiers in the overview’s “Climate” card are named after their room (“Bathroom” instead of “Dehumidifier Bathroom”), like the thermostats above; several in one room keep their own names',
          },
        ],
      },
    ],
  },
  {
    version: 72,
    date: '2026-11-12',
    title: { de: 'Luftentfeuchter in der Übersicht', en: 'Dehumidifiers on the overview' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Die Karte „Klima“ der Übersicht zeigt unter den Thermostaten die Luftentfeuchter: je Gerät, was es gerade tut („Entfeuchtung“, „Leerlauf“ oder „Aus“), und die aktuelle Luftfeuchte; ein Tipp öffnet das Gerät mit Ziel-Luftfeuchte, Ein und Aus. „Klima – Alle anzeigen“ zeigt sie nach den Thermostaten',
            en: 'The overview’s “Climate” card lists the dehumidifiers under the thermostats: what each device is doing (“Drying”, “Idle” or “Off”) and the current humidity; a tap opens the device with its target humidity, On and Off. “Climate – See All” shows them after the thermostats',
          },
        ],
      },
    ],
  },
  {
    version: 71,
    date: '2026-11-12',
    title: { de: 'Luftentfeuchter im Raum', en: 'Dehumidifiers in the room' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Luftentfeuchter und Luftbefeuchter stehen auf der Raumseite unter „Klima“ als eigene Karte, in beiden Stilen: was das Gerät gerade tut („Entfeuchtung“ oder „Leerlauf“, wenn es trocken genug ist), die aktuelle und die Ziel-Luftfeuchte mit − und + sowie Ein und Aus',
            en: 'Dehumidifiers and humidifiers have their own card under “Climate” on the room page, in both styles: what the device is doing (“Drying”, or “Idle” when the room is dry enough), the current and the target humidity with − and +, and On and Off',
          },
        ],
      },
    ],
  },
  {
    version: 70,
    date: '2026-11-04',
    title: { de: 'Heizplan unter „Klima – Alle anzeigen“', en: 'Heating plan in “Climate – See All”' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Auf der Übersicht zeigt „Klima – Alle anzeigen“ unter jedem Thermostat mit Heizplan eine schmale Zeile: was gerade gilt und bis wann, darunter der heutige Tag als Balken; ein Tipp öffnet den Heizplan des Raums',
            en: 'On the overview, “Climate – See All” shows a slim row under every thermostat with a heating plan: what holds now and until when, today as a bar under it; a tap opens the room’s heating plan',
          },
        ],
      },
    ],
  },
  {
    version: 69,
    date: '2026-10-28',
    title: { de: 'Raumtemperatur aus der richtigen Quelle', en: 'Room temperature from the right source' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Für Administratoren: Auf der Raumseite im Bearbeiten-Modus lässt sich wählen, woher die Raumtemperatur kommt, „Automatisch“ oder ein bestimmter Temperatursensor bzw. ein Thermostat des Raums',
            en: 'For administrators: on the room page in edit mode you can choose where the room temperature comes from, “Automatic” or a specific temperature sensor or thermostat of the room',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Mit gewählter Quelle zeigen Raumkacheln, der Raum oben auf der Übersicht und der Raumseite sowie die Klima-Karte deren Wert, etwa das Thermostat statt des Backofens in der Küche',
            en: 'With a chosen source, the room tiles, the room at the top of the overview and the room page and the climate card show its value, for example the thermostat instead of the oven in the kitchen',
          },
        ],
      },
    ],
  },
  {
    version: 68,
    date: '2026-10-26',
    title: { de: 'Systemmonitor: klare Namen, eine Liste', en: 'System monitor: clear names, one list' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Werte im Systemmonitor heißen ohne den Gerätenamen davor, also „Prozessornutzung“ statt „System Monitor Prozessornutzung“, in beiden Stilen',
            en: 'The system monitor’s values are named without the device name in front, “Processor use” instead of “System Monitor Processor use”, in both styles',
          },
          {
            de: 'In Glas ist der Systemmonitor eine Liste wie die Batterien daneben, ohne Kacheln und Zwischentitel; Speichergrößen stehen in GB statt MiB',
            en: 'In Glass the system monitor is a list like the batteries beside it, without tiles and group titles; sizes are shown in GB instead of MiB',
          },
        ],
      },
    ],
  },
  {
    version: 67,
    date: '2026-10-26',
    title: { de: 'Pool-Zeitplan: Überschrift über der Karte', en: 'Pool schedule: title above the card' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'In Glas steht „Zeitplan“ auf der Pool-Seite jetzt wie die anderen Überschriften über der Karte; der Schalter ist die erste Zeile in der Karte („Zeitplan aktiv“)',
            en: 'In Glass, “Schedule” on the pool page now stands above its card like the other titles; the switch is the first row inside the card (“Schedule on”)',
          },
        ],
      },
    ],
  },
  {
    version: 66,
    date: '2026-10-25',
    title: { de: 'Pool-Zeiten wie im Heizplan', en: 'Pool times like the heating plan' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Zeiten des Pool-Zeitplans stellt man jetzt so ein wie die Zeiten im Heizplan: die Tage als runde Knöpfe, ein 24-Stunden-Ring zum Ziehen und „An ab“ / „Aus ab“ für jede Laufzeit',
            en: 'The pool schedule’s times are now set like the times of a heating plan: the days as round buttons, a 24-hour ring to drag and “On from” / “Off from” for each run',
          },
          {
            de: 'Laufzeiten, die aneinanderstoßen, werden beim Speichern zu einer; höchstens 10 Laufzeiten am Tag',
            en: 'Runs that touch become one when saved; at most 10 runs a day',
          },
          {
            de: 'In Glas ist das ein Fenster mit × und ✓, in Klassisch ein Dialog mit Abbrechen und „Zeitplan speichern“',
            en: 'In Glass it is a window with × and ✓, in Classic a dialog with Cancel and “Save schedule”',
          },
          {
            de: 'Die Karte „Zeitplan“ zeigt die Laufzeit pro Tag in Stunden und Minuten statt als Dezimalzahl',
            en: 'The “Schedule” card shows the run time per day in hours and minutes instead of a decimal number',
          },
        ],
      },
    ],
  },
  {
    version: 65,
    date: '2026-10-25',
    title: { de: 'Große Fenster wieder mit Abstand oben', en: 'Large windows with their gap at the top again' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Große Fenster in Glas beginnen wieder mit etwas Abstand unter dem oberen Rand, wie vor F63; der runde Zurück-Knopf bleibt',
            en: 'Large windows in Glass start a little below the top edge again, as before F63; the round back button stays',
          },
        ],
      },
    ],
  },
  {
    version: 64,
    date: '2026-10-25',
    title: { de: 'Heizplan per Knopf einrichten', en: 'Set up a heating plan with one button' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Für Administratoren: Hat ein Raum ein Thermostat, aber keinen Heizplan, steht unter „Klima“ die Karte „Heizplan einrichten“, und die Übersicht zeigt den Hinweis „Heizplan fehlt“',
            en: 'For administrators: when a room has a thermostat but no heating plan, “Climate” shows the card “Set up heating plan” and the overview shows the hint “Heating plan missing”',
          },
          {
            de: '„Einrichten“ legt in Home Assistant die Automation, den Zeitplan und die Temperaturen Komfort und Eco an, mit Bereich, Label und Kategorie wie in den übrigen Räumen; Thermostate und Fenster sind wählbar, ein Gerät, das auch kühlen kann, ist nicht vorgewählt',
            en: '“Set up” creates the automation, the schedule and the comfort and eco temperatures in Home Assistant, with area, label and category as in the other rooms; thermostats and windows can be chosen, a device that can also cool is not chosen in advance',
          },
          {
            de: '„Nicht einrichten“ merkt sich, dass der Raum keinen Plan haben soll, und nimmt den Hinweis weg; „Doch einrichten“ macht das rückgängig',
            en: '“Don’t set up” remembers that the room should have no plan and removes the hint; “Set up anyway” undoes it',
          },
          {
            de: 'Fehlt in Home Assistant etwas für die Einrichtung, nennt das Fenster es vorher; bricht sie ab, macht ein neuer Versuch dort weiter, ohne etwas doppelt anzulegen',
            en: 'When Home Assistant lacks something for the setup, the window says so first; when a setup stops, trying again continues there without creating anything twice',
          },
        ],
      },
    ],
  },
  {
    version: 63,
    date: '2026-10-25',
    title: { de: 'Fenster in Glas wie in iOS 26', en: 'Windows in Glass like in iOS 26' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Eine Seite in einem Fenster (etwa die Zeiten im Heizplan, „Entriegeln?“ oder „Garage öffnen?“) geht mit einem runden Zurück-Knopf zurück, so wie das × ein Fenster schließt',
            en: 'A page in a window (such as the times of a heating plan, “Unlock?” or “Open garage?”) goes back with a round back button, the way the × closes a window',
          },
          {
            de: 'Ein großes Fenster reicht bis knapp unter den oberen Rand; der Kopf der Seite dahinter mit seinem Zurück-Knopf ist nicht mehr zu sehen',
            en: 'A large window reaches just below the top edge; the head of the page behind it with its back button no longer shows',
          },
          {
            de: 'Die Zeiten im Heizplan zeigen nur noch die Tage als Titel, ohne „Heizplan · Raum“ darunter',
            en: 'The times of a heating plan show only the days as their title, without “Heating plan · room” below',
          },
        ],
      },
    ],
  },
  {
    version: 62,
    date: '2026-10-24',
    title: { de: 'Komfortzeiten im Heizplan ändern', en: 'Change the comfort times of a heating plan' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Im Fenster „Zeitplan und Temperaturen“ öffnet ein Tipp auf eine Gruppe von Tagen ihre Zeiten: Tage wählen, am 24-Stunden-Ring ziehen oder die Uhrzeit eintippen, in Schritten von 5 Minuten',
            en: 'In the window “Schedule and temperatures” a tap on a group of days opens its times: choose the days, drag on the 24-hour ring or type the time, in steps of 5 minutes',
          },
          {
            de: 'Eine zweite Zeit am Tag hinzufügen, eine Zeit entfernen oder alle Zeiten der gewählten Tage löschen; „Zeiten für weitere Tage“ legt Zeiten für Tage ohne Komfortzeit an',
            en: 'Add a second time of the day, remove a time or delete all times of the chosen days; “Times for other days” sets times for days without a comfort time',
          },
          {
            de: 'Der Haken speichert die Zeiten sofort in Home Assistant, auch ohne Administratorrechte; nimmt Home Assistant sie nicht an, bleibt die Seite offen mit „Erneut versuchen“',
            en: 'The check mark saves the times in Home Assistant at once, also without administrator rights; when Home Assistant does not take them, the page stays open with “Try again”',
          },
        ],
      },
    ],
  },
  {
    version: 61,
    date: '2026-10-24',
    title: { de: 'Heizplan in jedem Raum', en: 'Heating plan in every room' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'In Räumen mit Heizplan steht unter „Klima“ die Karte „Heizplan“: was gerade gilt und bis wann, der heutige Tag als Balken mit den Komfortzeiten, Komfort- und Eco-Temperatur und ein Schalter für den Plan',
            en: 'Rooms with a heating plan show the card “Heating plan” under “Climate”: what applies now and until when, today as a bar with the comfort times, the comfort and eco temperatures and a switch for the plan',
          },
          {
            de: '„Zeitplan und Temperaturen“ öffnet ein Fenster mit dem Schalter, Komfort und Eco zum Einstellen und den Komfortzeiten, nach gleichen Tagen gruppiert',
            en: '“Schedule and temperatures” opens a window with the switch, comfort and eco to set and the comfort times grouped by equal days',
          },
          {
            de: 'Ausschalten fragt vorher, denn dann sind auch Fenster- und Frostschutz des Raums aus; die Karte sagt, wenn ein Fenster offen ist oder das Thermostat dem Plan nicht folgt',
            en: 'Switching off asks first, as the room’s window and frost protection are off then too; the card says when a window is open or the thermostat does not follow the plan',
          },
          {
            de: 'Alle Benutzer können das bedienen, auch ohne Administratorrechte in Home Assistant',
            en: 'Every user can do this, also without administrator rights in Home Assistant',
          },
        ],
      },
    ],
  },
  {
    version: 60,
    date: '2026-10-24',
    title: { de: 'Automationen nach den Kategorien aus Home Assistant', en: 'Automations grouped by Home Assistant’s categories' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Gruppen unter Automationen tragen die Kategorie, die eine Automation in Home Assistant hat, wie dessen eigene Automationsliste; Automationen ohne Kategorie bleiben nach dem ersten Wort ihres Namens gruppiert',
            en: 'The groups on the automations page carry the category an automation has in Home Assistant, like its own automation list; automations without a category stay grouped by the first word of their name',
          },
          {
            de: 'Eine Gruppe, die dadurch einen neuen Namen bekommt, steht einmalig wieder sichtbar an ihrem Standardplatz, auch wenn sie vorher ausgeblendet oder verschoben war; ebenso nach dem Umbenennen einer Kategorie in Home Assistant',
            en: 'A group that gets a new name this way shows up once more at its default place, even if it was hidden or moved before; the same after renaming a category in Home Assistant',
          },
        ],
      },
    ],
  },
  {
    version: 59,
    date: '2026-10-24',
    title: { de: 'Thermostat in der Raumkarte zählt jeden Tipp', en: 'Thermostat in the room card counts every tap' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Plus und Minus an der Thermostat-Pille der Raumkarte zählen jeden Tipp und zeigen den neuen Wert sofort, wie die Klima-Karte; vorher schickten schnelle Tipps immer denselben Wert, bis das Thermostat geantwortet hatte',
            en: 'Plus and minus on the room card’s thermostat pill count every tap and show the new value at once, like the climate card; quick taps used to send the same value until the thermostat had answered',
          },
          {
            de: 'Die Pille hält Schrittweite, Mindest- und Höchstwert des Thermostats ein und ist gesperrt, wenn es keine einzelne Solltemperatur meldet (etwa im Bereichsmodus)',
            en: 'The pill keeps to the thermostat’s step, minimum and maximum and is disabled when it reports no single target temperature (e.g. in range mode)',
          },
        ],
      },
    ],
  },
  {
    version: 58,
    date: '2026-10-23',
    title: { de: 'Pool: aufgeräumt auf breiten Bildschirmen', en: 'Pool: tidy on wide screens' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Karte „Solar-Automatik“ steht in einer schmalen Spalte mittig untereinander wie „Manueller Betrieb“, statt mit leerer rechter Hälfte',
            en: 'The card “Solar automation” stacks centred in a narrow column like “Manual run”, instead of leaving its right half empty',
          },
          {
            de: '„Laufzeit pro Tag“ ist auf Tablet und Desktop zwei Spalten breit, auf sehr breiten Bildschirmen der Rest der Zeile; im Stil Glas steht der Wert des Tages groß oben in der Karte',
            en: '“Runtime per day” is two columns wide on tablet and desktop, the rest of the row on very wide screens; in Glass the day’s value stands large at the top of the card',
          },
        ],
      },
    ],
  },
  {
    version: 57,
    date: '2026-10-22',
    title: { de: 'Energie: Balken stehen wieder unten', en: 'Energy: bars stand on the base again' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Balken der Karten „Verbrauch“ und „Solar“ füllen ihre Spalte auch bei kleinen Werten unter 1 kWh und schweben nicht mehr über der Grundlinie',
            en: 'The bars of the cards “Consumption” and “Solar” fill their column also for small values below 1 kWh and no longer float above the base line',
          },
        ],
      },
    ],
  },
  {
    version: 56,
    date: '2026-10-21',
    title: { de: 'Energie: jetzt und Batterie', en: 'Energy: now and battery' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Die Karte „Jetzt“ sagt in einem Satz, was gerade passiert, und zeigt den Fluss von Solar, Batterie und Netz zum Haus, zur Batterie und ins Netz',
            en: 'The card “Now” says in one sentence what is happening and shows the flow from solar, battery and grid to the home, the battery and the grid',
          },
          {
            de: 'Die Karte „Batterie“ zeigt den Ladezustand, ob sie lädt oder entlädt, wann sie ungefähr voll ist und den Ladezustand des Tages',
            en: 'The card “Battery” shows the charge, whether it charges or discharges, when it will be about full and the charge of the day',
          },
          {
            de: 'Die Energiekarte der Übersicht rechnet ihre Balken wie die Energieseite, zeigt die Batterie als Teil der Balken und darunter ihren Ladezustand',
            en: 'The overview’s energy card computes its bars like the energy page, shows the battery as part of the bars and its charge below them',
          },
        ],
      },
    ],
  },
  {
    version: 55,
    date: '2026-10-21',
    title: { de: 'Energie: Verbrauch nach Herkunft, Solar nach Ziel', en: 'Energy: consumption by origin, solar by destination' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Karte „Verbrauch“ ersetzt „Quellen“: wie viel Prozent aus eigenem Strom kamen, die Anteile Solar, Batterie und Netz und die Balken nach Herkunft',
            en: 'The card “Consumption” replaces “Sources”: how much came from your own power, the shares of solar, battery and grid and the bars by origin',
          },
          {
            de: 'Die Karte „Solar“ zeigt, wie viel Prozent selbst genutzt wurden und wohin der Solarstrom ging (Haus, Batterie, Netz), auch je Stunde',
            en: 'The card “Solar” shows how much was used yourself and where the solar power went (home, battery, grid), also per hour',
          },
          {
            de: 'Der Kopf der Energieseite vergleicht mit dem Vorzeitraum, zeigt die Batterie als Paar geladen und entladen und in Glas den PV-Ertrag unter dem Hausverbrauch',
            en: 'The head of the energy page compares with the period before, shows the battery as a pair charged and discharged and, in Glas, the solar yield below the home consumption',
          },
        ],
      },
    ],
  },
  {
    version: 54,
    date: '2026-10-21',
    title: { de: 'Energie: Netzkosten mit Einspeisevergütung', en: 'Energy: grid cost with feed-in compensation' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Netzkosten ziehen die Einspeisevergütung auch im aktuellen Format der Home-Assistant-Energieeinstellungen ab',
            en: 'The grid cost subtracts the feed-in compensation also in the current format of the Home Assistant energy settings',
          },
        ],
      },
    ],
  },
  {
    version: 53,
    date: '2026-10-19',
    title: { de: 'Kameras: Zeitanzeige beim Spulen', en: 'Cameras: time display while scrubbing' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Beim schnellen Spulen durch Aufnahmen, vor allem rückwärts, springt die Zeitanzeige nicht mehr vor und zurück',
            en: 'When scrubbing quickly through recordings, above all backwards, the time display no longer jumps back and forth',
          },
        ],
      },
    ],
  },
  {
    version: 52,
    date: '2026-10-19',
    title: { de: 'Kameras: Sprünge in kurze Aufnahmelücken', en: 'Cameras: jumps into short recording gaps' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Sprung in eine der kurzen Lücken zwischen zwei Aufnahmen spielt ab der nächsten Aufnahme, statt „Keine Aufnahme“ zu zeigen',
            en: 'A jump into one of the short gaps between two recordings plays from the next recording instead of showing "No recording"',
          },
          {
            de: 'Die Ersatz-Wiedergabe von Aufnahmen (wenn die normale nicht verfügbar ist) bleibt beim Start nicht mehr gelegentlich stehen',
            en: 'The fallback playback of recordings (when the normal one is unavailable) no longer occasionally freezes at the start',
          },
        ],
      },
    ],
  },
  {
    version: 51,
    date: '2026-10-18',
    title: { de: 'Ereignisse der letzten 24 Stunden', en: 'Events of the last 24 hours' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die NVR-Karte auf der Übersicht zeigt in der Bilderreihe alle Ereignisse der letzten 24 Stunden statt nur der letzten vier',
            en: 'Glass: the NVR card on the overview shows every event of the last 24 hours in its row of pictures instead of only the latest four',
          },
          {
            de: 'Die Ereignis-Leiste auf der Sicherheitsseite zeigt ebenfalls alle Ereignisse der letzten 24 Stunden statt der letzten 20',
            en: 'The event strip on the Security page also shows every event of the last 24 hours instead of the latest 20',
          },
          {
            de: 'Auch an Tagen mit mehr als 200 Ereignissen reichen die Ereignisse bis 24 Stunden zurück (mit dem aktuellen Sentinel)',
            en: 'Even on days with more than 200 events the events reach back 24 hours (with the current Sentinel)',
          },
        ],
      },
    ],
  },
  {
    version: 50,
    date: '2026-10-18',
    title: { de: 'Ereignis ohne Zurückspringen', en: 'Events without the jump back' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Kamera: Nach dem Tippen auf ein Ereignis zeigt das Standbild schon den Moment, an dem die Wiedergabe beginnt. Das Video springt beim Start nicht mehr ein paar Sekunden zurück',
            en: 'Camera: after tapping an event the still picture already shows the moment the playback starts. The video no longer jumps back a few seconds when it starts',
          },
        ],
      },
    ],
  },
  {
    version: 49,
    date: '2026-10-15',
    title: { de: 'Kamera ohne Seitenleiste', en: 'Camera without the sidebar' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Auf dem Computer und dem iPad quer verschwindet die helle Seitenleiste, solange eine Kamera offen ist. Die Seite ist durchgehend dunkel und das Bild größer, die Zeile mit den Chips bleibt',
            en: 'Glass: on a computer and a landscape iPad the light sidebar goes while a camera is open. The page is dark throughout and the picture larger; the row with the chips stays',
          },
        ],
      },
    ],
  },
  {
    version: 48,
    date: '2026-10-14',
    title: { de: 'Rollläden einzeln aus der Übersicht', en: 'Single blinds from the overview' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die Rollläden-Karte und das Fenster „Alle anzeigen“ zeigen das Rollo-Symbol wie die übrige App statt „≡“, das wie ein Menü-Knopf aussah',
            en: 'Glass: the blinds card and its "See all" window show the blind symbol like the rest of the app instead of "≡", which looked like a menu button',
          },
          {
            de: 'Glas: Ein Tipp auf das Rollo-Bild oder den Raumnamen der Rollläden-Karte öffnet die Rollläden dieses Raums einzeln, jeder mit Auf, Stopp und Zu',
            en: 'Glass: a tap on the blinds card\'s picture or room name opens that room\'s blinds one by one, each with open, stop and close',
          },
        ],
      },
    ],
  },
  {
    version: 47,
    date: '2026-10-14',
    title: { de: 'Rollläden-Karte wie in Apples Home', en: 'Blinds card as in Apple Home' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die Rollläden-Karte der Übersicht zeigt auf dem Handy statt des Rings ein kleines Fenster, dessen Rollo so weit unten ist wie im Raum, und daneben genau einen Zustand: „Offen“, „Geschlossen“ oder zum Beispiel „40 % offen“',
            en: 'Glass: on the phone, the blinds card on the overview shows a little window instead of the ring, its blind drawn down as far as in the room, and beside it one state: "Open", "Closed" or for example "40% open"',
          },
          {
            de: 'Glas: Die Raumliste unter der Rollläden-Karte erscheint erst ab zwei Räumen und zählt wie überall sonst, wie weit offen',
            en: 'Glass: the room list under the blinds card only appears with two or more rooms and counts how far open, as everywhere else',
          },
        ],
      },
    ],
  },
  {
    version: 46,
    date: '2026-10-12',
    title: { de: 'Sentinel auf dem Desktop wie auf dem Handy', en: 'Sentinel on the desktop as on the phone' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die NVR-Karte auf der Übersicht und die NVR-Seite sehen auf dem Desktop jetzt aus wie auf dem Handy: große Kamerabilder mit Glas-Kapsel (Aufnahmepunkt, Name, Zustand) und die Ereignisse als Bilderreihe',
            en: 'Glass: the NVR card on the overview and the NVR page now look on the desktop as on the phone: large camera pictures with a glass capsule (recording dot, name, state) and the events as a row of pictures',
          },
          {
            de: 'Glas: Mit der Maus blättern runde Pfeil-Knöpfe an den Enden die Kamera- und Ereignisreihe weiter',
            en: 'Glass: with a mouse, round arrow buttons at the ends page through the camera and event rows',
          },
        ],
      },
    ],
  },
  {
    version: 45,
    date: '2026-10-12',
    title: { de: 'Kopf-Tafeln in Glas', en: 'Head panels in Glass' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die großen Karten oben auf Geräte, System, Energie, Sicherheit, NVR, Automationen und Szenen sind jetzt einheitlich: oben der Zustand groß mit Symbol im Kreis, darunter die Werte in einem Raster mit feinen Linien statt grauer Kacheln',
            en: 'Glass: the large cards at the top of Devices, System, Energy, Security, NVR, Automations and Scenes now share one look: the state large with its symbol in a circle on top, below it the values in a grid with fine lines instead of grey tiles',
          },
          {
            de: 'Glas: Farbe nur, wo etwas abweicht, offene Türen und Fenster gelb, offene Schlösser und Garagentore rot, alles Geschlossene und alle Zählwerte grau; die Karten haben keinen farbigen Schleier mehr',
            en: 'Glass: colour only where something differs, open doors and windows yellow, open locks and garage doors red, everything closed and every count grey; the cards no longer have a coloured wash',
          },
          {
            de: 'Glas: System zeigt CPU, RAM und Speicher als Ringe, darunter Hinweise zu schwachen Batterien und nicht verfügbaren Geräten',
            en: 'Glass: System shows CPU, RAM and storage as rings, below them notes about low batteries and unavailable devices',
          },
        ],
      },
    ],
  },
  {
    version: 44,
    date: '2026-10-11',
    title: { de: 'NVR-Seite wie die Karte', en: 'NVR page like the card' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Die NVR-Seite sieht aus wie die NVR-Karte der Übersicht, erst die Kameras als große Bilder, dann die Ereignisse mit Uhrzeit, Art und Kamera; am Desktop stehen die Ereignisse als Liste neben den Kameras',
            en: 'Glass: the NVR page looks like the overview’s NVR card, first the cameras as large pictures, then the events with time, kind and camera; on the desktop the events are a list beside the cameras',
          },
          {
            de: 'Glas: Ereignisse von gestern oder früher zeigen den Tag vor der Uhrzeit, auch auf der NVR-Karte',
            en: 'Glass: events from yesterday or earlier show the day before the time, on the NVR card too',
          },
          {
            de: 'Glas: Auf großen Bildschirmen sind die Kameranamen auch über hellen Bildern gut lesbar, der Verlauf darunter ist dunkler',
            en: 'Glass: on large screens the camera names stay readable over bright pictures too, the shade under them is darker',
          },
          {
            de: 'Kamera-Kacheln der NVR-Karte (und in Glas der NVR-Seite) laden ein fehlgeschlagenes Bild alle 30 Sekunden neu, etwa wenn eine Kamera wieder online ist',
            en: 'Camera tiles on the NVR card (and in Glass on the NVR page) load a failed picture again every 30 seconds, for example once a camera is back online',
          },
        ],
      },
    ],
  },
  {
    version: 43,
    date: '2026-10-11',
    title: { de: 'Zurück aus der Kamera', en: 'Back from a camera' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: Zurück aus einer Kamera führt dorthin, wo du sie geöffnet hast (Übersicht, Sicherheit, Raum oder NVR), an dieselbe Stelle der Seite; das Bild schrumpft dabei in seine Kachel zurück',
            en: 'Glass: back from a camera returns to where you opened it (overview, security, a room or NVR), at the same place on the page, with the picture shrinking back into its tile',
          },
          {
            de: 'Kamera-Kacheln in beiden Stilen: beim Zurückkommen steht sofort das letzte Bild darin, bis das neue geladen ist',
            en: 'Camera tiles in both styles: when you come back they show the last picture at once, until the new one has loaded',
          },
        ],
      },
    ],
  },
  {
    version: 42,
    date: '2026-10-11',
    title: { de: 'Kameraseite oben scharf', en: 'Camera page sharp at the top' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Glas am Handy: auf der Kameraseite liegt die Statusleiste auf dem Schwarz hinter dem Bild; Bild, Knöpfe und Name oben werden nicht mehr verwischt',
            en: 'Glass on the phone: on the camera page the status bar sits on the black behind the picture; the picture, the buttons and the name at the top are no longer blurred',
          },
        ],
      },
    ],
  },
  {
    version: 41,
    date: '2026-10-10',
    title: { de: 'Stil Glas', en: 'Glass style' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas ist fertig: der Stil heißt nur noch „Glas“, nicht mehr „Glas (Vorschau)“; die Stil-Zeile sehen alle, ändern dürfen Stil, Stärke und „Transparenz reduzieren“ nur Admins',
            en: 'Glass is done: the style is just called “Glass”, no longer “Glass (preview)”; everybody sees the style row, only admins change the style, the strength and “Reduce transparency”',
          },
          {
            de: 'Glas: Seitenwechsel über Tab-Leiste, Seitenleiste und Mehr-Menü blenden weich über, die neue Seite steigt leicht auf; eine Kamera öffnet sich aus ihrer Kachel heraus; bei reduzierter Bewegung nur eine kurze Überblendung',
            en: 'Glass: page changes from the tab bar, the sidebar and the More menu cross-fade while the new page rises a little; a camera opens out of its tile; with reduced motion only a short cross-fade',
          },
          {
            de: 'Glas auf Handy und iPad: nach einem Tipp bleibt keine Hover-Tönung mehr stehen',
            en: 'Glass on the phone and the iPad: no hover tint stays behind after a tap',
          },
          {
            de: 'Glas besser lesbar: Fenster im hellen Modus weiß, der aktive Tab auf einer deckenden Linse, Kameranamen auf einer dunkleren Kapsel, Fenster über der Kameraseite dunkel, Fokusringe auch auf Bildern und farbigen Flächen deutlich',
            en: 'Glass easier to read: windows white in light mode, the active tab on an opaque lens, camera names on a darker capsule, windows over the camera page dark, focus rings clear also on pictures and coloured surfaces',
          },
          {
            de: 'Glas am Handy: die Kameraseite ist auch unter der Statusleiste dunkel, oben schimmert nichts Helles mehr über dem Bild',
            en: 'Glass on the phone: the camera page is dark under the status bar too, no light shimmer above the picture any more',
          },
          {
            de: 'Glas: die Sentinel-Übersicht beginnt mit einem ruhigen Kopf (Zustand groß, Werte als Kapseln), „Ereignisse“ und „Kameras“ tragen ihr Symbol im Titel, der Speicherhinweis steht als Fußnote; „Sentinel öffnen“, „Räume“ und „Einrichtung“ liegen im Menü „⋯“',
            en: 'Glass: the Sentinel overview starts with a calm header (the state large, the values as capsules), “Events” and “Cameras” carry their symbol in the title, the storage notice is a footnote; “Open Sentinel”, “Rooms” and “Setup” are in the “⋯” menu',
          },
          {
            de: 'Glas: „Clip herunterladen“ ist eine schwebende Glasleiste über dem Bild mit „Von“ und „Bis“ als Segment und rundem Schließen-Knopf; am Handy bleibt das Bild randlos',
            en: 'Glass: “Download clip” is a floating glass bar over the picture with “From” and “To” as a segment and a round close button; on the phone the picture stays edge to edge',
          },
          {
            de: 'Clip-Leiste in beiden Stilen: das × bleibt in seiner Zeile, auch bei breiten Uhrzeiten (12-Stunden-Uhr)',
            en: 'Clip bar in both styles: the × stays on its line, also with wide times (12-hour clock)',
          },
          {
            de: 'Glas am iPad quer: neben dem offenen Detail bleiben die Knöpfe oben ganz, die Wetteranzeige wird kürzer oder weicht, die Chip-Leiste zeigt keine angeschnittenen Chips',
            en: 'Glass on the iPad in landscape: beside the open detail the buttons at the top stay whole, the weather pill gets shorter or gives way, the chip strip shows no cut-off chips',
          },
        ],
      },
    ],
  },
  {
    version: 40,
    date: '2026-10-10',
    title: { de: 'Vorschau Glas: Kameras', en: 'Glass preview: cameras' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas auf dem Handy und dem iPad hochkant: die Kameraseite füllt den Bildschirm, das Bild beginnt am oberen Rand, Zurück und Name liegen darüber, Tab- und Chip-Leiste weichen und kommen beim Zurückgehen wieder; die Seite ist dunkel, auch im hellen Modus',
            en: 'Glass on the phone and an upright iPad: the camera page fills the screen, the picture starts at the top edge with back and the name over it, the tab and chip bars step aside and come back when you go back; the page is dark, also in light mode',
          },
          {
            de: 'Glas: Steuerkapsel, Ton, Datum, Zoom und LIVE als Glas über Bild und Zeitleiste, Zeitleiste und Ereignisse als Segment, neben dem Namen LIVE oder die Uhrzeit des Bildes; ab 900 Pixel Breite das Bild mit runden Ecken und die Zeitleiste als dunkle Fläche neben der Seitenleiste',
            en: 'Glass: control capsule, sound, date, zoom and LIVE as glass over the picture and the timeline, timeline and events as a segment, next to the name LIVE or the picture’s time; from 900 pixels wide the picture with round corners and the timeline as a dark surface next to the sidebar',
          },
          {
            de: 'Glas: Sentinel-Übersicht, Sicherheit und Räume mit Kamera-Kacheln wie die Kamera-Karte der Übersicht, Ereignisleiste, Diagramm und Speicher im Glas-Look; die Einrichtung wählt Token oder Konto per Segment, Datum und Uhrzeit wählt man in einem Glas-Fenster',
            en: 'Glass: the Sentinel overview, security and rooms with camera tiles like the overview’s camera card, events strip, chart and storage in the glass look; the setup picks token or account with a segment, date and time are picked in a glass window',
          },
          {
            de: 'Sentinel-Übersicht in beiden Stilen: die Zahl der Segmente und der Ereignisse von heute mit Tausenderpunkt („48.210“), die Knöpfe oben nennen ihren Namen auch beim Darüberfahren mit der Maus',
            en: 'Sentinel overview in both styles: the number of segments and today’s events with digit grouping (“48,210”), the buttons at the top also show their name on mouse hover',
          },
        ],
      },
    ],
  },
  {
    version: 39,
    date: '2026-10-10',
    title: { de: 'Texte richtig geschrieben', en: 'Texts written properly' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Texte beginnen groß, Nomen und Namen sind richtig geschrieben (etwa „Türen & Fenster“, „Niemand zu Hause“, „Home Assistant“), in beiden Stilen und allen sieben Sprachen; vorher zeigte Glas nur den ersten Buchstaben groß und Klassisch viele Texte klein',
            en: 'Texts start with a capital and names are spelled right (for example “Doors & windows”, “Home Assistant”), in both styles and all seven languages; before, Glass only raised the first letter and Classic showed many texts in lower case',
          },
        ],
      },
    ],
  },
  {
    version: 38,
    date: '2026-10-10',
    title: { de: 'Vorschau Glas: übrige Seiten und Menüs', en: 'Glass preview: the other pages and menus' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: alle übrigen Seiten im Glas-Look (Raum, Sicherheit, Pool, Energie, Musik, Geräte, Automationen, Szenen, System, Einstellungen, Anmeldung) mit Kartentiteln über der Fläche, ruhigen Kopfkarten und Listen wie in den iOS-Einstellungen',
            en: 'Glass: all remaining pages in the glass look (room, security, pool, energy, music, devices, automations, scenes, system, settings, sign-in) with card titles above the cards, calm header cards and lists like in the iOS settings',
          },
          {
            de: 'Glas: iOS-Schalter in allen Listen, Segmente für Zeitraum, Pool-Modus, Stil, Hell/Dunkel und Ansicht, dazu runde Stepper, Auswahl-Pillen, Regler und Eingabefelder im Glas-Look',
            en: 'Glass: iOS switches in every list, segments for the period, pool mode, style, light/dark and view, plus round steppers, choice pills, sliders and text fields in the glass look',
          },
          {
            de: 'Glas im Raum: Licht- und Schalter-Kacheln schalten als Ganzes, Klima mit Soll-Kapsel − / +, Rollläden mit einem kleinen Rollo nach der Position; ebenso in den Fenstern „Klima“ und „Rollläden“',
            en: 'Glass in a room: light and switch tiles switch as a whole, climate with a target capsule − / +, blinds with a little blind that follows the position; the same in the “Climate” and “Blinds” windows',
          },
          {
            de: 'Glas ab 900 Pixel Breite: Bearbeiten mit den Größen S, M und L auch auf Sicherheit, Energie, Automationen, Szenen und System',
            en: 'Glass from 900 pixels wide: edit with the sizes S, M and L also on security, energy, automations, scenes and system',
          },
          {
            de: 'Glas: die Fenster der Chips nennen oben, was der Chip sagt („5 an“); das Mehr-Menü zeigt den Energieverbrauch von heute, die Zahl der Szenen und den Systemzustand, das Räume-Menü den Zustand jedes Raums wie die Raumkacheln',
            en: 'Glass: the chips’ windows say at the top what the chip says (“5 on”); the More menu shows today’s energy use, the number of scenes and the system state, the rooms menu each room’s state like the room tiles',
          },
        ],
      },
    ],
  },
  {
    version: 37,
    date: '2026-10-10',
    title: { de: 'Klima: richtige Temperatureinheit', en: 'Climate: the right temperature unit' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Klima: HAPulse übernimmt die Temperatureinheit aus Home Assistant; Thermostate mit hohem Höchstwert (etwa 90 °C) galten vorher als Fahrenheit, in Glas stand „°F“ und der Bogen der Klima-Karte blieb in beiden Stilen leer',
            en: 'Climate: HAPulse takes the temperature unit from Home Assistant; thermostats with a high maximum (about 90 °C) counted as Fahrenheit before, Glass showed “°F” and the climate card’s ring stayed empty in both styles',
          },
        ],
      },
    ],
  },
  {
    version: 36,
    date: '2026-10-09',
    title: { de: 'Hinweise und aktive Szenen; Vorschau Glas: Übersicht', en: 'Notices and active scenes; Glass preview: overview' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Übersicht: neue Karte „Hinweise“, nur wenn etwas abweicht (Alarm, Wasser, Rauch, offene Garage oder offenes Schloss, offene Fenster, Türen ab 10 Minuten, Störungen, Kameras ohne Aufnahme, die Tonne von heute oder morgen); ein Tipp öffnet das passende Fenster, im Bearbeiten-Modus lässt sie sich ausblenden',
            en: 'Overview: a new “Notices” card, only when something deviates (alarm, water, smoke, an open garage door or lock, open windows, doors open for 10 minutes, faults, cameras not recording, the bin due today or tomorrow); a tap opens the matching window, in edit mode it can be hidden',
          },
          {
            de: 'Szenen-Kacheln zeigen nach dem Aktivieren „Aktiv“, sonst die Zahl ihrer Geräte; Home Assistant kennt diesen Zustand nicht, deshalb gilt eine Szene als aktiv, bis sich eines ihrer Geräte ändert (Rollläden dürfen zwei Minuten nachfahren), Szenen ohne Geräteliste nie',
            en: 'Scene tiles show “Active” after you activate them, otherwise how many devices they have; Home Assistant has no such state, so a scene counts as active until one of its devices changes (blinds may keep moving for two minutes), scenes without a device list never',
          },
          {
            de: 'Energie-Karte: Netz und Solar gestapelt, mit der Zeile „PV-Ertrag“, wenn eine Solaranlage eingerichtet ist',
            en: 'Energy card: grid and solar stacked, with a “PV yield” line when solar is set up',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: die ganze Übersicht im Glas-Look, Titel über den Karten, ein Ring um die aktive Szene, Lichtkreise im Hauptraum, Geräte als Kacheln (Handy) oder Zeilen mit Schalter (Computer), Klima und Rollläden mit Raumauswahl; ein hier ausgeschaltetes Gerät bleibt als „Aus“ stehen, bis die Seite neu lädt',
            en: 'Glass: the whole overview in the glass look, titles above the cards, a ring around the active scene, light circles in the main room, devices as tiles (phone) or rows with a switch (computer), climate and blinds with a room choice; a device switched off here stays as “Off” until the page reloads',
          },
          {
            de: 'Glas: Energie für Tag, Woche oder Monat mit Verbrauchsbalken (Netz unten, eigener Solarstrom oben), dem Wert eines Balkens per Tipp und dem Vergleich mit dem Zeitraum davor',
            en: 'Glass: energy for a day, week or month with consumption bars (grid at the bottom, your own solar power on top), the value of a bar on a tap and the comparison with the period before',
          },
          {
            de: 'Glas ab 900 Pixel Breite: im Bearbeiten-Modus hat jede Karte eine Leiste mit den Größen S, M und L, Verschieben, Ausblenden und „⋯“ für Spalten und Höhe',
            en: 'Glass from 900 pixels wide: in edit mode every card has a bar with the sizes S, M and L, move, hide and “⋯” for columns and height',
          },
          {
            de: 'Glas: das Detail eines Lichts mit großem Helligkeitsregler, der Verlauf mit 24H, 7D und 30D; langes Drücken auf Szenen und Geräte der Übersicht öffnet das Kontextmenü mit „Raum öffnen“; die Chips oben zeigen ihre Art in Farbe',
            en: 'Glass: a light’s detail with a large brightness control, the history with 24H, 7D and 30D; a long press on scenes and devices of the overview opens the context menu with “Open room”; the chips at the top show their kind in colour',
          },
        ],
      },
    ],
  },
  {
    version: 35,
    date: '2026-10-08',
    title: { de: 'Vorschau Glas: Kontextmenü, Wischen, Inspector', en: 'Glass preview: context menu, swipe, inspector' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas: langes Drücken auf eine Karte in einem Raum (am Computer Rechtsklick) öffnet ein Menü mit Details, Ein/Aus, Favoriten und Ausblenden; kurzes Tippen bleibt, wie es war',
            en: 'Glass: a long press on a card in a room (a right click on a computer) opens a menu with details, on/off, favourites and hide; a short tap stays as it was',
          },
          {
            de: 'Glas: Zeilen nach links wischen, um eine Benachrichtigung zu verwerfen, ein Licht auszuschalten, eine Garage zu schließen oder ein Schloss zu verriegeln; die Aktion läuft erst beim Antippen, geöffnet und entriegelt wird nie per Wischen',
            en: 'Glass: swipe a row to the left to dismiss a notification, turn a light off, close a garage door or lock a lock; the action runs only when you tap it, nothing is ever opened or unlocked by swiping',
          },
          {
            de: 'Glas ab 1100 Pixel Breite: Details öffnen rechts neben der Seite, die bedienbar bleibt; ein Tipp auf eine andere Karte wechselt den Inhalt',
            en: 'Glass from 1100 pixels wide: details open on the right next to the page, which stays usable; tapping another card switches the content',
          },
        ],
      },
    ],
  },
  {
    version: 34,
    date: '2026-10-08',
    title: { de: 'Vorschau Glas: Fenster', en: 'Glass preview: windows' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas am Handy und am iPad hochkant: Fenster kommen als Blatt von unten und wachsen aus dem, was man angetippt hat; am Griff zieht man sie größer, kleiner oder nach unten weg, am Handy quer sind sie gleich groß',
            en: 'Glass on the phone and on an upright iPad: windows come up as a sheet and grow out of what you tapped; drag the grabber to make them taller or smaller or to pull them down, on a phone in landscape they open tall right away',
          },
          {
            de: 'Glas ab 900 Pixel Breite (Desktop, iPad quer): Fenster schweben als Glas-Dialoge in passender Breite über der Seite',
            en: 'Glass from 900 pixels wide (desktop, iPad in landscape): windows float over the page as glass dialogs with a fitting width',
          },
          {
            de: 'Glas: Rückfragen wie „Entriegeln“ oder „Garage öffnen“ sind eine eigene Seite im Fenster mit „Zurück“; der Ziffernblock des Alarms hat runde Tasten und wackelt bei falschem Code',
            en: 'Glass: questions such as “Unlock” or “Open garage” are a page of their own inside the window with “Back”; the alarm keypad has round keys and shakes on a wrong code',
          },
          {
            de: 'Glas am Handy: Benachrichtigungen aus dem Avatar-Menü als Fenster, neueste zuerst, mit Uhrzeit, Verwerfen und „Alle verwerfen“',
            en: 'Glass on the phone: notifications from the avatar menu as a window, newest first, with the time, dismiss and “Dismiss all”',
          },
          {
            de: 'Glas: Personen, Licht, Türen & Fenster, Garage, Schlösser, Alarm, Pool, Medien, Wetter und Müll im Glas-Look; der Neustart der Poolpumpe fragt im Fenster statt im Browser-Dialog',
            en: 'Glass: people, lights, doors & windows, garage, locks, alarm, pool, media, weather and waste in the glass look; restarting the pool pump asks in a window instead of a browser dialog',
          },
        ],
      },
    ],
  },
  {
    version: 33,
    date: '2026-10-07',
    title: { de: 'Vorschau Glas: ruhigere Tab-Leiste', en: 'Glass preview: calmer tab bar' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas am Handy: die Linse der Tab-Leiste gleitet langsamer zum neuen Eintrag, und die Leiste schrumpft und wächst beim Scrollen ruhiger, damit man die Bewegung sieht',
            en: 'Glass on the phone: the tab bar’s lens glides more slowly to the new entry, and the bar shrinks and grows more calmly when you scroll, so the motion can be seen',
          },
        ],
      },
    ],
  },
  {
    version: 32,
    date: '2026-10-06',
    title: { de: 'Vorschau Glas: neuer Rahmen', en: 'Glass preview: new frame' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Glas am Handy: die Tab-Leiste schwebt mit einer gleitenden Linse und schrumpft beim Scrollen nach unten zu einem Kreis; oben rechts öffnet der Avatar Benachrichtigungen, Bearbeiten und Einstellungen, auf Raumseiten führt oben links ein Knopf zurück',
            en: 'Glass on the phone: the tab bar floats with a gliding lens and shrinks to a circle when you scroll down; at the top right the avatar opens notifications, edit and settings, on room pages a button at the top left goes back',
          },
          {
            de: 'Glas am Desktop und iPad: schwebende Seitenleiste mit den Gruppen Zuhause, Bereiche und System, oben Glas-Knöpfe für Benachrichtigungen und Bearbeiten',
            en: 'Glass on desktop and iPad: a floating sidebar with the groups Home, Categories and System, glass buttons for notifications and edit at the top',
          },
          {
            de: 'Glas überall: große Seitentitel, am Handy werden sie beim Scrollen an einer weichen Kante zu einem kleinen Titel; Menüs, Verbindungsbanner und Fehlermeldungen im Glas-Look',
            en: 'Glass everywhere: large page titles, which on the phone become a small title at a soft edge when you scroll; menus, the connection banner and error messages in the Glass look',
          },
        ],
      },
    ],
  },
  {
    version: 31,
    date: '2026-10-06',
    title: { de: 'Vorschau: Stil „Glas“', en: 'Preview: “Glass” style' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Für Admins: unter Einstellungen → Darstellung den Stil „Klassisch“ oder „Glas“ wählen; Glas ändert nur Aussehen und Bewegung (iOS-Farben, Systemschrift, reines Schwarz im Dunkelmodus), alle Funktionen bleiben, und bei der Verwaltung für alle gilt der Stil für jeden Nutzer',
            en: 'For admins: choose the style “Classic” or “Glass” under Settings → Appearance; Glass only changes the look and the motion (iOS colours, system font, pure black in dark mode), every function stays, and with the shared administration the style applies to every user',
          },
          {
            de: 'Im Stil Glas: Glas-Stärke klar, getönt oder deckend und „Transparenz reduzieren“; Hell/Dunkel lässt sich weiterhin pro Gerät wählen',
            en: 'In the Glass style: glass strength clear, tinted or opaque, and “Reduce transparency”; light/dark can still be chosen per device',
          },
        ],
      },
    ],
  },
  {
    version: 30,
    date: '2026-10-06',
    title: { de: 'NVR: Clip speichern bleibt auf der Seite', en: 'NVR: saving a clip stays on the page' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: „Speichern“ eines fertigen Clips lädt das Video jetzt herunter, statt es anstelle von HAPulse zu öffnen; sehr große Clips öffnen sich zum Speichern in einem neuen Tab',
            en: 'NVR: “Save” on a finished clip now downloads the video instead of opening it in place of HAPulse; very large clips open in a new tab for saving',
          },
        ],
      },
    ],
  },
  {
    version: 29,
    date: '2026-10-06',
    title: { de: 'NVR: Kameraseite passt aufs Handy', en: 'NVR: camera page fits the phone' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Auf dem Handy endet die Kameraseite jetzt über der Tab-Leiste; „Clip erstellen“ und die Datumsauswahl lagen vorher teils dahinter, bei kleinem Bildschirm wird dafür das Bild etwas kleiner',
            en: 'NVR: On the phone the camera page now ends above the tab bar; “Create clip” and the date picker were partly behind it before, on a small screen the picture gets a little smaller for this',
          },
        ],
      },
    ],
  },
  {
    version: 28,
    date: '2026-10-06',
    title: { de: 'NVR: Clips herunterladen', en: 'NVR: download clips' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'NVR: „Clip herunterladen“ auf der Kameraseite speichert ein Ereignis (mit 5 s davor und danach) oder einen frei gewählten Zeitraum „von bis“ als Video in Originalauflösung mit Ton, bis 30 Minuten; die Kanten setzt man, indem man die Zeitleiste unter der Abspiel-Linie verschiebt',
            en: 'NVR: “Download clip” on the camera page saves an event (with 5 s before and after) or a freely chosen “from–to” range as a video in original resolution with sound, up to 30 minutes; you set the edges by moving the timeline under the playback line',
          },
          {
            de: 'NVR: Der fertige Clip lässt sich speichern und auf dem iPhone bis 100 MB direkt teilen, z. B. „Video sichern“ in Fotos; jedes Ereignis der Ereignisliste hat dafür einen eigenen Download-Knopf',
            en: 'NVR: The finished clip can be saved and, on the iPhone up to 100 MB, shared directly, e.g. “Save Video” to Photos; every event in the event list has its own download button for this',
          },
        ],
      },
    ],
  },
  {
    version: 27,
    date: '2026-10-05',
    title: { de: 'Fette Zahlen in echter Schriftstärke', en: 'Bold numbers in their real weight' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'Zahlen in der Datenschrift (z. B. Pool-Ring, Wetter, Klima, Systemwerte, NVR-Kennzahlen) erscheinen in ihrer echten Stärke statt künstlich verdickt; halbfette Zahlen sehen nicht mehr aus wie normale',
            en: 'Numbers in the data font (e.g. pool ring, weather, climate, system values, NVR figures) show in their real weight instead of artificially thickened; medium-weight numbers no longer look like regular ones',
          },
        ],
      },
    ],
  },
  {
    version: 26,
    date: '2026-10-05',
    title: { de: 'NVR: „Sentinel öffnen“ an der Abspielposition', en: 'NVR: “Open in Sentinel” at the playback position' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: „Sentinel öffnen“ auf der Kameraseite öffnet Sentinel wieder an der Stelle, die gerade läuft oder pausiert ist, statt live; ebenso „In Safari öffnen“ beim Bild-in-Bild-Hinweis der Home-Bildschirm-App',
            en: 'NVR: “Open in Sentinel” on the camera page opens Sentinel at the moment that is playing or paused again instead of live; so does “Open in Safari” in the picture-in-picture note of the Home Screen app',
          },
        ],
      },
    ],
  },
  {
    version: 25,
    date: '2026-10-05',
    title: { de: 'NVR: Hängende Aufnahme wird angezeigt', en: 'NVR: a stalled recording is shown' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'NVR: Schreibt eine Kamera keine Aufnahmen mehr, obwohl sie verbunden ist, zeigen Kachel, Statuspille, Startseiten-Karte und Sicherheitsseite „Aufnahme hängt“; Sentinel startet die Aufnahme selbst neu, die Anzeige verschwindet mit der nächsten Aufnahme',
            en: 'NVR: when a camera stops writing recordings while still connected, its tile, the status pill, the home card and the security page show “Recording stalled”; Sentinel restarts the recording itself and the notice goes away with the next recording',
          },
        ],
      },
    ],
  },
  {
    version: 24,
    date: '2026-10-05',
    title: { de: 'NVR: „gestern“ in der Ereignisleiste', en: 'NVR: “yesterday” in the events strip' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: In der Ereignisleiste steht bei Ereignissen von vor Mitternacht „gestern“ vor der Uhrzeit, bei älteren ein kurzes Datum; heutige zeigen weiter nur die Uhrzeit',
            en: 'NVR: in the events strip, events from before midnight show “yesterday” in front of the time, older ones a short date; today’s still show the time only',
          },
        ],
      },
    ],
  },
  {
    version: 23,
    date: '2026-10-04',
    title: { de: 'NVR: Ereigniszahl für den sichtbaren Tag', en: 'NVR: event count for the visible day' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: Die Zahl im Reiter „Ereignisse“ der Kameraseite zählt nur den Tag in der Mitte der Zeitleiste; auf heute passt sie zur Zahl auf der Kamerakachel, die Liste zeigt weiter alle geladenen Tage',
            en: 'NVR: the number in the camera page’s Events tab counts only the day in the middle of the timeline; on today it matches the camera tile, the list still shows every loaded day',
          },
        ],
      },
    ],
  },
  {
    version: 22,
    date: '2026-10-04',
    title: { de: 'NVR: Ereignis-Markierungen gruppiert', en: 'NVR: event markers grouped' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: Ereignisse, die auf der Zeitleiste der Kameraseite übereinander lägen, erscheinen als eine Markierung mit Zahl; ein Tippen zoomt in die Gruppe hinein und spielt von dort ab',
            en: 'NVR: events that would overlap on the camera page timeline show as one marker with a count; a tap zooms into the group and plays from there',
          },
        ],
      },
    ],
  },
  {
    version: 21,
    date: '2026-10-04',
    title: { de: 'NVR: Ereignisse der letzten 24 Stunden', en: 'NVR: events of the last 24 hours' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: Die Ereignisleiste auf der NVR-Seite zeigt jetzt die Ereignisse der letzten 24 Stunden statt nur der letzten 40',
            en: 'NVR: the events strip on the NVR page now shows the events of the last 24 hours instead of only the last 40',
          },
        ],
      },
    ],
  },
  {
    version: 20,
    date: '2026-10-04',
    title: { de: 'NVR: Dezimalkomma und neue Ereignisse beim Zurückschauen', en: 'NVR: decimal comma and new events while playing back' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: Die Kameraseite zeigt neue Ereignisse auch beim Zurückschauen, laufende Ereignisse wachsen weiter und das Aufnahmeband wird länger',
            en: 'NVR: the camera page shows new events while you play back a recording too; running events keep growing and the recording band extends',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Speicherwerte erscheinen mit dem Dezimaltrennzeichen der eingestellten Sprache (Deutsch „7,7 GB“, Englisch „7.7 GB“)',
            en: 'NVR: storage values use the decimal separator of the selected language (German "7,7 GB", English "7.7 GB")',
          },
        ],
      },
    ],
  },
  {
    version: 19,
    date: '2026-10-02',
    title: { de: 'Kamerabild mit Abstand zum Titel', en: 'Camera picture clear of the title' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Auf kleinen Handy-Bildschirmen rutscht das Kamerabild nicht mehr unter den Titel, die Zeitleiste nimmt den restlichen Platz',
            en: 'NVR: on small phone screens the camera picture no longer slides under the title; the timeline takes the remaining space',
          },
        ],
      },
    ],
  },
  {
    version: 18,
    date: '2026-10-02',
    title: { de: 'LIVE-Marke gut lesbar', en: 'Readable LIVE label' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Die orange Abspiel-Linie verdeckt die LIVE-Marke in der Zeitleiste nicht mehr',
            en: 'NVR: the orange playhead line no longer covers the LIVE label on the timeline',
          },
        ],
      },
    ],
  },
  {
    version: 17,
    date: '2026-10-01',
    title: { de: 'Ruhiges Zoomen der Zeitleiste', en: 'Calm timeline zoom' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Beim Zoomen der Zeitleiste springt der Inhalt nicht mehr kurz weg',
            en: 'NVR: zooming the timeline no longer makes its content jump for a moment',
          },
          {
            de: 'NVR: Wer während des Spulens oder in der Pause zoomt, bleibt an der gewählten Stelle, statt zum Video zurückzuspringen',
            en: 'NVR: zooming while scrubbing or paused keeps the spot you picked instead of jumping back to the video',
          },
        ],
      },
    ],
  },
  {
    version: 16,
    date: '2026-09-30',
    title: { de: 'Ruhige Zeitleiste beim Spulen', en: 'A calm timeline while scrubbing' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Beim Hinspulen bleibt der Zeiger der Zeitleiste an der gewählten Stelle, bis das Video dort normal läuft — er springt nicht mehr hin und her',
            en: 'NVR: while the video fast-forwards to where you scrolled, the timeline pointer stays there until the video plays normally — no more jumping around',
          },
          {
            de: 'NVR: Das Video kommt genau dort an, wo man hingescrollt hat — vorher landete es manchmal 30 s daneben oder hielt bei weiten Strecken zu früh an',
            en: 'NVR: the video arrives exactly where you scrolled — before, it sometimes landed 30 s off or stopped short on long distances',
          },
          {
            de: 'NVR: Das Datum beim Tageswechsel steht neben dem Aufnahmebalken statt darunter',
            en: 'NVR: the date at midnight sits beside the recording bar instead of beneath it',
          },
        ],
      },
    ],
  },
  {
    version: 15,
    date: '2026-09-29',
    title: { de: 'Ereignisse mit Dauer', en: 'Events with a duration' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'NVR: ein Ereignis zeigt, wie lange es ging — in der Zeitleiste als Balken bis zur letzten Bewegung, in der Liste als Dauer; ein laufendes Ereignis pulsiert und heißt „läuft“',
            en: 'NVR: an event shows how long it lasted — a bar up to the last movement on the timeline, the duration in the list; a running event pulses and reads “running”',
          },
        ],
      },
    ],
  },
  {
    version: 14,
    date: '2026-09-29',
    title: { de: 'Radfahrer zählen als Person', en: 'Cyclists count as persons' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'NVR: Ereignisse mit mehreren Klassen zeigen die wichtigste zuerst (Person vor Tier, Fahrrad und Fahrzeug) — ein Radfahrer ist eine Person',
            en: 'NVR: events with several classes show the most important one first (person before animal, bike and vehicle) — a cyclist is a person',
          },
          {
            de: 'NVR: ein Klassenfilter blendet ein Ereignis nur aus, wenn alle seine Klassen aus sind; die Chips zählen jede enthaltene Klasse',
            en: 'NVR: a class filter hides an event only when all of its classes are off; the chips count every class an event contains',
          },
        ],
      },
    ],
  },
  {
    version: 13,
    date: '2026-09-28',
    title: { de: 'Fokus auf „Alles klar“', en: 'Focus on “Got it”' },
    sections: [
      {
        kind: 'fixed',
        items: [
          {
            de: '„Was ist neu“ öffnet mit dem Fokus auf „Alles klar“ statt mit einem orangen Rahmen um das ganze Fenster',
            en: 'What’s New opens with the focus on “Got it” instead of an orange frame around the whole window',
          },
          {
            de: 'Fenster, die sich ohne Klick öffnen, zeigen keinen Fokusrahmen mehr um das ganze Fenster',
            en: 'Windows that open without a click no longer show a focus frame around the whole window',
          },
        ],
      },
    ],
  },
  {
    version: 12,
    date: '2026-09-28',
    title: { de: 'Bild-in-Bild in der Home-Bildschirm-App', en: 'Picture-in-picture in the Home Screen app' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Bild-in-Bild sperrt Apple in Home-Bildschirm-Apps auf iPhone und iPad — der Knopf sagt das jetzt und öffnet die Kamera auf Wunsch in Safari, wo es geht',
            en: 'Apple blocks picture-in-picture in Home Screen apps on iPhone and iPad — the button now says so and can open the camera in Safari, where it works',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'NVR: Die Speicherwarnung und der Hinweis „Kompatibilitätsmodus“ erschienen als interner Text statt übersetzt',
            en: 'NVR: the storage warning and the “compatibility mode” label showed an internal key instead of the text',
          },
        ],
      },
    ],
  },
  {
    version: 11,
    date: '2026-09-28',
    title: { de: 'Schloss-Chip und Feinschliff', en: 'Locks chip and polish' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Chip „Schlösser“ in der Übersicht: ruhig, wenn alles verriegelt ist, rot bei einem offenen Schloss, gelb bei einer Störung — ein Tipp öffnet alle Schlösser zum Ver- und Entriegeln',
            en: 'A “Locks” chip on the Overview: calm when everything is locked, red for an open lock, amber for a fault — a tap lists every lock to lock or unlock',
          },
          {
            de: 'Dieses „Was ist neu“ zeigt jetzt auch unsere eigenen Erweiterungen (F1 bis F11), auf Deutsch und Englisch',
            en: 'This What’s New now also lists this fork’s own extensions (F1 to F11), in German and English',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Ein blockiertes oder nicht erreichbares Schloss heißt überall „Störung“ statt „Alle verriegelt“ — im Chip, in der Sicherheitskarte und auf der Sicherheitsseite',
            en: 'A jammed or unreachable lock reads “fault” everywhere instead of “All locked” — in the chip, the security card and on the Security page',
          },
          {
            de: 'Einstellungen: kurze Erklärung, dass „Darstellung“ für alle gilt und „Hell/Dunkel auf diesem Gerät“ nur hier',
            en: 'Settings: a short note that “Appearance” applies to everyone and “Light/dark on this device” only here',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Pool: Die Restzeit im Manuell-Ring ragt nicht mehr in den Ring — die Einheit steht jetzt darunter („Min. übrig“)',
            en: 'Pool: the remaining time no longer runs into the manual ring — the unit now sits below (“min left”)',
          },
          {
            de: 'Die Hell/Dunkel-Knöpfe sind gleich breit, „Vorgabe“ sitzt mittig, und am Handy passt die Leiste in die Zeile',
            en: 'The light/dark buttons are equally wide, “Default” is centred, and on phones the toggle fits the row',
          },
          {
            de: 'NVR: Das Symbol „In Sentinel öffnen“ ist am Handy wieder zu sehen (vorher ein leerer Rahmen)',
            en: 'NVR: the “Open in Sentinel” icon shows on phones again (it was an empty frame)',
          },
        ],
      },
    ],
  },
  {
    version: 10,
    date: '2026-09-27',
    title: { de: 'Garagentore und schnellere Kameras', en: 'Garage doors and faster cameras' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Garagentore und Tore werden wie Schlösser behandelt: eigener Bereich auf der Sicherheitsseite und im Raum, Chip „Garage“ in der Übersicht, Zeile in der Sicherheitskarte',
            en: 'Garage doors and gates are handled like locks: their own section on the Security page and in rooms, a “Garage” chip on the Overview, a line in the security card',
          },
          {
            de: 'Öffnen fragt immer nach, Schließen geht sofort; ein offenes Tor ist rot, ein nicht erreichbares gelb',
            en: 'Opening always asks first, closing is immediate; an open door is red, an unreachable one amber',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Garagentore stehen nicht mehr bei den Rollläden',
            en: 'Garage doors no longer appear among the blinds',
          },
          {
            de: 'Eine Kamera öffnet sofort mit dem Bild ihrer Kachel, Live startet ohne Wartezeit, und die Kacheln laden kleinere Bilder',
            en: 'A camera opens with its tile picture at once, live starts without waiting, and the tiles load smaller pictures',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: '„Ereignisse heute“ und die Karte „Ereignisse pro Stunde“ zählen in deiner Zeitzone (vorher 2 Stunden verschoben)',
            en: '“Events today” and the events-per-hour chart count in your time zone (they were two hours off)',
          },
          {
            de: 'Scheitert die schnelle Live-Verbindung, läuft Live als Video weiter statt als Standbilder',
            en: 'When the fast live connection fails, live keeps running as video instead of still pictures',
          },
        ],
      },
    ],
  },
  {
    version: 9,
    date: '2026-09-26',
    title: { de: 'Einstellungen für alle', en: 'Settings for everyone' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Ein HA-Admin übernimmt seine HAPulse-Einstellungen einmal für alle — alle Nutzer und Geräte folgen, nur Admins ändern sie; Favoriten und Sprache bleiben pro Person',
            en: 'An HA admin takes over their HAPulse settings for everyone once — all users and devices follow, only admins change them; favourites and language stay per person',
          },
          {
            de: 'Hell/Dunkel pro Gerät, z. B. ein Wandtablet, das immer dunkel ist',
            en: 'Light/dark per device, e.g. a wall tablet that is always dark',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Seitenleiste: Übersicht, Räume, NVR und Pool stehen vorn',
            en: 'Sidebar: Overview, Rooms, NVR and Pool come first',
          },
          {
            de: 'Ist Sentinel verbunden, kommen alle Kameras von dort; der Admin ordnet sie den Räumen zu',
            en: 'Once Sentinel is connected, every camera comes from it; the admin assigns them to rooms',
          },
          {
            de: 'Zahlen folgen der Sprache: Dezimalkomma und Tausenderpunkt überall',
            en: 'Numbers follow the language: decimal comma and thousands separators everywhere',
          },
          {
            de: 'Pool: Restzeit ab einer Stunde als Stunden, „Läuft bis morgen, 15:11“ über Mitternacht, Modus-Umschalter passt aufs Handy',
            en: 'Pool: remaining time in hours from one hour on, “Runs until tomorrow, 15:11” past midnight, the mode switch fits on phones',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Die Raumliste der Klimakarte scrollt nicht mehr seitlich',
            en: 'The climate card’s room list no longer scrolls sideways',
          },
        ],
      },
    ],
  },
  {
    version: 8,
    date: '2026-09-26',
    title: { de: 'Zuverlässiger und sicherer', en: 'More reliable and safer' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Entriegeln fragt immer nach; Schlösser mit Code bekommen ein Code-Feld',
            en: 'Unlocking always asks first; locks with a code get a code field',
          },
          {
            de: 'NVR: Warnung, wenn das Aufnahme-Laufwerk fehlt',
            en: 'NVR: a warning when the recording drive is missing',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Der Alarm lässt sich auch während der Ein- und Ausgangsverzögerung unscharf schalten',
            en: 'The alarm can be disarmed during the entry and exit delay',
          },
          {
            de: 'Schlägt eine Aktion in Home Assistant fehl, erscheint eine Meldung statt nichts',
            en: 'When an action fails in Home Assistant, a message appears instead of nothing',
          },
          {
            de: 'Nach einem Update lädt HAPulse fehlende Seitenteile neu statt einer leeren Seite; beim Start wird Home Assistant erneut versucht',
            en: 'After an update HAPulse reloads missing page parts instead of showing a blank page; at start it retries Home Assistant',
          },
          {
            de: 'Regler senden beim Loslassen, Tastatur-Änderungen an Lampen kommen an, Klima-Schritte und Grenzen stimmen',
            en: 'Sliders send on release, keyboard changes to lights arrive, climate steps and limits are respected',
          },
          {
            de: 'NVR hinter einem Reverse-Proxy funktioniert, ein fehlender Zugriff wird als Fehler angezeigt',
            en: 'The NVR works behind a reverse proxy, and missing access is shown as an error',
          },
          {
            de: 'Kalendertage im NVR und das Pool-Laufzeit-Diagramm bleiben bei der Zeitumstellung richtig',
            en: 'NVR calendar days and the pool runtime chart stay right across daylight-saving changes',
          },
        ],
      },
    ],
  },
  {
    version: 7,
    date: '2026-09-25',
    title: { de: 'Flüssigere Wiedergabe', en: 'Smoother playback' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Scrubben in der Zeitleiste fährt die Wiedergabe genau dorthin und bleibt stehen — kein Überschießen mehr beim schnellen Scrollen',
            en: 'Scrubbing the timeline drives playback exactly there and stops — no more overshoot when scrolling fast',
          },
          {
            de: 'Bei Sprüngen bleibt das Standbild, bis das neue Video wirklich läuft — kein grauer Blitz',
            en: 'On jumps the still stays until the new video really runs — no grey flash',
          },
          {
            de: 'Tempo-Knöpfe ändern die Geschwindigkeit an Ort und Stelle',
            en: 'Speed buttons change the speed in place',
          },
          {
            de: 'Beim Öffnen einer Kamera erscheint sofort das Bild ihrer Kachel',
            en: 'Opening a camera shows its tile picture at once',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Ein Ereignis aus der Übersicht öffnet die richtige Aufnahme statt „keine Aufnahme“',
            en: 'An event opened from the overview lands on its recording instead of “no recording”',
          },
        ],
      },
    ],
  },
  {
    version: 6,
    date: '2026-09-22',
    title: { de: 'Kameraseite und App-Symbol', en: 'Camera page and app icon' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Sentinel mit einem Scrypted-Konto verbinden — Benutzername und Passwort werden einmal gegen einen Zugang getauscht',
            en: 'Connect Sentinel with a Scrypted account — user name and password are exchanged for an access token once',
          },
          {
            de: 'Das gewählte App-Symbol ist auch das Symbol auf dem Home-Bildschirm und im Browser-Tab',
            en: 'The chosen app symbol is also the home-screen and browser-tab icon',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Die Kameraseite ist dieselbe wie in Sentinel; die Bühne schmiegt sich ans Bild',
            en: 'The camera page is the same as in Sentinel; the stage hugs the picture',
          },
          {
            de: 'Die NVR-Karte steht in der Übersicht nach Müll und Sicherheit',
            en: 'The NVR card sits after Waste and Security on the Overview',
          },
        ],
      },
    ],
  },
  {
    version: 5,
    date: '2026-09-19',
    title: { de: 'Gemeinsamer Player mit Sentinel', en: 'One player with Sentinel' },
    sections: [
      {
        kind: 'changed',
        items: [
          {
            de: 'Player, Zeitleiste und Kacheln stammen aus demselben Paket wie Sentinels eigene Oberfläche — beide sehen gleich aus und verhalten sich gleich',
            en: 'Player, timeline and tiles come from the same package as Sentinel’s own interface — both look and behave the same',
          },
          {
            de: 'Das Kamerabild ohne schwarze Balken, die Zeitleiste reicht bis oben',
            en: 'The camera picture without black bars, the timeline reaches the top',
          },
        ],
      },
      {
        kind: 'fixed',
        items: [
          {
            de: 'Einrichtung verständlicher, ein alter Ladefehler verschwindet nach dem Speichern',
            en: 'Clearer setup, and a stale loading error clears after saving',
          },
          {
            de: 'Zugangs-Token landen nie in einem Einstellungs-Export',
            en: 'Access tokens never end up in a settings export',
          },
        ],
      },
    ],
  },
  {
    version: 4,
    date: '2026-09-12',
    title: { de: 'Sentinel NVR in HAPulse', en: 'Sentinel NVR in HAPulse' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'NVR-Seite für Sentinel NVR im HAPulse-Stil: Systemstatus, Ereignisse, Kameras mit Live und Aufnahmen, Ereignisse pro Stunde, Speicher',
            en: 'An NVR page for Sentinel NVR in HAPulse style: system status, events, cameras with live and recordings, events per hour, storage',
          },
          {
            de: 'NVR-Bereich auf der Sicherheitsseite und NVR-Karte in der Übersicht',
            en: 'An NVR section on the Security page and an NVR card on the Overview',
          },
          {
            de: 'Pool: manueller Betrieb mit wählbarer Dauer bis 24 Stunden, auch die Dauer für Siri und den Taster',
            en: 'Pool: manual run with a chosen duration up to 24 hours, including the duration for Siri and the button',
          },
        ],
      },
    ],
  },
  {
    version: 3,
    date: '2026-09-09',
    title: { de: 'Müllabholung', en: 'Waste collection' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Karte „Müllabholung“ in der Übersicht: erkennt die Tonnen automatisch, die nächste zuerst, mit Countdown („Heute“, „in 3 Tagen“)',
            en: 'A “Waste collection” card on the Overview: finds the bins automatically, next pickup first, with a countdown (“Today”, “in 3 days”)',
          },
          {
            de: 'Ein Tipp zeigt die nächsten Termine, verlegte Abholungen sind markiert',
            en: 'A tap shows the upcoming dates, rescheduled pickups are marked',
          },
        ],
      },
    ],
  },
  {
    version: 2,
    date: '2026-09-03',
    title: { de: 'Verlauf im Detailfenster', en: 'History in the detail view' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Zeitbereich 24H / 7D / 30D im Detailfenster, die Wahl merkt sich HAPulse pro Person',
            en: 'A 24H / 7D / 30D range in the detail view, remembered per person',
          },
        ],
      },
      {
        kind: 'changed',
        items: [
          {
            de: 'Pool-Kacheln öffnen das Detailfenster mit Verlauf und Logbuch',
            en: 'Pool tiles open the detail view with history and logbook',
          },
          {
            de: 'Das Pool-Laufzeit-Diagramm zeigt den Wert jedes Tages, und der Bereichswechsel blendet sanft über',
            en: 'The pool runtime chart shows each day’s value, and switching the range cross-fades',
          },
        ],
      },
    ],
  },
  {
    version: 1,
    date: '2026-08-25',
    title: { de: 'Pool-Seite', en: 'Pool page' },
    sections: [
      {
        kind: 'added',
        items: [
          {
            de: 'Pool-Seite zur Steuerung der Poolpumpe: Status, Modus (Aus / Automatik / Manuell), Solar-Anzeige mit einstellbarer Schwelle, Manuell-Timer, Laufzeit und Verbrauch',
            en: 'A Pool page to control the pool pump: status, mode (off / automatic / manual), a solar gauge with an adjustable threshold, manual timer, runtime and consumption',
          },
          {
            de: 'Grafischer Wochen-Zeitplan: Abschnitte ein- und ausschalten, Grenzen ziehen — auch am Handy',
            en: 'A graphical weekly schedule: switch segments on and off, drag their edges — on phones too',
          },
          {
            de: 'Pool-Chip in der Übersicht mit Schnellzugriff',
            en: 'A Pool chip on the Overview with quick controls',
          },
          {
            de: 'Diagramm der Pumpenlaufzeit pro Tag',
            en: 'A chart of the pump runtime per day',
          },
        ],
      },
    ],
  },
];

/** The fork release this build reports — always the newest. */
export const CURRENT_FORK_VERSION: number = FORK_RELEASES[0]!.version;

/** "F11" */
export function forkLabel(version: number): string {
  return `F${version}`;
}

/** Fork releases newer than `since`; `null` = nothing to catch up on (fresh install). */
export function forkReleasesSince(since: number | null): ForkRelease[] {
  if (since === null) return [];
  return FORK_RELEASES.filter((r) => r.version > since);
}

/** German for German UIs, English for every other language. */
export function pickText(text: ForkText, locale: string): string {
  return locale.toLowerCase().startsWith('de') ? text.de : text.en;
}

const KIND_HEADING: Record<ChangeKind, string> = { added: 'Neu / Added', changed: 'Geändert / Changed', fixed: 'Behoben / Fixed' };

/** CHANGELOG.fork.md — German first, English in italics below each line. Kept here so the generator script and the
 *  test (which checks the committed file is current) render the very same text. */
export function renderForkChangelogMarkdown(releases: readonly ForkRelease[] = FORK_RELEASES): string {
  const lines = [
    '# Changelog — Fork-Erweiterungen',
    '',
    'Die eigenen Erweiterungen dieses Forks (F1, F2, …), zusätzlich zu den Upstream-Releases in `CHANGELOG.md`.',
    'In der App: „Was ist neu“ nach einem Update und Einstellungen → Über.',
    '',
    '<!-- Generiert aus packages/core/src/forkChangelog.ts: `npm run build -w @hapulse/core && node packages/core/scripts/gen-fork-changelog.mjs`.',
    '     Nicht von Hand ändern — die Datei wird überschrieben. -->',
    '',
  ];
  for (const r of releases) {
    lines.push(`## ${forkLabel(r.version)} — ${r.date}`, '', `**${r.title.de}** · _${r.title.en}_`, '');
    for (const kind of ['added', 'changed', 'fixed'] as const) {
      const section = r.sections.find((s) => s.kind === kind);
      if (!section || section.items.length === 0) continue;
      lines.push(`### ${KIND_HEADING[kind]}`, '');
      for (const item of section.items) lines.push(`- ${item.de}  `, `  _${item.en}_`);
      lines.push('');
    }
  }
  return lines.join('\n');
}
