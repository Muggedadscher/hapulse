# Haus-Assistent (`apps/assistant`)

Ein Dienst, über den die Familie in HAPulse Fragen zum Haus an Claude stellen kann. Claude liest dabei live aus
Home Assistant (Werte, Verläufe, Logbücher, Automationen). Plan und Entscheidungen: Claude-Doc „Claude-Chat für Papa in
HAPulse“ (im Projekt verlinkt).

**Stand: Etappe 3 von 4.** Der Dienst liest; mit `HA_MCP_WRITE_URL` darf Claude außerdem Änderungen **vorschlagen**.
Ausgeführt wird ein Vorschlag erst, wenn die Person, die gefragt hat, ihn freigibt; dann führt der Dienst selbst (nicht
Claude) genau den vorgeschlagenen Aufruf aus, nach einer Sicherung des jetzigen Stands. Löschen gibt es nicht. Die
Freigabe-Karte in HAPulse folgt in einem eigenen Schritt; ohne `HA_MCP_WRITE_URL` bleibt alles wie in Etappe 2.

Eigenes npm-Paket, **nicht** Teil der Workspaces im Wurzelverzeichnis (die SPA bleibt ohne Backend-Abhängigkeiten).

## Was der Agent darf

| | |
|---|---|
| Eingebaute Werkzeuge (Shell, Dateien, Web, Subagenten) | keine: `tools: []` |
| MCP-Server | nur `ha` (ha-mcp), `strictMcpConfig`, keine Einstellungsdateien (`settingSources: []`). Adresse mit der Endung `/readonly`: ha-mcp bietet dort selbst nur lesende Werkzeuge an |
| Lesende HA-Werkzeuge | `READ_TOOLS` in `src/tools.ts`, ohne Rückfrage erlaubt |
| Schreibende und heikle HA-Werkzeuge | `BLOCKED_TOOLS`: aus dem Kontext entfernt (`disallowedTools`) |
| Alles andere (z. B. ein neues ha-mcp-Werkzeug) | nur lesen: `permissionMode: 'dontAsk'` lehnt ab. Mit Schreib-Adresse: `permissionMode: 'default'`, jeder Aufruf außerhalb der Erlaubt-Liste landet in `canUseTool` (`src/agent.ts`) und wird abgelehnt, außer er ist einer der vier ändernden Aufrufe unten |
| Ändern (Etappe 3, nur mit `HA_MCP_WRITE_URL`) | zweiter MCP-Server `haw` (volle ha-mcp-Adresse), davon nur `ha_call_service`, `ha_config_set_automation`, `ha_config_set_script`, `ha_config_set_helper` im Kontext, nie auf der Erlaubt-Liste. Jeder Aufruf wird in `canUseTool` zum Vorschlag und dort **abgelehnt**: Claude führt nie selbst etwas aus. Siehe „Änderungen“ |
| Text der Frage | `verbatimPrompts`: kein `@pfad` (sonst hängt das SDK Dateiinhalte an die Frage, z. B. die env-Datei), keine Slash-Befehle |
| Startprüfung (`checkInit`) | Schlüssel muss aus `ANTHROPIC_API_KEY` kommen (nie ein Abo-Login), Modus `dontAsk` (mit Schreib-Adresse `default`), `ha` verbunden, kein fremdes und kein gesperrtes Werkzeug geladen (auch keins von `haw` außer den vieren), sonst Abbruch vor der ersten Antwort |
| Kosten | je Frage `ASSISTANT_MAX_BUDGET_USD`, je Tag `ASSISTANT_DAILY_BUDGET_USD` (Summe aus dem Protokoll plus laufende Fragen). Das SDK stoppt erst, wenn die Grenze überschritten ist: eine Frage kann um einen Schritt darüber gehen. Folgefragen zählen nur ihren Anteil; eine Frage ohne Ergebnis (Abbruch, Fehler) zählt mit ihrem ganzen Budget. |

## Wer fragen darf

Jede Person, die in HAPulse bei Home Assistant angemeldet ist. HAPulse schickt mit jeder Anfrage das Zugriffstoken
dieser Anmeldung (`Authorization: Bearer …`); der Dienst fragt Home Assistant über dessen WebSocket
(`auth`, `auth/current_user`), wer das ist (`src/haAuth.ts`). Angenommene Tokens merkt er sich 60 s, nur als
SHA-256-Wert. Jedes abgelehnte Token zählt in Home Assistant als fehlgeschlagene Anmeldung der Adresse des Assistenten. Sperren
tut HA sie erst, wenn in `configuration.yaml` unter `http:` ein `login_attempts_threshold` gesetzt ist (Standard −1 =
nie; eine erfolgreiche Anmeldung setzt den Zähler zurück). Wer die Schwelle einschaltet, sperrt bei Fehlversuchen von
außen den Assistenten für die ganze Familie. Deshalb: Tokens, die keine JWT sind, gehen gar nicht
erst an HA, abgelehnte merkt sich der Dienst 10 min, und nach 5 Ablehnungen in einer Minute prüft er bis zum Ende der
Minute keine neuen (429). Ein Gespräch fortsetzen darf nur, wer es begonnen hat (Benutzer-ID im Protokoll). Je Person
läuft eine Frage zur Zeit, insgesamt höchstens vier.

Zusätzlich nimmt der Dienst nur Verbindungen von den Adressen in `ASSISTANT_ALLOWED_PEERS` an (das nginx von HAPulse).
Das Token geht nie in den Claude-Prozess, ins Protokoll oder ins Journal.

| Anfrage | Antwort |
|---|---|
| `GET /assistant/api/status` | `{ user: {name, isAdmin}, model, budget: {spentUsd, dailyUsd}, busy, writes, proposals, last? }`; `last` = letzte fertige Frage der Person mit `question`, `at` und den Feldern von `done`; `writes` = Vorschläge eingeschaltet; `proposals` = offene und in den letzten 30 min entschiedene Vorschläge der Person |
| `POST /assistant/api/ask` mit JSON `{ question, sessionId? }` | `text/event-stream`: `event: tool` `{name}`, `text` `{text}`, `denied` `{name}`, `proposal` `{proposal}`, zuletzt `done` `{ok, subtype, answer, costUsd, turns, sessionId, error?, proposals?}`; alle 15 s ein Kommentar `: ping` |
| `POST /assistant/api/change` mit JSON `{ id, decision: "approve" \| "reject" }` | `{ proposal }` mit dem neuen `status` (`done`, `failed` mit `error`, `rejected`). Freigeben wartet, bis Home Assistant geantwortet hat (sonst unter einer Sekunde; Zeitgrenze 15 s Verbindung plus 60 s je Aufruf). Reißt die Verbindung vorher ab, läuft die Ausführung weiter, das Ergebnis steht danach in `status.proposals` |
| Vorschlag (`proposal`) | `{ id, title, kind, tool, call, before, status, expiresAt, error? }`: `call` = der Aufruf, wie er laufen würde (ohne Steuer-Angaben von ha-mcp), `before` = Stand beim Vorschlag; `status` `pending`, `running`, `done`, `failed`, `rejected`, `expired` |
| Fehler | JSON `{ error }` mit 400 (Frage fehlt/zu lang, ungültiger Vorschlag), 401 (nicht angemeldet), 403 (fremdes Gespräch, fremde Adresse), 404 (Gespräch älter als gestern; Vorschlag fehlt oder gehört jemand anderem; Änderungen nicht eingerichtet), 409 (schon entschieden), 410 (Vorschlag abgelaufen), 413, 415, 429 (läuft schon, zu viele Fragen, Anmeldeprüfung pausiert), 503 (Home Assistant nicht erreichbar) |

Bricht der Browser die Verbindung ab (neu laden, Handy im Hintergrund), läuft die Frage weiter: eine abgebrochene
Frage hat keine gemessenen Kosten und zählt mit ihrem ganzen Budget, so ließe sich der Tag mit absichtlich
abgebrochenen Fragen aufbrauchen. Die Antwort steht danach 30 min lang in `status.last` (nur für die fragende Person).
Fehlertexte aus Ausnahmen gehen nicht an den Browser („Interner Fehler.“), nur ins Protokoll.

## Änderungen (Etappe 3)

Ablauf: Claude ruft eines der vier ändernden Werkzeuge auf → `canUseTool` prüft den Aufruf (`src/changes.ts`), liest
den jetzigen Stand (`src/proposals.ts`) und legt ihn als Vorschlag ab → Claude bekommt „nicht ausgeführt, liegt zur
Freigabe vor“ und erklärt ihn → die Person tippt „Freigeben“ oder „Verwerfen“ → beim Freigeben liest der Dienst den
Stand erneut, schreibt die Sicherung und führt genau den gespeicherten Aufruf über seine eigene ha-mcp-Verbindung aus
(`src/haTools.ts`) → das Ergebnis erfährt Claude zu Beginn der nächsten Frage im selben Gespräch.

| Regel | |
|---|---|
| Wer freigibt | nur die Person, die gefragt hat (Home-Assistant-Benutzer-ID); jeder Vorschlag einmal |
| Gültig | 30 min; höchstens 3 Vorschläge je Frage, 5 offene je Person (auch bei gleichzeitigen Aufrufen); Vorschläge leben im Speicher des Dienstes (ein Neustart verwirft offene) |
| Schalten (`ha_call_service`) | nur die Dienste in `SERVICES` (Licht, Schalter, Lüfter, Klima, Rollläden, Luftbefeuchter, Warmwasser, Medien, Helfer, Zähler, Timer, Szene an, Skript an/aus, Automation an/aus/auslösen); jedes Ziel als `entity_id` derselben Domäne, keine Ziele in `data`, keine Vorlagen, höchstens 20 Ziele |
| Gesperrt | Schlösser, Alarmanlage, Tasten (`button`), Garagentore und Tore (`cover` mit `device_class` `garage`/`gate`, am Live-Zustand geprüft), System (`homeassistant`, `hassio`, Updates, Backups, Recorder, Logger), `shell_command`/`rest_command`/`python_script`/`pyscript`, MQTT, ZHA, Z-Wave, Löschen jeder Art, WebSocket-Befehle, `python_transform`, Blueprint lösen, mehrstufige Helfer-Einrichtungen |
| Was Claude schreibt | Automationen und Skripte aus dem Chat sind eine Erlaubt-Liste (`scanConfig` im Modus `strict`): als Aktionen nur die Dienste aus `SERVICES`, jede mit festen `entity_id` derselben Domäne (keine Bereiche, Geräte, Labels, Vorlagen oder `all` als Ziel, keine Großschreibung oder Vorlage im Aktionsnamen), dazu Skripte, Szenen und Automationen per `entity_id`. Keine Geräte-Aktionen, Blueprints, Ereignisse, `*_template`-Schlüssel, Benachrichtigungen. Eine bestehende Automation mit so etwas kann der Chat nicht ändern |
| Auf Umwegen | Was eine Änderung in Gang setzt, wird vor dem Vorschlag und vor der Ausführung verfolgt (`reach` in `proposals.ts`, bis 3 Ebenen): gestartete Skripte, eingeschaltete oder ausgelöste Automationen, Szenen, Skripte und Automationen, die eine neue Konfiguration aufruft, und Automationen, die einen geschalteten Schalter oder Helfer erwähnen (`TRIGGER_DOMAINS`, ha-mcp-Suche). Deren gespeicherte Konfiguration darf alles Übliche enthalten (`reach`), nur nichts, was Schlösser, Alarm, Garagentore oder Tore (auch in Rollladen-Gruppen) bewegt, keine System-, Shell- oder Assist-Aufrufe und keine Ziele von Rollläden, Schaltern, Helfern, Skripten, Szenen und Automationen, die sich nicht nachvollziehen lassen (Bereich, Gerät, Label, `data_template`, `data` als Vorlage). Ob ein Eintrag eine Aktion ist, entscheidet wie in Home Assistant der Ort (unter `triggers`, `conditions`, `if`, `while`, `until`, `wait_for_trigger` steht keine). Was sich nicht lesen oder nicht vollständig suchen lässt, wird abgelehnt. Bei Blueprint-Automationen zählen die Entitäten aus den Eingaben und den Verweisen von Home Assistant; was ein Blueprint über Geräte-IDs schaltet, sieht der Dienst nicht. Ereignisse (`event:`) in gespeicherten Automationen werden nicht verfolgt. Automationen, die über einen Geräte-Auslöser (Geräte-ID statt `entity_id`) auf einen Schalter reagieren, findet die Suche nach der `entity_id` nicht. Dafür steht der Aufruf auf der Karte |
| Automation/Skript ändern | nur mit ganzer Konfiguration; hat sie sich seit dem Vorschlag geändert (`config_hash`) oder gibt es eine als neu vorgeschlagene inzwischen, wird nicht ausgeführt. Als neu gilt nur, was ha-mcp ausdrücklich nicht findet; jeder andere Lesefehler lehnt ab |
| Sicherung | vor jeder Ausführung `<dataDir>/changes/<Tag>/<id>.json` (Aufruf + Stand davor, Rechte 600); scheitert sie, wird nichts ausgeführt. Zurück geht es von Hand oder per neuer Frage mit dem Inhalt der Sicherung |
| Protokoll | `<dataDir>/changes/log.jsonl`: Vorschlag (mit Aufruf), Freigabe, Ergebnis, Verwerfen, Ablauf; im Frage-Protokoll `proposals` mit `id` und Titel |

### Nachricht an Jannick

Die einzige Mitteilung, die der Chat verschicken darf (nur mit `HA_MCP_WRITE_URL` und `PUSH_URL`). Claude sieht dafür das
Werkzeug `mcp__haus__nachricht_an_jannick` (`src/message.ts`, ein MCP-Server im Dienst selbst) mit nur einem Feld, dem Text.
Es sendet nie: Wie bei einer Änderung macht `canUseTool` daraus einen Vorschlag (`kind: "message"`, der Text in
`call.text`), die Person liest ihn auf der Karte und tippt „Senden“. Erst dann ruft der Dienst
`POST <PUSH_URL>/push/api/message` auf, mit der Anmeldung der Person, die getippt hat. Den Empfänger legt nur der
Mitteilungsdienst fest (`PUSH_MESSAGE_TO`, `apps/push/README.md`), weder Claude noch die Person kann ihn ändern. Höchstens
600 Zeichen; alle anderen Benachrichtigungen bleiben gesperrt.

## Was der Dienst schützt

Das Home-Assistant-Token steht nur im Kopf der MCP-Verbindungen; aus der Umgebung des Claude-Prozesses werden es und
die Schreib-Adresse entfernt (`agentEnv`). Die Schreib-Adresse enthält die Webhook-ID von ha-mcp: Fehlertexte der
eigenen Verbindung ersetzen sie und das Token, bevor sie irgendwohin gehen. Hausnotizen und Inhalte aus Home Assistant gelten im Prompt als Daten, nicht als Anweisungen.

## Aufbau

| Datei | Zweck |
|---|---|
| `src/config.ts` | Einstellungen aus der Umgebung, Umgebung des Claude-Prozesses |
| `src/tools.ts` | erlaubte und gesperrte HA-Werkzeuge, `decide()`, Sperrliste des Schreib-Servers |
| `src/changes.ts` | Etappe 3: welche Änderungen ein Vorschlag sein darf (`checkChange`), Titel der Karte |
| `src/proposals.ts` | Etappe 3: `ChangeDesk` = Vorschläge, Freigabe, Sicherung, Protokoll, Meldungen an das Gespräch |
| `src/message.ts` | das Werkzeug für die Nachricht an Jannick und das Senden über den Mitteilungsdienst |
| `src/haTools.ts` | Etappe 3: eigene ha-mcp-Verbindung des Dienstes (nur zum Ausführen freigegebener Änderungen und zum Lesen davor) |
| `src/prompt.ts` | Systemprompt + Hausnotizen (`*.md`, max. 60 000 Zeichen), Uhrzeit und Fragender je Frage (Systemprompt bleibt cachebar) |
| `src/agent.ts` | `Assistant.ask()`: eine Frage, Ereignisse `text`/`tool`/`denied`/`proposal`/`warning`/`done`; `canUseTool` macht Vorschläge |
| `src/log.ts` | Protokoll `<dataDir>/log/<Tag>.jsonl` (Tag in Europe/Berlin), Tagesausgaben |
| `src/haAuth.ts` | Wer fragt: Token gegen Home Assistant prüfen, kurzer Cache |
| `src/server.ts` | HTTP-Schnittstelle (`/assistant/api/status`, `/assistant/api/ask` als Server-Sent Events, `/assistant/api/change`) |
| `src/serve.ts` | Dienst (systemd): `SIGTERM` beendet sauber, `SIGHUP` liest die Hausnotizen neu |
| `src/cli.ts` | Test über die Kommandozeile |
| `deploy/hapulse-assistant.service` | systemd-Unit |

## Bauen und testen

```bash
cd apps/assistant
npm ci
npm run typecheck
npm test
npm run build
```

Die CI (`.github/workflows/ci.yml`, Job `assistant`) macht dasselbe, Tests in Europe/Berlin und UTC.

## Einrichten auf dem Server

1. Eigener Container (Debian, Node ≥ 22), Benutzer `assistant` ohne Login. Netz: nur die Anthropic-API und Home Assistant.
2. In Home Assistant einen eigenen Benutzer „Assistent“ anlegen (Administrator, nur lokal) und für ihn ein langlebiges
   Token erzeugen. ha-mcp nimmt im Webhook-Modus „ha_auth“ nur Tokens aktiver Admins an; was der Agent darf, regeln die
   Endung `/readonly` und `src/tools.ts`, nicht die Rechte des Benutzers.
3. `/etc/hapulse-assistant/env` nach `env.example` anlegen, Rechte 600, `root:root`: der Benutzer `assistant` liest
   sie nicht selbst, systemd reicht die Werte als Umgebung durch. Den API-Schlüssel nie in einen Chat oder ins Repo
   kopieren.
4. Hausnotizen als `*.md` nach `/etc/hapulse-assistant/notes/`.
5. Code nach `/opt/hapulse-assistant`, dort `npm ci && npm run build`.
6. Probe:
   ```bash
   systemd-run --quiet --pty --wait --uid=assistant --gid=assistant -p EnvironmentFile=/etc/hapulse-assistant/env \
     --working-directory=/opt/hapulse-assistant /usr/bin/node dist/cli.js --user Jannick "Wie voll ist der Akku?"
   ```
   Folgefrage im selben Gespräch: `--resume <Sitzung>` aus der letzten Zeile.
7. Dienst: in der env-Datei `ASSISTANT_LISTEN=0.0.0.0` und `ASSISTANT_ALLOWED_PEERS=<Adresse des HAPulse-Containers>`
   setzen, dann
   ```bash
   install -m 644 deploy/hapulse-assistant.service /etc/systemd/system/
   systemctl daemon-reload && systemctl enable --now hapulse-assistant
   journalctl -u hapulse-assistant -f
   ```
   Nach geänderten Hausnotizen: `systemctl reload hapulse-assistant`.
   Änderungen mit Freigabe einschalten: `HA_MCP_WRITE_URL` = dieselbe ha-mcp-Adresse ohne `/readonly` in die env-Datei,
   `systemctl restart hapulse-assistant`; im Journal steht dann `changes with approval`.
   Nachricht an Jannick: dazu `PUSH_URL` = Adresse des Mitteilungsdienstes, dort `PUSH_MESSAGE_TO` und die Adresse des
   Assistenten in `PUSH_ALLOWED_PEERS` (`apps/push/README.md`).
8. Im HAPulse-Container `deploy/proxmox-lxc/hapulse-assistant.conf.example` mit der echten Adresse nach
   `/etc/nginx/snippets/hapulse-assistant.conf`, `nginx -t && systemctl reload nginx`. Probe von dort:
   `curl -s http://127.0.0.1/assistant/api/status` muss 401 liefern.

## Bekannt

`npm audit` meldet `@stablelib/ed25519` (über `@anthropic-ai/sdk` → `standardwebhooks`). Das ist die Prüfung von
Webhook-Signaturen, die dieser Dienst nicht benutzt.
