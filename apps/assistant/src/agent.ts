// One question to Claude, answered with the Home Assistant tools. Wraps the Agent SDK's `query()` and turns its messages
// into a small event stream for the CLI (stage 1) and the chat window (stage 2). With a write address (stage 3) the model
// also sees four changing tools; every call to one of them stops in `canUseTool` and becomes a proposal (proposals.ts).

import type { CanUseTool, Options, PermissionResult, query as sdkQuery, SDKMessage } from '@anthropic-ai/claude-agent-sdk';
import { mkdir } from 'node:fs/promises';
import { join } from 'node:path';
import { agentEnv, type Config } from './config.js';
import { WRITE_TOOLS, isWriteTool } from './changes.js';
import { ConversationLog } from './log.js';
import { HOUSE_SERVER, MESSAGE_TOOL_NAME, messageServer } from './message.js';
import { buildSystemPrompt, loadNotes, questionWithTime, withNews } from './prompt.js';
import { viewOf, type ChangeDesk, type ProposalView } from './proposals.js';
import { BLOCKED_TOOLS, HA_SERVER, READ_TOOLS, WRITE_SERVER, allowedTools, disallowedTools, mcpName, writeServerDisallowed } from './tools.js';

export type QueryFn = typeof sdkQuery;

export type AgentEvent =
  /** A piece of text, in order. Text before a tool call is a work note; the UI may drop it when `tool` follows. */
  | { type: 'text'; text: string }
  /** The model calls a Home Assistant tool (name without the `mcp__ha__` prefix). */
  | { type: 'tool'; name: string }
  /** A tool call was refused. */
  | { type: 'denied'; name: string }
  /** The model proposed a change; it waits for the person's approval. */
  | { type: 'proposal'; proposal: ProposalView }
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
      /** Proposals made during this question. */
      proposals?: ProposalView[];
    };

export interface AskInput {
  question: string;
  /** Display name of the Home Assistant user who asks (goes into the prompt and the log). */
  user: string;
  /** Home Assistant user id (log; owner of the conversation). */
  userId?: string;
  /** Session id of an earlier answer, to continue that conversation. */
  resume?: string;
  signal?: AbortSignal;
}

const HA_PREFIX = `mcp__${HA_SERVER}__`;
const WRITE_PREFIX = `mcp__${WRITE_SERVER}__`;
const READ_SET = new Set<string>(READ_TOOLS.map(mcpName));
const BLOCKED_SET = new Set<string>(BLOCKED_TOOLS.map(mcpName));
const WRITE_SET = new Set<string>(WRITE_TOOLS.map((t) => `${WRITE_PREFIX}${t}`));
const WRITE_BLOCKED_SET = new Set<string>(writeServerDisallowed());

/** Tool name without the server prefix, for events and the log. */
const bare = (name: string): string => name.replace(/^mcp__(?:haw?|haus)__/, '');

/** Most proposals one question may make. */
export const MAX_PROPOSALS_PER_QUESTION = 3;

/**
 * Checks the `init` message: the key must come from ANTHROPIC_API_KEY (never a subscription login), the Home Assistant
 * server must be connected, and no tool outside the Home Assistant servers may be loaded. With `writes`, the permission
 * mode is `default` (calls outside the allow-list go to `canUseTool`) and of the write server only the four changing
 * tools may be in the context; with `messages` also the one tool for a message to Jannick. Returns an error text or null, plus warnings (unknown tools, write server missing).
 */
export function checkInit(
  msg: {
  apiKeySource?: string;
  permissionMode?: string;
  tools?: string[];
    mcp_servers?: { name: string; status: string }[];
  },
  writes = false,
  messages = false,
): {
  error: string | null;
  warnings: string[];
} {
  if (msg.apiKeySource !== 'ANTHROPIC_API_KEY') {
    return { error: `Schlüsselquelle ist "${msg.apiKeySource ?? 'unbekannt'}", erwartet ANTHROPIC_API_KEY`, warnings: [] };
  }
  const mode = writes ? 'default' : 'dontAsk';
  if (msg.permissionMode !== mode) {
    return { error: `Rechte-Modus ist "${msg.permissionMode ?? 'unbekannt'}", erwartet ${mode}`, warnings: [] };
  }
  const ha = msg.mcp_servers?.find((s) => s.name === HA_SERVER);
  if (!ha || ha.status !== 'connected') {
    const why = ha?.status === 'pending' ? 'verbindet noch, bitte gleich nochmal fragen' : `Status ${ha?.status ?? 'fehlt'}`;
    return { error: `Home Assistant nicht verbunden (${why})`, warnings: [] };
  }
  const warnings: string[] = [];
  if (writes) {
    const haw = msg.mcp_servers?.find((s) => s.name === WRITE_SERVER);
    if (!haw || haw.status !== 'connected') warnings.push(`Schreib-Server nicht verbunden (${haw?.status ?? 'fehlt'}): keine Vorschläge möglich`);
  }
  const tools = msg.tools ?? [];
  const foreign = tools.filter((t) => !t.startsWith(HA_PREFIX) && !(writes && t.startsWith(WRITE_PREFIX)) && !(messages && t === MESSAGE_TOOL_NAME));
  if (foreign.length) return { error: `Unerwartete Werkzeuge geladen: ${foreign.join(', ')}`, warnings: [] };
  const exposedBlocked = tools.filter((t) => BLOCKED_SET.has(t) || WRITE_BLOCKED_SET.has(t));
  if (exposedBlocked.length) return { error: `Gesperrte Werkzeuge im Kontext: ${exposedBlocked.join(', ')}`, warnings: [] };
  const unknown = tools.filter((t) => !READ_SET.has(t) && !WRITE_SET.has(t) && t !== MESSAGE_TOOL_NAME);
  if (messages && !tools.includes(MESSAGE_TOOL_NAME)) warnings.push('Werkzeug für Nachrichten an Jannick nicht geladen');
  if (unknown.length) warnings.push(`Unbekannte Home-Assistant-Werkzeuge (werden abgelehnt): ${unknown.join(', ')}`);
  return { error: null, warnings };
}

/**
 * SDK options of one question. Separate so the test can check the security-relevant parts. With `canUseTool` (and a
 * write address) the write server joins with only its four changing tools, and every call to them goes to it.
 */
export function buildOptions(
  cfg: Config,
  systemPrompt: string,
  budgetUsd: number,
  resume: string | undefined,
  abortController: AbortController,
  canUseTool?: CanUseTool,
  messages = false,
): Options {
  const writes = Boolean(canUseTool && cfg.haMcpWriteUrl);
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
      },
      ...(writes
        ? {
            [WRITE_SERVER]: {
              type: 'http' as const,
              url: cfg.haMcpWriteUrl!,
              headers: { Authorization: `Bearer ${cfg.haMcpToken}` },
              alwaysLoad: true,
            },
          }
        : {}),
      ...(writes && messages ? { [HOUSE_SERVER]: messageServer() } : {}),
    },
    strictMcpConfig: true,
    settingSources: [],
    // only reads run without asking; nothing of the write server is ever on the allow-list
    allowedTools: allowedTools(),
    disallowedTools: writes ? [...disallowedTools(), ...writeServerDisallowed()] : disallowedTools(),
    // read only: anything not on the allow-list is refused without asking. With writes: it goes to `canUseTool`,
    // which turns a changing call into a proposal and refuses everything else. checkInit insists on the mode.
    permissionMode: writes ? 'default' : 'dontAsk',
    ...(writes ? { canUseTool } : {}),
    // the question is family text: no `@path` file mentions, no slash commands
    verbatimPrompts: true,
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
    /** Stage 3: proposals and approvals. Without it (or without a write address) the assistant only reads. */
    private readonly desk: ChangeDesk | null = null,
  ) {
    this.log = new ConversationLog(cfg.dataDir, cfg.timeZone);
  }

  /** Whether this assistant may propose changes. */
  get writes(): boolean {
    return this.desk !== null && this.cfg.haMcpWriteUrl !== null;
  }

  /** Whether it may prepare messages to Jannick (only together with proposals). */
  get messages(): boolean {
    return this.writes && this.desk!.messenger !== null;
  }

  /** Reads the house notes once; call `reloadNotes()` after changing them. */
  private async prompt(): Promise<string> {
    if (this.systemPrompt === null) {
      const notes = await loadNotes(this.cfg.notesDir);
      this.systemPrompt = buildSystemPrompt(notes.text, this.writes, this.messages);
    }
    return this.systemPrompt;
  }

  reloadNotes(): void {
    this.systemPrompt = null;
  }

  /** Owner of a conversation, null if unknown (older than yesterday or never logged). */
  sessionOwner(sessionId: string): Promise<string | null> {
    return this.log.sessionOwner(sessionId, this.now());
  }

  /** Spent today and the daily cap, for the status line of the chat. */
  async budget(): Promise<{ spentUsd: number; dailyUsd: number }> {
    return { spentUsd: await this.log.spentToday(this.now()), dailyUsd: this.cfg.dailyBudgetUsd };
  }

  async *ask(input: AskInput): AsyncGenerator<AgentEvent> {
    const started = this.now();
    const spent = await this.log.spentToday(started);
    // compute and reserve in one synchronous step, so parallel questions see each other's reservation
    const left = this.cfg.dailyBudgetUsd - spent - this.reserved;
    const budget = Math.min(this.cfg.maxBudgetUsd, left);
    const tools: string[] = [];
    const denied: string[] = [];
    const deny = (name: string) => {
      if (!denied.includes(name)) denied.push(name);
    };
    let answer = '';
    /** Text since the last tool call: the actual answer, without the model's work notes in between. */
    let finalText = '';
    /** Events from `canUseTool`, handed out between the SDK's messages. */
    const queued: AgentEvent[] = [];
    const proposals: ProposalView[] = [];
    /** Tool calls that became proposals: their "denial" is not a refusal. */
    const proposalCalls = new Set<string>();
    let proposalSlots = 0;

    const finish = async (ev: Done, sessionTotalUsd: number, costEstimated = false): Promise<Done> => {
      await this.log.append(
        {
          ts: started.toISOString(),
          user: input.user,
          ...(input.userId ? { userId: input.userId } : {}),
          question: input.question,
          answer: ev.answer,
          subtype: ev.subtype,
          costUsd: ev.costUsd,
          sessionTotalUsd,
          ...(costEstimated ? { costEstimated } : {}),
          turns: ev.turns,
          sessionId: ev.sessionId,
          tools,
          denied,
          ...(proposals.length ? { proposals: proposals.map((p) => ({ id: p.id, title: p.title })) } : {}),
          ...(ev.error ? { error: ev.error } : {}),
        },
        started,
      );
      return proposals.length ? { ...ev, proposals } : ev;
    };

    if (budget < 0.01) {
      yield await finish(
        {
          type: 'done',
          ok: false,
          subtype: 'daily_budget',
          answer: '',
          costUsd: 0,
          turns: 0,
          sessionId: input.resume ?? '',
          error: 'Das Tagesbudget ist aufgebraucht. Morgen geht es wieder.',
        },
        0,
      );
      return;
    }

    this.reserved += budget;
    const abort = new AbortController();
    const onAbort = () => abort.abort();
    input.signal?.addEventListener('abort', onAbort, { once: true });
    let result: Done | null = null;
    let sessionTotal = 0;
    let costEstimated = false;
    let sessionId = input.resume ?? '';
    let q: ReturnType<QueryFn> | null = null;
    const desk = this.writes ? this.desk : null;
    const canUseTool: CanUseTool | undefined = desk
      ? async (toolName, toolInput, opts): Promise<PermissionResult> => {
          const name = bare(toolName);
          const refuse = (message: string): PermissionResult => {
            if (!denied.includes(name)) queued.push({ type: 'denied', name });
            deny(name);
            return { behavior: 'deny', message };
          };
          const message = this.messages && toolName === MESSAGE_TOOL_NAME;
          if (!message && (!toolName.startsWith(WRITE_PREFIX) || !isWriteTool(name))) {
            return refuse('Dieses Werkzeug ist für den Familien-Chat nicht freigegeben.');
          }
          if (!input.userId) return refuse('Änderungen gibt es nur im Chat von HAPulse, nicht hier.');
          // counted before the check, so parallel calls of one answer cannot pass the limit together
          if (proposalSlots >= MAX_PROPOSALS_PER_QUESTION) {
            return refuse(`Höchstens ${MAX_PROPOSALS_PER_QUESTION} Vorschläge je Frage. Warte auf die Freigabe.`);
          }
          proposalSlots++;
          let r: Awaited<ReturnType<ChangeDesk['propose']>>;
          try {
            r = await desk.propose({ tool: name, input: toolInput, userId: input.userId, user: input.user, sessionId });
          } catch (e) {
            proposalSlots--;
            throw e;
          }
          if (!r.ok) proposalSlots--;
          if (!r.ok) return refuse(`Vorschlag abgelehnt: ${r.reason}`);
          const view = viewOf(r.proposal);
          proposals.push(view);
          proposalCalls.add(opts.toolUseID);
          queued.push({ type: 'proposal', proposal: view });
          if (message) {
            return {
              behavior: 'deny',
              message:
                'Noch nicht gesendet: Der Text liegt jetzt als Karte vor der Person. Rufe das Werkzeug nicht erneut auf. ' +
                'Wiederhole den Text nicht, sondern sag in einem Satz, dass man ihn unten mit „Senden“ abschicken kann.',
            };
          }
          return {
            behavior: 'deny',
            message:
              `Nicht ausgeführt: Der Aufruf liegt jetzt als Vorschlag „${view.title}“ der Person zur Freigabe vor. ` +
              'Rufe ihn nicht erneut auf. Erkläre in ein bis zwei Sätzen, was er bewirkt, und dass man unten auf ' +
              '„Freigeben“ tippen kann. Noch ist nichts geändert.',
          };
        }
      : undefined;
    try {
      // what this conversation had cost before, so a follow-up logs only its own share
      const before = input.resume ? await this.log.lastSessionTotal(input.resume, started) : 0;
      await mkdir(join(this.cfg.dataDir, 'work'), { recursive: true, mode: 0o700 });
      const news = desk && input.resume ? desk.takeNews(input.resume) : [];
      q = this.queryFn({
        prompt: questionWithTime(withNews(input.question, news), input.user, started, this.cfg.timeZone),
        options: buildOptions(this.cfg, await this.prompt(), budget, input.resume, abort, canUseTool, this.messages),
      });
      for await (const msg of q as AsyncIterable<SDKMessage>) {
        while (queued.length) yield queued.shift()!;
        if ('session_id' in msg && typeof msg.session_id === 'string' && msg.session_id) sessionId = msg.session_id;
        if (msg.type === 'system' && msg.subtype === 'init') {
          const check = checkInit(msg, desk !== null, this.messages);
          for (const w of check.warnings) yield { type: 'warning', message: w };
          if (check.error) {
            abort.abort();
            result = { type: 'done', ok: false, subtype: 'setup_check', answer: '', costUsd: 0, turns: 0, sessionId, error: check.error };
            break;
          }
        } else if (msg.type === 'system' && msg.subtype === 'permission_denied') {
          const name = bare(msg.tool_name);
          if (!denied.includes(name)) yield { type: 'denied', name };
          deny(name);
        } else if (msg.type === 'stream_event' && msg.parent_tool_use_id === null) {
          const ev = msg.event;
          if (ev.type === 'content_block_delta' && ev.delta.type === 'text_delta') {
            answer += ev.delta.text;
            finalText += ev.delta.text;
            yield { type: 'text', text: ev.delta.text };
          } else if (ev.type === 'content_block_start' && ev.content_block.type === 'tool_use') {
            finalText = '';
          } else if (ev.type === 'content_block_start' && ev.content_block.type === 'text' && answer && !answer.endsWith('\n')) {
            // a new text block: keep the parts apart
            answer += '\n\n';
            if (finalText) finalText += '\n\n';
            yield { type: 'text', text: '\n\n' };
          }
        } else if (msg.type === 'assistant') {
          for (const block of msg.message.content) {
            if (block.type === 'tool_use') {
              const name = bare(block.name);
              tools.push(name);
              yield { type: 'tool', name };
            }
          }
        } else if (msg.type === 'result') {
          for (const d of msg.permission_denials ?? []) if (!proposalCalls.has(d.tool_use_id)) deny(bare(d.tool_name));
          const ok = msg.subtype === 'success' && !msg.is_error;
          const resultText = msg.subtype === 'success' ? msg.result : '';
          // total_cost_usd of a resumed session includes the earlier turns
          sessionTotal = msg.total_cost_usd;
          result = {
            type: 'done',
            ok,
            subtype: msg.subtype,
            // the text after the last tool call; the result text as fallback (it holds only the last block)
            answer: finalText.trim() || (ok ? resultText : ''),
            costUsd: Math.max(0, msg.total_cost_usd - before),
            turns: msg.num_turns,
            sessionId: msg.session_id || sessionId,
            ...(ok ? {} : { error: resultError(msg.subtype, 'errors' in msg ? msg.errors : resultText ? [resultText] : []) }),
          };
          break;
        }
      }
    } catch (e) {
      // after a cap the SDK may throw once more; the result we already have counts
      if (!result) {
        const aborted = abort.signal.aborted;
        // tokens may have been spent without a result: count the whole reservation, never 0
        costEstimated = q !== null;
        result = {
          type: 'done',
          ok: false,
          subtype: aborted ? 'aborted' : 'exception',
          answer: answer.trim(),
          costUsd: q !== null ? budget : 0,
          turns: 0,
          sessionId,
          error: aborted ? 'Abgebrochen.' : String((e as Error)?.message ?? e),
        };
      }
    } finally {
      input.signal?.removeEventListener('abort', onAbort);
      try {
        q?.close();
      } catch {}
    }
    // events of the last tool calls (a proposal right before the end)
    while (queued.length) yield queued.shift()!;
    try {
      yield await finish(
        result ?? { type: 'done', ok: false, subtype: 'no_result', answer, costUsd: 0, turns: 0, sessionId, error: 'Keine Antwort erhalten.' },
        sessionTotal,
        costEstimated,
      );
    } finally {
      // released only after the cost is in the log, so no question in between sees neither
      this.reserved -= budget;
    }
  }
}

type Done = Extract<AgentEvent, { type: 'done' }>;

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
