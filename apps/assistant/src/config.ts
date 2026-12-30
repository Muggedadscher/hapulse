// Settings of the assistant service, read from the environment (systemd `EnvironmentFile`).
// Secrets (ANTHROPIC_API_KEY, HA_MCP_TOKEN) live only in that file on the server, never in the repository.

export interface Config {
  /** Claude model, e.g. `claude-opus-5-5`. */
  model: string;
  effort: 'low' | 'medium' | 'high' | 'xhigh' | 'max';
  /** URL of the ha-mcp HTTP endpoint the agent reads Home Assistant through (ends in `/readonly`). */
  haMcpUrl: string;
  /**
   * URL of the full ha-mcp endpoint (stage 3). Set: the model may propose changes and the service runs approved ones
   * through it. Unset: read only, as in stage 2.
   */
  haMcpWriteUrl: string | null;
  /** Long-lived access token of the assistant's own Home Assistant user. */
  haMcpToken: string;
  /**
   * Address of the notification service (apps/push), for messages to Jannick. Works only together with `haMcpWriteUrl`;
   * unset: the chat cannot send any.
   */
  pushUrl: string | null;
  /** Folder with house notes (`*.md`) that go into the system prompt. */
  notesDir: string;
  /** Folder for logs and conversation transcripts. */
  dataDir: string;
  /** Cost cap of one conversation in US dollars (client-side estimate of the SDK). */
  maxBudgetUsd: number;
  /** Cost cap of all conversations of one day (Europe/Berlin) in US dollars. */
  dailyBudgetUsd: number;
  /** Maximum number of model turns per question. */
  maxTurns: number;
  timeZone: string;
  /** Home Assistant base URL for the login check (default: origin of HA_MCP_URL). */
  haUrl: string;
  /** Address and port of the HTTP service. */
  listenHost: string;
  port: number;
  /** Only these peers may connect (the nginx of HAPulse); compared with the socket address. */
  allowedPeers: string[];
  /** Longest question in characters. */
  maxQuestionChars: number;
}

const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max'] as const;

function num(env: NodeJS.ProcessEnv, key: string, fallback: number, min: number, max: number): number {
  const raw = env[key];
  if (raw === undefined || raw === '') return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n) || n < min || n > max) throw new Error(`${key} must be a number from ${min} to ${max}`);
  return n;
}

function required(env: NodeJS.ProcessEnv, key: string): string {
  const v = env[key];
  if (!v) throw new Error(`${key} is not set`);
  return v;
}

function writeUrl(raw: string | undefined, readUrl: string): string | null {
  if (!raw) return null;
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new Error('HA_MCP_WRITE_URL is not a URL');
  }
  if (url.pathname.replace(/\/+$/, '').endsWith('/readonly')) throw new Error('HA_MCP_WRITE_URL must be the full endpoint, not /readonly');
  if (raw === readUrl) throw new Error('HA_MCP_WRITE_URL must differ from HA_MCP_URL');
  return raw;
}

/** `http://host:port`, without a path. */
function origin(raw: string | undefined, key: string): string | null {
  if (!raw) return null;
  const url = raw.replace(/\/+$/, '');
  if (!/^https?:\/\/[^/\s]+$/.test(url)) throw new Error(`${key} must look like http://192.0.2.10:8788`);
  return url;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const effort = (env.ASSISTANT_EFFORT || 'medium') as Config['effort'];
  if (!EFFORTS.includes(effort)) throw new Error(`ASSISTANT_EFFORT must be one of ${EFFORTS.join(', ')}`);
  required(env, 'ANTHROPIC_API_KEY');
  const haMcpUrl = required(env, 'HA_MCP_URL');
  let haUrl = env.HA_URL;
  if (!haUrl) {
    try {
      haUrl = new URL(haMcpUrl).origin;
    } catch {
      throw new Error('HA_MCP_URL is not a URL');
    }
  }
  return {
    model: env.ASSISTANT_MODEL || 'claude-opus-5-5',
    effort,
    haMcpUrl,
    haMcpWriteUrl: writeUrl(env.HA_MCP_WRITE_URL, haMcpUrl),
    haMcpToken: required(env, 'HA_MCP_TOKEN'),
    pushUrl: origin(env.PUSH_URL, 'PUSH_URL'),
    notesDir: env.ASSISTANT_NOTES_DIR || '/etc/hapulse-assistant/notes',
    dataDir: env.ASSISTANT_DATA_DIR || '/var/lib/hapulse-assistant',
    maxBudgetUsd: num(env, 'ASSISTANT_MAX_BUDGET_USD', 3, 0.01, 50),
    dailyBudgetUsd: num(env, 'ASSISTANT_DAILY_BUDGET_USD', 10, 0.01, 500),
    maxTurns: num(env, 'ASSISTANT_MAX_TURNS', 40, 1, 200),
    timeZone: env.ASSISTANT_TIME_ZONE || 'Europe/Berlin',
    haUrl: haUrl.replace(/\/+$/, ''),
    listenHost: env.ASSISTANT_LISTEN || '127.0.0.1',
    port: num(env, 'ASSISTANT_PORT', 8787, 1, 65535),
    allowedPeers: (env.ASSISTANT_ALLOWED_PEERS || '127.0.0.1')
      .split(',')
      .map((p) => p.trim())
      .filter(Boolean),
    maxQuestionChars: num(env, 'ASSISTANT_MAX_QUESTION_CHARS', 4000, 100, 20000),
  };
}

/**
 * Environment for the Claude Code process the SDK starts. The SDK replaces the environment entirely, so we pass
 * what it needs and drop the Home Assistant token and the write address: only the MCP connections carry them.
 */
export function agentEnv(cfg: Config, env: NodeJS.ProcessEnv = process.env): Record<string, string | undefined> {
  const out: Record<string, string | undefined> = { ...env };
  delete out.HA_MCP_TOKEN;
  delete out.HA_MCP_WRITE_URL;
  out.CLAUDE_CONFIG_DIR = `${cfg.dataDir}/claude`;
  out.CLAUDE_CODE_DISABLE_AUTO_MEMORY = '1';
  return out;
}
