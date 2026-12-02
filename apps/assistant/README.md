# Haus-Assistent (`apps/assistant`)

Ein Dienst, über den die Familie in HAPulse Fragen zum Haus an Claude stellen kann. Claude liest dabei live aus
Home Assistant (Werte, Verläufe, Logbücher, Automationen). Plan und Entscheidungen: Claude-Doc „Claude-Chat für Papa in
HAPulse“ (im Projekt verlinkt).

**Stand: Etappe 1 von 4.** Nur lesen, nur über die Kommandozeile. Chat-Fenster in HAPulse (Etappe 2) und Änderungen mit
Freigabe-Knopf (Etappe 3) folgen.

Eigenes npm-Paket, **nicht** Teil der Workspaces im Wurzelverzeichnis (die SPA bleibt ohne Backend-Abhängigkeiten).

## Was der Agent darf

| | |
|---|---|
| Eingebaute Werkzeuge (Shell, Dateien, Web, Subagenten) | keine: `tools: []` |
| MCP-Server | nur `ha` (ha-mcp), `strictMcpConfig`, keine Einstellungsdateien (`settingSources: []`). Adresse mit der Endung `/readonly`: ha-mcp bietet dort selbst nur lesende Werkzeuge an |
| Lesende HA-Werkzeuge | `READ_TOOLS` in `src/tools.ts`, ohne Rückfrage erlaubt |
| Schreibende und heikle HA-Werkzeuge | `BLOCKED_TOOLS`: aus dem Kontext entfernt (`disallowedTools`) |
| Alles andere (z. B. ein neues ha-mcp-Werkzeug) | `permissionMode: 'dontAsk'` lehnt ab (`canUseTool`/`decide` nur als Rückfall, falls der Modus je geändert wird) |
| Text der Frage | `verbatimPrompts`: kein `@pfad` (sonst hängt das SDK Dateiinhalte an die Frage, z. B. die env-Datei), keine Slash-Befehle |
| Startprüfung (`checkInit`) | Schlüssel muss aus `ANTHROPIC_API_KEY` kommen (nie ein Abo-Login), Modus `dontAsk`, `ha` verbunden, kein fremdes Werkzeug geladen, sonst Abbruch vor der ersten Antwort |
| Kosten | je Frage `ASSISTANT_MAX_BUDGET_USD`, je Tag `ASSISTANT_DAILY_BUDGET_USD` (Summe aus dem Protokoll plus laufende Fragen). Das SDK stoppt erst, wenn die Grenze überschritten ist: eine Frage kann um einen Schritt darüber gehen. Folgefragen zählen nur ihren Anteil; eine Frage ohne Ergebnis (Abbruch, Fehler) zählt mit ihrem ganzen Budget. |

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
| `src/cli.ts` | Test über die Kommandozeile |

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

Ungeprüft bis zur ersten Probe: ob die Werkzeugnamen hinter `/readonly` zu `READ_TOOLS` passen, die echten Kosten je
Frage.

## Bekannt

`npm audit` meldet `@stablelib/ed25519` (über `@anthropic-ai/sdk` → `standardwebhooks`). Das ist die Prüfung von
Webhook-Signaturen, die dieser Dienst nicht benutzt.
