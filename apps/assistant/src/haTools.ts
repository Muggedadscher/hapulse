// Stage 3: the service's own connection to ha-mcp, used only to run an APPROVED change and to read the state before
// it (the backup). The model never uses this connection; it reaches ha-mcp through the Agent SDK.

import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';

/** Result of one ha-mcp tool call: `data` is the parsed JSON body of the answer. */
export interface ToolOutcome {
  ok: boolean;
  data: unknown;
  /** Error text of ha-mcp (or of the connection) when `ok` is false. */
  error?: string;
}

export interface HaTools {
  call(tool: string, args: Record<string, unknown>): Promise<ToolOutcome>;
}

/** Reads the answer of an MCP tool call: structured content first, else the JSON in the first text block. */
export function parseToolResult(res: { isError?: boolean; structuredContent?: unknown; content?: unknown }): ToolOutcome {
  let data: unknown = res.structuredContent;
  if (data === undefined && Array.isArray(res.content)) {
    const text = res.content.find((c): c is { type: 'text'; text: string } => c?.type === 'text' && typeof c.text === 'string')?.text;
    if (text !== undefined) {
      try {
        data = JSON.parse(text);
      } catch {
        data = text;
      }
    }
  }
  // ha-mcp answers some failures with success: false inside an otherwise normal result
  const failed = res.isError === true || (typeof data === 'object' && data !== null && (data as { success?: unknown }).success === false);
  if (!failed) return { ok: true, data };
  return { ok: false, data, error: errorText(data) };
}

function errorText(data: unknown): string {
  if (typeof data === 'string') return data.slice(0, 500);
  if (typeof data === 'object' && data !== null) {
    const d = data as { error?: unknown; message?: unknown };
    if (typeof d.error === 'string') return d.error.slice(0, 500);
    if (typeof d.error === 'object' && d.error !== null && typeof (d.error as { message?: unknown }).message === 'string') {
      return ((d.error as { message: string }).message).slice(0, 500);
    }
    if (typeof d.message === 'string') return d.message.slice(0, 500);
  }
  return 'Home Assistant hat den Aufruf abgelehnt.';
}

/**
 * Connects per call: changes are rare (a click in the chat), and a fresh session cannot hang on a connection that
 * Home Assistant dropped in between.
 */
export function mcpHaTools(url: string, token: string, timeoutMs = 60_000): HaTools {
  return {
    async call(tool, args) {
      const client = new Client({ name: 'hapulse-assistant', version: '0.1.0' });
      const transport = new StreamableHTTPClientTransport(new URL(url), {
        requestInit: { headers: { Authorization: `Bearer ${token}` } },
      });
      try {
        await client.connect(transport, { timeout: 15_000 });
        const res = await client.callTool({ name: tool, arguments: args }, undefined, { timeout: timeoutMs });
        return parseToolResult(res as Parameters<typeof parseToolResult>[0]);
      } catch (e) {
        // the URL holds the webhook id of ha-mcp (a secret): never in an error text
        const msg = String((e as Error)?.message ?? e)
          .split(url)
          .join('<ha-mcp>')
          .split(new URL(url).pathname)
          .join('<ha-mcp>')
          .split(token)
          .join('<token>');
        return { ok: false, data: null, error: `Verbindung zu Home Assistant: ${msg}`.slice(0, 500) };
      } finally {
        await client.close().catch(() => {});
      }
    },
  };
}
