# Mitteilungen der App

Kleiner Dienst im eigenen Haus: Er hört Home Assistant und Sentinel zu und schickt der HAPulse-App Mitteilungen, auch wenn
sie geschlossen ist. Zwischen dem Haus und Apple steht keine fremde Cloud.

**Stand 28.12.2026:** Dienst und App fertig und mit Tests geprüft, aber noch nie an Apple gesendet (es fehlt der Schlüssel aus
dem Apple-Entwicklerkonto) und noch nicht auf dem Server.

## Was gemeldet wird

| Art | Wann | Wie laut | Abschaltbar |
|---|---|---|---|
| Klingel | eine Klingel aus HAPulse läutet | dringend, mit Bild und Gong | ja, auch Bild und Ton |
| Rauch, Gas, Wasser | Melder mit `device_class` `smoke`, `gas`, `carbon_monoxide`, `moisture` | kritisch, mit Alarmton | nein |
| Alarm | `alarm_control_panel` auf `triggered` | kritisch, mit Alarmton | nein |
| Regen | Regen, Schnee, Hagel oder Gewitter in höchstens einer Stunde und ein Fenster offen, einmal in 6 Stunden | normal | ja, auch „Heute nicht mehr“ |
| Müll | am Vorabend zwischen 18 und 22 Uhr | still | ja |
| Person | Person an einer Kamera, wenn niemand zu Hause ist; je Kamera und Tag eine Mitteilung, die mitzählt | still, mit Bild | ja, anfangs aus |
| Störung | Melder mit `device_class` `problem` seit 10 Minuten; Kamera, die seit 10 Minuten nicht aufzeichnet | normal | ja |

Was danach passiert, ändert dieselbe Mitteilung ohne Ton: „Paul hat geöffnet, 16:43 Uhr.“, „Paul kümmert sich darum.“,
„Vorbei seit 16:53 Uhr.“ Ein nicht erreichbarer Melder gilt nie als „vorbei“. Gefahren zählen auch, wenn ihr Melder in HAPulse
ausgeblendet ist. „Kritisch“ (Ton trotz „Lautlos“) braucht Apples Erlaubnis; ohne sie ist es „dringend“.

## Live-Anzeigen

Karten auf dem Sperrbildschirm und in der Dynamic Island, die sich von selbst ändern. Der Dienst startet sie über Apple, auch
wenn die App geschlossen ist (ab iOS 18), ändert und beendet sie. Ein Schalter je Person (`live`) gilt für beide.

| Karte | Von | Bis | Ton |
|---|---|---|---|
| Backofen (Home Connect, erkannt an `platform` und `translation_key`) | er läuft (`run`) | er ist aus; „pause“ = Tür offen zählt bis zu 5 Minuten als an | einmal, wenn er vorgeheizt ist |
| Garagentor (`cover` mit `garage` oder `gate`) | seit 10 Minuten offen | zu, danach noch 2 Minuten „Geschlossen“ | keiner |

**Vor dem Erlauben steht eine Karte still.** iOS fragt bei den ersten Karten „Erlauben“, später „Immer erlauben“, und gibt die
Adresse zum Ändern erst nach diesem Tipp heraus. Der Dienst kann daran nichts ändern, deshalb kommt der Backofen ohne
Temperatur und Kurve auf den Bildschirm („Heizt vor“ und die laufende Zeit), beides folgt mit der ersten Änderung. Das Journal
nennt den Moment: `live oven: can be changed N s after its beginning`.

- Zwei Karten stapelt iOS. Vorn liegt das offene Tor mit „Schließen“, das geschlossene hinter dem Backofen (`relevance-score`).
- „Vorgeheizt“ meldet der Ofen nur für etwa 6 Sekunden und nach jeder neuen Temperatur wieder; es zählt das erste Mal. Kommt es
  25 Minuten nicht (z. B. beim Auftauen), steht dort „Eingeschaltet“.
- „Niemand zu Hause“ steht nur da, wenn Home Assistant von jeder Person weiß, wo sie ist, und keine zu Hause ist.
- Zehn Minuten nicht erreichbar oder fast acht Stunden alt: Die Karte verschwindet. iOS beendet sie nach acht Stunden ohnehin.
- Wer die Karte wegwischt, bekommt sie für dasselbe Backen oder Offenstehen nicht wieder.
- Temperaturen gehen mit Priorität 5 (zählen nicht zu Apples Stundengrenze), höchstens alle 15 Sekunden.

## Aufbau (`src/`)

| Datei | Zweck |
|---|---|
| `rules.ts` | Wann entsteht eine Mitteilung? Ohne Netz und Uhr. Merkt sich Gemeldetes (`RulesState`), damit ein Neustart nichts wiederholt. |
| `note.ts`, `text.ts`, `payload.ts` | Eine Mitteilung, ihre Texte (`push.*` in `packages/core/locales`, je Gerät übersetzt) und das, was Apple bekommt (höchstens 4096 Bytes) |
| `prefs.ts` | Was jemand abschalten darf, je Home-Assistant-Benutzer |
| `house.ts` | Verbindung zu Home Assistant (`@hapulse/core`) und Sentinel (`@sentinel-nvr/web/api`); Klingeln, ausgeblendete Geräte und Wetter wie in HAPulse eingestellt (`hapulse:global`) |
| `apns.ts`, `post.ts` | Apple über HTTP/2, wer es bekommt, neue Versuche, tote Adressen vergessen |
| `live.ts`, `livepost.ts` | Live-Anzeigen: wann welche Karte (ohne Netz und Uhr) und der Abgleich mit den Geräten |
| `pictures.ts` | Bilder: nur im Speicher, höchstens 6 Stunden, unter einer zufälligen Adresse |
| `server.ts` | Schnittstelle für die App |
| `store.ts` | `state.json` (600): Geräte, Einstellungen, Nachrichten, Gemeldetes |

Bauen und prüfen (im Hauptordner): `npm run typecheck -w @hapulse/push`, `npm test -w @hapulse/push`,
`npm run build -w @hapulse/push` → `dist/serve.js`, eine Datei ohne `node_modules`.

## Schnittstelle `/push/api/`

Anmeldung mit dem Home-Assistant-Token der HAPulse-Sitzung (`Authorization: Bearer …`), geprüft wie beim Haus-Assistenten
(`apps/assistant/src/haAuth.ts`). Fehler sind `{ "error": "<code>" }`.

| Aufruf | Antwort |
|---|---|
| `GET me` | `prefs`, eigene `devices`, `state` (`home`, `cameras`: `connected`, `connecting`, `off`), eigene `messages` (`id`, `from`, `text`, `at`, `read`; neueste zuerst) |
| `PUT prefs` | geänderte Felder: `ring`, `ringPicture`, `ringSound` (`gong`, `standard`, `off`), `ringRepliesOff`, `rain`, `waste`, `person`, `faults`, `live` |
| `PUT device` | `id`, `token` (hex, leer ohne Erlaubnis), `env` (`production`, `sandbox`), `name`, `model` (`iphone`, `ipad`), `permission` (`allowed`, `quiet`, `denied`, `unasked`), `critical`, `locale`, `origin` (Adresse von HAPulse, für die Bilder) |
| `PUT live` `{id, start}` oder `{id, card, token}` | 204; Apples Adressen für Live-Anzeigen: `start` zum Starten, `token` zum Ändern der Karte `card` (leer = weggewischt) |
| `DELETE device` `{id}` | 204; ein Admin darf jedes Gerät entfernen |
| `POST test` `{id}` | `ok` oder `reason`: `denied`, `unasked`, `lost`, `key`, `apple` |
| `POST message` `{text}` | eine Nachricht aus dem Haus-Assistenten an die eine Person aus `PUSH_MESSAGE_TO`, mit dem Namen der angemeldeten Person als Absender. `ok` oder `reason`: `no_device`, `denied`, `unasked`, `lost`, `key`, `apple`. 404 `no_recipient` ohne Empfänger, 400 bei leerem Text oder über 600 Zeichen, 429 nach zehn Nachrichten einer Person in einer Stunde. Wer schreibt und was, steht nicht im Protokoll. Die Nachricht bleibt zum Nachlesen gespeichert, siehe unten |
| `PUT message` `{read: [id]}` | 204; eigene Nachrichten als gelesen merken |
| `DELETE message` `{id}` | 204; eine eigene Nachricht löschen. Fremde und unbekannte bleiben ohne Hinweis unberührt |
| `POST action` | `{action:"take", note}` = „Ich kümmere mich“; `{action:"rain-off-today"}` |
| `GET admin` | nur Admins: `state`, `key`, `last`, `problem`, alle `devices` |
| `GET picture/<id>`, `…/live` | JPEG, Aufnahmezeit in `X-Taken-At`; `live` nur zwei Minuten nach dem Klingeln. Ohne Anmeldung: Die Erweiterung der App, die das Bild lädt, hat keine; die Adresse ist der Schlüssel. |

Der Dienst schaltet nichts im Haus. Türen und Antworten der Klingel steuert die App selbst mit dem Zugang des Menschen.
In der Mitteilung stehen unter `hp` die Angaben für die große Ansicht (`NoteData` in `note.ts`).

## Nachrichten nachlesen

Nachrichten aus dem Haus-Assistenten stehen in `state.json`, damit der Empfänger sie in App und Web wieder lesen kann. Nur er
bekommt sie (`messages` in `GET me`), auch ein anderer Admin nicht. Sie bleiben, bis er sie löscht, höchstens die neuesten 100
(`MAX_MESSAGES`). Kam eine Nachricht auf keinem Gerät an, wird sie wieder entfernt: der Absender liest dann „nicht gesendet“.
Eine Sicherung des Servers enthält gelöschte Nachrichten, bis sie abläuft. Ein älterer Stand des Dienstes kennt sie nicht und
verwirft sie beim nächsten Speichern.

## Schlüssel von Apple

Im bezahlten Entwicklerkonto, als Inhaber oder Admin: Certificates, Identifiers & Profiles → Keys → „+“, einen Namen eintragen,
„Apple Push Notification service (APNs)“ ankreuzen, unter „Configure“ die Umgebung wählen, dann Continue, Confirm, Download.

- Die Datei `.p8` lässt sich nur einmal laden. Sie gehört nur auf den Server.
- Umgebung: direkt vom Mac installierte Apps brauchen „Sandbox“, TestFlight und App Store „Production“.
- Der Dienst braucht dazu die Key ID (steht beim Schlüssel) und die Team ID (steht unter „Membership“), je 10 Zeichen.

## Einrichten auf dem Server

1. Container oder Rechner mit Node ≥ 22, Benutzer `hapulse-push` ohne Login. Netz: Home Assistant, Sentinel,
   `api.push.apple.com` und `api.sandbox.push.apple.com` (Port 443).
2. In Home Assistant einen Benutzer „Mitteilungen“ anlegen (kein Admin, nur lokal) und ein langlebiges Token erzeugen.
3. `/etc/hapulse-push/env` nach `env.example`, Rechte 600, `root:root`. Der Schlüssel von Apple kommt als Datei daneben,
   Rechte 640, `root:hapulse-push`. Beides nie in einen Chat oder ins Repo kopieren.
   Token und Schlüssel trägt `deploy/einrichten.sh` ein (als root aufrufen, nach Schritt 5): Es fragt beides ab, prüft es,
   setzt die Rechte und startet den Dienst. Das Token lässt sich nur erzeugen, solange man in Home Assistant als
   „Mitteilungen“ angemeldet ist (Profil → Sicherheit).
4. `dist/serve.js` nach `/opt/hapulse-push/serve.js`, dazu eine `package.json` mit `{"type":"module"}`.
5. ```bash
   install -m 644 deploy/hapulse-push.service /etc/systemd/system/
   systemctl daemon-reload && systemctl enable --now hapulse-push
   journalctl -u hapulse-push -f
   ```
   Endet der Dienst mit Code 78, stimmt eine Einstellung nicht; er startet dann absichtlich nicht von selbst neu, weil jede
   abgelehnte Anmeldung in Home Assistant zählt.
6. Läuft der Dienst nicht im HAPulse-Container: `PUSH_LISTEN=0.0.0.0` und `PUSH_ALLOWED_PEERS=<Adresse des HAPulse-Containers>`.
   Dort `deploy/proxmox-lxc/hapulse-push.conf.example` mit der echten Adresse nach `/etc/nginx/snippets/hapulse-push.conf`,
   `nginx -t && systemctl reload nginx`. Probe: `curl -s http://127.0.0.1/push/api/me` muss 401 liefern.
7. Nachrichten aus dem Haus-Assistenten: `PUSH_MESSAGE_TO=<Benutzer-ID in Home Assistant>` (Einstellungen → Personen →
   Benutzer, 32 Zeichen) und die Adresse des Assistenten zusätzlich in `PUSH_ALLOWED_PEERS`; beim Assistenten `PUSH_URL`.

## Grenzen

- Fällt der Dienst, das Internet oder Home Assistant aus, kommen keine Mitteilungen. Er ersetzt keinen Rauchmelder mit Sirene.
- Neue Versuche nach einem Ausfall stehen nur im Speicher; ein Neustart in dieser Zeit verliert sie.
- Klingelbilder kommen nur an, wenn das Gerät die Adresse von HAPulse erreicht.
