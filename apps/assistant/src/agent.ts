// One question to Claude, answered with the read-only Home Assistant tools. Wraps the Agent SDK's `query()` and turns
// its messages into a small event stream for the CLI (stage 1) and the chat window (stage 2).

import type { Options, query as sdkQuery, SDKMessage } from '@anthropic-ai/claude-agent-sdk';
import { mkdir } from 'node:fs/promises';
import { join } from 'node:path';
import { agentEnv, type Config } from './config.js';
import { ConversationLog } from './log.js';
import { buildSystemPrompt, loadNotes, questionWithTime } from './prompt.js';
import { BLOCKED_TOOLS, HA_SERVER, READ_TOOLS, allowedTools, decide, disallowedTools, mcpName } from './tools.js';

export type QueryFn = typeof sdkQuery;

export type AgentEvent =
  /** A piece of the answer text, in order. */
  | { type: 'text'; text: string }
  /** The model calls a Home Assistant tool (name without the `mcp__ha__` prefix). */
  | { type: 'tool'; name: string }
  /** A tool call was refused. */
  | { type: 'denied'; name: string }
  /** Something the operator should know, the question still runs. */
  | { type: 'warning'; message: string }
  /** Last event. `ok` false: `error` says why (budget, turns, setup check, exception). */
  | {
      type: 'done';
      ok: boolean;
      subtype: string;
      answer: string;
      costUsd: number;
      turns: number;
      sessionId: string;
      error?: string;
    };

export interface AskInput {
  question: string;
  /** Display name of the Home Assistant user who asks (goes into the prompt and the log). */
  user: string;
  /** Session id of an earlier answer, to continue that conversation. */
  resume?: string;
  signal?: AbortSignal;
}

const HA_PREFIX = `mcp__${HA_SERVER}__`;
const READ_SET = new Set<string>(READ_TOOLS.map(mcpName));
const BLOCKED_SET = new Set<string>(BLOCKED_TOOLS.map(mcpName));

/**
 * Checks the `init` message: the key must come from ANTHROPIC_API_KEY (never a subscription login), the Home Assistant
 * server must be connected, and no tool outside the Home Assistant server may be loaded. Returns an error text or null,
 * plus warnings for Home Assistant tools that are on neither list (a newer ha-mcp).
 */
export function checkInit(msg: { apiKeySource?: string; tools?: string[]; mcp_servers?: { name: string; status: string }[] }): {
  error: string | null;
  warnings: string[];
} {
  if (msg.apiKeySource !== 'ANTHROPIC_API_KEY') {
    return { error: `Schlüsselquelle ist "${msg.apiKeySource ?? 'unbekannt'}", erwartet ANTHROPIC_API_KEY`, warnings: [] };
  }
  const ha = msg.mcp_servers?.find((s) => s.name === HA_SERVER);
  if (!ha || ha.status !== 'connected') {
    return { error: `Home Assistant nicht verbunden (Status ${ha?.status ?? 'fehlt'})`, warnings: [] };
  }
  const tools = msg.tools ?? [];
  const foreign = tools.filter((t) => !t.startsWith(HA_PREFIX));
  if (foreign.length) return { error: `Unerwartete Werkzeuge geladen: ${foreign.join(', ')}`, warnings: [] };
  const exposedBlocked = tools.filter((t) => BLOCKED_SET.has(t));
  if (exposedBlocked.length) return { error: `Gesperrte Werkzeuge im Kontext: ${exposedBlocked.join(', ')}`, warnings: [] };
  const unknown = tools.filter((t) => !READ_SET.has(t));
  return { error: null, warnings: unknown.length ? [`Unbekannte Home-Assistant-Werkzeuge (werden abgelehnt): ${unknown.join(', ')}`] : [] };
}

/** SDK options of one question. Separate so the test can check the security-relevant parts. */
export function buildOptions(cfg: Config, systemPrompt: string, budgetUsd: number, resume: string | undefined, abortController: AbortController): Options {
  return {
    model: cfg.model,
    effort: cfg.effort,
    systemPrompt,
    // no built-in tools at all (no shell, files, web, subagents)
    tools: [],
    mcpServers: {
      [HA_SERVER]: {
        type: 'http',
        url: cfg.haMcpUrl,
        headers: { Authorization: `Bearer ${cfg.haMcpToken}` },
        // all allowed tools in the prompt, nothing deferred behind a tool search we do not offer
        alwaysLoad: true,
        tools: BLOCKED_TOOLS.map((name) => ({ name, permission_policy: 'always_deny' as const })),
      },
    },
    strictMcpConfig: true,
    settingSources: [],
    allowedTools: allowedTools(),
    disallowedTools: disallowedTools(),
    // anything not pre-approved is refused without asking; canUseTool stays as the last check
    permissionMode: 'dontAsk',
    canUseTool: async (toolName, input) => decide(toolName, input),
    includePartialMessages: true,
    maxBudgetUsd: budgetUsd,
    maxTurns: cfg.maxTurns,
    resume,
    persistSession: true,
    cwd: join(cfg.dataDir, 'work'),
    env: agentEnv(cfg),
    abortController,
  };
}

export class Assistant {
  private readonly log: ConversationLog;
  /** Budget of questions that are running right now, so parallel questions cannot overshoot the daily cap. */
  private reserved = 0;
  private systemPrompt: string | null = null;

  constructor(
    private readonly cfg: Config,
    private readonly queryFn: QueryFn,
    private readonly now: () => Date = () => new Date(),
  ) {
    this.log = new ConversationLog(cfg.dataDir, cfg.timeZone);
  }

  /** Reads the house notes once; call `reloadNotes()` after changing them. */
  private async prompt(): Promise<string> {
    if (this.systemPrompt === null) {
      const notes = await loadNotes(this.cfg.notesDir);
      this.systemPrompt = buildSystemPrompt(notes.text);
    }
    return this.systemPrompt;
  }

  reloadNotes(): void {
    this.systemPrompt = null;
  }

  async *ask(input: AskInput): AsyncGenerator<AgentEvent> {
    const started = this.now();
    const spent = await this.log.spentToday(started);
    const left = this.cfg.dailyBudgetUsd - spent - this.reserved;
    const budget = Math.min(this.cfg.maxBudgetUsd, left);
    const tools: string[] = [];
    const denied: string[] = [];
    let answer = '';

    const finish = async (ev: Extract<AgentEvent, { type: 'done' }>): Promise<Extract<AgentEvent, { type: 'done' }>> => {
      await this.log.append(
        {
          ts: started.toISOString(),
          user: input.user,
          question: input.question,
          answer: ev.answer,
          subtype: ev.subtype,
          costUsd: ev.costUsd,
          turns: ev.turns,
          sessionId: ev.sessionId,
          tools,
          denied,
          ...(ev.error ? { error: ev.error } : {}),
        },
        started,
      );
      return ev;
    };

    if (budget < 0.01) {
      yield await finish({
        type: 'done',
        ok: false,
        subtype: 'daily_budget',
        answer: '',
        costUsd: 0,
        turns: 0,
        sessionId: input.resume ?? '',
        error: 'Das Tagesbudget ist aufgebraucht. Morgen geht es wieder.',
      });
      return;
    }

    await mkdir(join(this.cfg.dataDir, 'work'), { recursive: true, mode: 0o700 });
    const abort = new AbortController();
    const onAbort = () => abort.abort();
    input.signal?.addEventListener('abort', onAbort, { once: true });
    this.reserved += budget;
    let result: Extract<AgentEvent, { type: 'done' }> | null = null;
    let sessionId = input.resume ?? '';
    const q = this.queryFn({
      prompt: questionWithTime(input.question, input.user, started, this.cfg.timeZone),
      options: buildOptions(this.cfg, await this.prompt(), budget, input.resume, abort),
    });
    try {
      for await (const msg of q as AsyncIterable<SDKMessage>) {
        if ('session_id' in msg && typeof msg.session_id === 'string' && msg.session_id) sessionId = msg.session_id;
        if (msg.type === 'system' && msg.subtype === 'init') {
          const check = checkInit(msg);
          for (const w of check.warnings) yield { type: 'warning', message: w };
          if (check.error) {
            abort.abort();
            result = { type: 'done', ok: false, subtype: 'setup_check', answer: '', costUsd: 0, turns: 0, sessionId, error: check.error };
            break;
          }
        } else if (msg.type === 'system' && msg.subtype === 'permission_denied') {
          const name = msg.tool_name.replace(HA_PREFIX, '');
          denied.push(name);
          yield { type: 'denied', name };
        } else if (msg.type === 'stream_event' && msg.parent_tool_use_id === null) {
          const ev = msg.event;
          if (ev.type === 'content_block_delta' && ev.delta.type === 'text_delta') {
            answer += ev.delta.text;
            yield { type: 'text', text: ev.delta.text };
          } else if (ev.type === 'content_block_start' && ev.content_block.type === 'text' && answer && !answer.endsWith('\n')) {
            // a new text block after tool calls: keep the parts apart
            answer += '\n\n';
            yield { type: 'text', text: '\n\n' };
          }
        } else if (msg.type === 'assistant') {
          for (const block of msg.message.content) {
            if (block.type === 'tool_use') {
              const name = block.name.replace(HA_PREFIX, '');
              tools.push(name);
              yield { type: 'tool', name };
            }
          }
        } else if (msg.type === 'result') {
          for (const d of msg.permission_denials ?? []) {
            const name = d.tool_name.replace(HA_PREFIX, '');
            if (!denied.includes(name)) denied.push(name);
          }
          const ok = msg.subtype === 'success' && !msg.is_error;
          result = {
            type: 'done',
            ok,
            subtype: msg.subtype,
            answer: msg.subtype === 'success' && msg.result ? msg.result : answer,
            costUsd: msg.total_cost_usd,
            turns: msg.num_turns,
            sessionId: msg.session_id || sessionId,
            ...(ok ? {} : { error: resultError(msg.subtype, 'errors' in msg ? msg.errors : []) }),
          };
          break;
        }
      }
    } catch (e) {
      // after a cap the SDK may throw once more; the result we already have counts
      if (!result) {
        const aborted = abort.signal.aborted;
        result = {
          type: 'done',
          ok: false,
          subtype: aborted ? 'aborted' : 'exception',
          answer,
          costUsd: 0,
          turns: 0,
          sessionId,
          error: aborted ? 'Abgebrochen.' : String((e as Error)?.message ?? e),
        };
      }
    } finally {
      this.reserved -= budget;
      input.signal?.removeEventListener('abort', onAbort);
      try {
        q.close();
      } catch {}
    }
    yield await finish(
      result ?? { type: 'done', ok: false, subtype: 'no_result', answer, costUsd: 0, turns: 0, sessionId, error: 'Keine Antwort erhalten.' },
    );
  }
}

function resultError(subtype: string, errors: string[]): string {
  switch (subtype) {
    case 'error_max_budget_usd':
      return 'Die Kostengrenze für diese Frage ist erreicht. Bitte die Frage enger stellen.';
    case 'error_max_turns':
      return 'Zu viele Schritte für eine Frage. Bitte die Frage enger stellen.';
    default:
      return errors.join('; ') || `Fehler (${subtype}).`;
  }
}
