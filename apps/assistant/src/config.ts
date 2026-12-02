// Settings of the assistant service, read from the environment (systemd `EnvironmentFile`).
// Secrets (ANTHROPIC_API_KEY, HA_MCP_TOKEN) live only in that file on the server, never in the repository.

export interface Config {
  /** Claude model, e.g. `claude-opus-5-5`. */
  model: string;
  effort: 'low' | 'medium' | 'high' | 'xhigh' | 'max';
  /** URL of the ha-mcp HTTP endpoint the agent reads Home Assistant through. */
  haMcpUrl: string;
  /** Long-lived access token of the assistant's own Home Assistant user. */
  haMcpToken: string;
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

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const effort = (env.ASSISTANT_EFFORT || 'medium') as Config['effort'];
  if (!EFFORTS.includes(effort)) throw new Error(`ASSISTANT_EFFORT must be one of ${EFFORTS.join(', ')}`);
  required(env, 'ANTHROPIC_API_KEY');
  return {
    model: env.ASSISTANT_MODEL || 'claude-opus-5-5',
    effort,
    haMcpUrl: required(env, 'HA_MCP_URL'),
    haMcpToken: required(env, 'HA_MCP_TOKEN'),
    notesDir: env.ASSISTANT_NOTES_DIR || '/etc/hapulse-assistant/notes',
    dataDir: env.ASSISTANT_DATA_DIR || '/var/lib/hapulse-assistant',
    maxBudgetUsd: num(env, 'ASSISTANT_MAX_BUDGET_USD', 3, 0.01, 50),
    dailyBudgetUsd: num(env, 'ASSISTANT_DAILY_BUDGET_USD', 10, 0.01, 500),
    maxTurns: num(env, 'ASSISTANT_MAX_TURNS', 40, 1, 200),
    timeZone: env.ASSISTANT_TIME_ZONE || 'Europe/Berlin',
  };
}

/**
 * Environment for the Claude Code process the SDK starts. The SDK replaces the environment entirely, so we pass
 * what it needs and drop the Home Assistant token: only the MCP connection (headers) carries it.
 */
export function agentEnv(cfg: Config, env: NodeJS.ProcessEnv = process.env): Record<string, string | undefined> {
  const out: Record<string, string | undefined> = { ...env };
  delete out.HA_MCP_TOKEN;
  out.CLAUDE_CONFIG_DIR = `${cfg.dataDir}/claude`;
  out.CLAUDE_CODE_DISABLE_AUTO_MEMORY = '1';
  return out;
}
