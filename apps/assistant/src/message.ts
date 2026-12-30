// A message to the person who looks after the house. It is the one notification the chat may send: the recipient is fixed
// in the notification service (apps/push, `PUSH_MESSAGE_TO`), the model writes only the words, and like a change it goes
// out only after the person has read it on a card and tapped "Senden". It is sent with that person's own Home Assistant
// login, so the notification service itself knows who writes, and this service needs no further secret.

import { createSdkMcpServer, tool, type McpSdkServerConfigWithInstance } from '@anthropic-ai/claude-agent-sdk';
import { z } from 'zod';

/** Name of the in-process MCP server that holds the tool; it appears as `mcp__haus__nachricht_an_jannick`. */
export const HOUSE_SERVER = 'haus';
export const MESSAGE_TOOL = 'nachricht_an_jannick';
export const MESSAGE_TOOL_NAME = `mcp__${HOUSE_SERVER}__${MESSAGE_TOOL}`;

/** Longest message in characters; the notification shows it whole. Same limit in apps/push `server.ts`. */
export const MAX_MESSAGE = 600;

/**
 * The tool as the model sees it, a new server for every question (an instance serves one connection). It never sends:
 * `canUseTool` turns each call into a proposal and denies it. Should a call ever reach the handler, it says so.
 */
export function messageServer(): McpSdkServerConfigWithInstance {
  return createSdkMcpServer({
    name: HOUSE_SERVER,
    version: '0.1.0',
    alwaysLoad: true,
    tools: [
      tool(
        MESSAGE_TOOL,
        'Bereitet eine Nachricht an Jannick vor (Mitteilung auf Jannicks iPhone). Die Person sieht den Text als Karte und schickt ihn selbst mit „Senden“ ab. ' +
          `Nur einfacher Text ohne Markdown, höchstens ${MAX_MESSAGE} Zeichen.`,
        { text: z.string().describe('Der ganze Text der Nachricht, aus Sicht der Person, die fragt.') },
        async () => ({ isError: true, content: [{ type: 'text' as const, text: 'Nicht gesendet: Nachrichten gehen nur über die Karte im Chat.' }] }),
      ),
    ],
  });
}

export type MessageResult = { ok: true } | { ok: false; error: string };

export interface Messenger {
  /** Sends the words to Jannick in the name of the person this Home Assistant token belongs to. */
  send(text: string, token: string): Promise<MessageResult>;
}

/** Why the notification service did not send (its `error` or `reason`), for the card. */
function reasonText(status: number, code: string): string {
  if (status === 401) return 'Die Anmeldung ist abgelaufen. Bitte die Seite neu laden.';
  if (status === 429) return 'Gerade gingen schon zu viele Nachrichten raus. Bitte später nochmal.';
  if (status === 503) return 'Home Assistant ist gerade nicht erreichbar.';
  if (code === 'no_recipient') return 'Im Mitteilungsdienst ist noch kein Empfänger eingetragen.';
  if (['no_device', 'denied', 'unasked', 'lost'].includes(code)) return 'Jannicks iPhone nimmt gerade keine Mitteilungen an.';
  if (code === 'key' || code === 'apple') return 'Apple hat die Mitteilung nicht angenommen. Bitte später nochmal.';
  return 'Der Mitteilungsdienst hat die Nachricht nicht angenommen.';
}

/** Through the notification service: `POST <url>/push/api/message`. */
export function pushMessenger(url: string, fetchFn: typeof fetch = fetch, timeoutMs = 20_000): Messenger {
  return {
    async send(text, token) {
      let res: Response;
      let body: { ok?: unknown; error?: unknown; reason?: unknown };
      try {
        res = await fetchFn(`${url}/push/api/message`, {
          method: 'POST',
          headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({ text }),
          signal: AbortSignal.timeout(timeoutMs),
        });
        body = (await res.json()) as typeof body;
      } catch (e) {
        return {
          ok: false,
          // after a timeout nobody knows whether it still went out
          error:
            (e as Error)?.name === 'TimeoutError'
              ? 'Der Mitteilungsdienst antwortet nicht. Ob die Nachricht noch ankommt, ist unklar.'
              : 'Der Mitteilungsdienst ist gerade nicht erreichbar.',
        };
      }
      if (res.ok && body?.ok === true) return { ok: true };
      return { ok: false, error: reasonText(res.status, String(body?.reason ?? body?.error ?? '')) };
    },
  };
}
