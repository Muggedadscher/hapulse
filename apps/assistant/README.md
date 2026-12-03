# Haus-Assistent (`apps/assistant`)

Ein Dienst, über den die Familie in HAPulse Fragen zum Haus an Claude stellen kann. Claude liest dabei live aus
Home Assistant (Werte, Verläufe, Logbücher, Automationen). Plan und Entscheidungen: Claude-Doc „Claude-Chat für Papa in
HAPulse“ (im Projekt verlinkt).

**Stand: Etappe 2 von 4.** Nur lesen. Der Dienst hat eine HTTP-Schnittstelle für das Chat-Fenster in HAPulse
(Antwort als Strom); die Seite in HAPulse folgt. Änderungen mit Freigabe-Knopf (Etappe 3) folgen danach.

Eigenes npm-Paket, **nicht** Teil der Workspaces im Wurzelverzeichnis (die SPA bleibt ohne Backend-Abhängigkeiten).

## Was der Agent darf

| | |
|---|---|
| Eingebaute Werkzeuge (Shell, Dateien, Web, Subagenten) | keine: `tools: []` |
| MCP-Server | nur `ha` (ha-mcp), `strictMcpConfig`, keine Einstellungsdateien (`settingSources: []`). Adresse mit der Endung `/readonly`: ha-mcp bietet dort selbst nur lesende Werkzeuge an |
| Lesende HA-Werkzeuge | `READ_TOOLS` in `src/tools.ts`, ohne Rückfrage erlaubt |
| Schreibende und heikle HA-Werkzeuge | `BLOCKED_TOOLS`: aus dem Kontext entfernt (`disallowedTools`) |
| Alles andere (z. B. ein neues ha-mcp-Werkzeug) | `permissionMode: 'dontAsk'` lehnt ab. `decide()` in `tools.ts` ist für Etappe 3 (Freigabe-Knopf) vorbereitet |
| Text der Frage | `verbatimPrompts`: kein `@pfad` (sonst hängt das SDK Dateiinhalte an die Frage, z. B. die env-Datei), keine Slash-Befehle |
| Startprüfung (`checkInit`) | Schlüssel muss aus `ANTHROPIC_API_KEY` kommen (nie ein Abo-Login), Modus `dontAsk`, `ha` verbunden, kein fremdes Werkzeug geladen, sonst Abbruch vor der ersten Antwort |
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
| `GET /assistant/api/status` | `{ user: {name, isAdmin}, model, budget: {spentUsd, dailyUsd}, busy, last? }`; `last` = letzte fertige Frage der Person mit `question`, `at` und den Feldern von `done` |
| `POST /assistant/api/ask` mit JSON `{ question, sessionId? }` | `text/event-stream`: `event: tool` `{name}`, `text` `{text}`, `denied` `{name}`, zuletzt `done` `{ok, subtype, answer, costUsd, turns, sessionId, error?}`; alle 15 s ein Kommentar `: ping` |
| Fehler | JSON `{ error }` mit 400 (Frage fehlt/zu lang), 401 (nicht angemeldet), 403 (fremdes Gespräch, fremde Adresse), 404 (Gespräch älter als gestern), 413, 415, 429 (läuft schon, zu viele Fragen, Anmeldeprüfung pausiert), 503 (Home Assistant nicht erreichbar) |

Bricht der Browser die Verbindung ab (neu laden, Handy im Hintergrund), läuft die Frage weiter: eine abgebrochene
Frage hat keine gemessenen Kosten und zählt mit ihrem ganzen Budget, so ließe sich der Tag mit absichtlich
abgebrochenen Fragen aufbrauchen. Die Antwort steht danach 30 min lang in `status.last` (nur für die fragende Person).
Fehlertexte aus Ausnahmen gehen nicht an den Browser („Interner Fehler.“), nur ins Protokoll.

## Was der Dienst schützt

Das Home-Assistant-Token steht nur im Kopf der MCP-Verbindung; aus der Umgebung des Claude-Prozesses wird es entfernt
(`agentEnv`). Hausnotizen und Inhalte aus Home Assistant gelten im Prompt als Daten, nicht als Anweisungen.

## Aufbau

| Datei | Zweck |
|---|---|
| `src/config.ts` | Einstellungen aus der Umgebung, Umgebung des Claude-Prozesses |
| `src/tools.ts` | erlaubte und gesperrte HA-Werkzeuge, `decide()` |
| `src/prompt.ts` | Systemprompt + Hausnotizen (`*.md`, max. 60 000 Zeichen), Uhrzeit und Fragender je Frage (Systemprompt bleibt cachebar) |
| `src/agent.ts` | `Assistant.ask()`: eine Frage, Ereignisse `text`/`tool`/`denied`/`warning`/`done` |
| `src/log.ts` | Protokoll `<dataDir>/log/<Tag>.jsonl` (Tag in Europe/Berlin), Tagesausgaben |
| `src/haAuth.ts` | Wer fragt: Token gegen Home Assistant prüfen, kurzer Cache |
| `src/server.ts` | HTTP-Schnittstelle (`/assistant/api/status`, `/assistant/api/ask` als Server-Sent Events) |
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
8. Im HAPulse-Container `deploy/proxmox-lxc/hapulse-assistant.conf.example` mit der echten Adresse nach
   `/etc/nginx/snippets/hapulse-assistant.conf`, `nginx -t && systemctl reload nginx`. Probe von dort:
   `curl -s http://127.0.0.1/assistant/api/status` muss 401 liefern.

## Bekannt

`npm audit` meldet `@stablelib/ed25519` (über `@anthropic-ai/sdk` → `standardwebhooks`). Das ist die Prüfung von
Webhook-Signaturen, die dieser Dienst nicht benutzt.
