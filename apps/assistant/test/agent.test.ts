import { mkdtemp, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { Assistant, buildOptions, checkInit, type AgentEvent, type QueryFn } from '../src/agent.js';
import type { Config } from '../src/config.js';
import { READ_TOOLS, mcpName } from '../src/tools.js';

async function cfg(over: Partial<Config> = {}): Promise<Config> {
  return {
    model: 'claude-opus-5-5',
    effort: 'medium',
    haMcpUrl: 'http://192.0.2.10/mcp',
    haMcpToken: 'ha-token',
    notesDir: join(tmpdir(), 'no-notes-assistant'),
    dataDir: await mkdtemp(join(tmpdir(), 'assistant-')),
    maxBudgetUsd: 3,
    dailyBudgetUsd: 10,
    maxTurns: 40,
    timeZone: 'Europe/Berlin',
    haUrl: 'http://192.0.2.10:8123',
    listenHost: '127.0.0.1',
    port: 8787,
    allowedPeers: ['127.0.0.1'],
    maxQuestionChars: 4000,
    ...over,
  };
}

const init = (over: Record<string, unknown> = {}) => ({
  type: 'system',
  subtype: 'init',
  session_id: 'sess-1',
  apiKeySource: 'ANTHROPIC_API_KEY',
  permissionMode: 'dontAsk',
  tools: READ_TOOLS.map(mcpName),
  mcp_servers: [{ name: 'ha', status: 'connected' }],
  ...over,
});

const delta = (text: string) => ({
  type: 'stream_event',
  parent_tool_use_id: null,
  session_id: 'sess-1',
  event: { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text } },
});

const result = (over: Record<string, unknown> = {}) => ({
  type: 'result',
  subtype: 'success',
  is_error: false,
  result: 'Der Akku ist zu 80 % voll.',
  total_cost_usd: 0.12,
  num_turns: 3,
  session_id: 'sess-1',
  permission_denials: [],
  ...over,
});

/** Fake `query()` that plays the given messages, optionally throwing afterwards, and records its arguments. */
function fakeQuery(messages: unknown[], throwAfter?: Error) {
  const calls: Parameters<QueryFn>[0][] = [];
  let closed = false;
  const fn = ((params: Parameters<QueryFn>[0]) => {
    calls.push(params);
    async function* gen() {
      for (const m of messages) yield m;
      if (throwAfter) throw throwAfter;
    }
    const g = gen() as AsyncGenerator<unknown> & { close(): void };
    g.close = () => {
      closed = true;
    };
    return g;
  }) as unknown as QueryFn;
  return { fn, calls, closed: () => closed };
}

async function collect(it: AsyncGenerator<AgentEvent>): Promise<AgentEvent[]> {
  const out: AgentEvent[] = [];
  for await (const e of it) out.push(e);
  return out;
}

describe('buildOptions', () => {
  it('turns off every built-in tool and gives only the HA server', async () => {
    const c = await cfg();
    const o = buildOptions(c, 'sys', 2, undefined, new AbortController());
    expect(o.tools).toEqual([]);
    expect(o.strictMcpConfig).toBe(true);
    expect(o.settingSources).toEqual([]);
    expect(o.permissionMode).toBe('dontAsk');
    // family text must not expand `@/etc/...` file mentions or run slash commands
    expect(o.verbatimPrompts).toBe(true);
    expect(Object.keys(o.mcpServers ?? {})).toEqual(['ha']);
    expect(o.mcpServers?.ha).toMatchObject({ type: 'http', url: c.haMcpUrl, headers: { Authorization: 'Bearer ha-token' } });
    expect(o.maxBudgetUsd).toBe(2);
    expect(o.disallowedTools).toContain('mcp__ha__ha_call_service');
  });

  it('keeps the HA token out of the agent environment', async () => {
    const o = buildOptions(await cfg(), 'sys', 2, undefined, new AbortController());
    expect(o.env).toBeDefined();
    expect('HA_MCP_TOKEN' in (o.env ?? {})).toBe(false);
  });
});

describe('checkInit', () => {
  it('accepts the expected setup', () => {
    expect(checkInit(init() as never)).toEqual({ error: null, warnings: [] });
  });

  it('refuses a subscription login, a missing HA server and foreign tools', () => {
    expect(checkInit(init({ apiKeySource: 'none' }) as never).error).toMatch(/Schlüsselquelle/);
    expect(checkInit(init({ permissionMode: 'default' }) as never).error).toMatch(/Rechte-Modus/);
    expect(checkInit(init({ mcp_servers: [{ name: 'ha', status: 'pending' }] }) as never).error).toMatch(/verbindet noch/);
    expect(checkInit(init({ mcp_servers: [{ name: 'ha', status: 'failed' }] }) as never).error).toMatch(/nicht verbunden/);
    expect(checkInit(init({ tools: ['Bash', ...READ_TOOLS.map(mcpName)] }) as never).error).toMatch(/Bash/);
    expect(checkInit(init({ tools: ['mcp__ha__ha_call_service'] }) as never).error).toMatch(/Gesperrte/);
  });

  it('warns about unknown HA tools', () => {
    expect(checkInit(init({ tools: ['mcp__ha__ha_brand_new'] }) as never).warnings[0]).toMatch(/ha_brand_new/);
  });
});

describe('Assistant.ask', () => {
  it('streams text and tools, logs the answer and the cost', async () => {
    const c = await cfg();
    const q = fakeQuery([
      init(),
      delta('Ich schaue nach.'),
      {
        type: 'assistant',
        parent_tool_use_id: null,
        session_id: 'sess-1',
        message: { content: [{ type: 'tool_use', id: 't1', name: 'mcp__ha__ha_get_state', input: {} }] },
      },
      { type: 'system', subtype: 'permission_denied', tool_name: 'mcp__ha__ha_call_service', tool_use_id: 't2', session_id: 'sess-1' },
      { type: 'system', subtype: 'permission_denied', tool_name: 'mcp__ha__ha_call_service', tool_use_id: 't3', session_id: 'sess-1' },
      result({ permission_denials: [{ tool_name: 'mcp__ha__ha_call_service', tool_use_id: 't2', tool_input: {} }] }),
    ]);
    const a = new Assistant(c, q.fn, () => new Date('2026-12-02T12:00:00Z'));
    const ev = await collect(a.ask({ question: 'Akku?', user: 'Georg' }));
    expect(ev.map((e) => e.type)).toEqual(['text', 'tool', 'denied', 'done']);
    // the streamed text wins over the result text (which holds only the last block)
    expect(ev.at(-1)).toMatchObject({ ok: true, answer: 'Ich schaue nach.', costUsd: 0.12, turns: 3, sessionId: 'sess-1' });
    expect(q.closed()).toBe(true);
    expect(String(q.calls[0].prompt)).toContain('Es fragt: Georg.');
    const line = JSON.parse((await readFile(join(c.dataDir, 'log', '2026-12-02.jsonl'), 'utf8')).trim());
    expect(line).toMatchObject({ user: 'Georg', question: 'Akku?', costUsd: 0.12, sessionTotalUsd: 0.12, tools: ['ha_get_state'], denied: ['ha_call_service'] });
  });

  it('stops when the setup check fails', async () => {
    const q = fakeQuery([init({ apiKeySource: 'none' }), delta('darf nicht kommen'), result()]);
    const ev = await collect(new Assistant(await cfg(), q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev).toHaveLength(1);
    expect(ev[0]).toMatchObject({ type: 'done', ok: false, subtype: 'setup_check' });
  });

  it('keeps the budget result when the SDK throws afterwards', async () => {
    const q = fakeQuery([init(), result({ subtype: 'error_max_budget_usd', is_error: true, errors: [], total_cost_usd: 3.01 })], new Error('boom'));
    const ev = await collect(new Assistant(await cfg(), q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: false, subtype: 'error_max_budget_usd', costUsd: 3.01 });
    expect((ev.at(-1) as { error: string }).error).toMatch(/Kostengrenze/);
  });

  it('reports an exception without a result', async () => {
    const q = fakeQuery([init()], new Error('Netz weg'));
    const ev = await collect(new Assistant(await cfg(), q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: false, subtype: 'exception', error: 'Netz weg' });
  });

  it('caps the question budget by what is left of the day and refuses when it is spent', async () => {
    const c = await cfg({ dailyBudgetUsd: 1, maxBudgetUsd: 3 });
    const now = () => new Date('2026-12-02T12:00:00Z');
    const q1 = fakeQuery([init(), result({ total_cost_usd: 0.6 })]);
    await collect(new Assistant(c, q1.fn, now).ask({ question: 'a', user: 'T' }));
    expect(q1.calls[0].options?.maxBudgetUsd).toBe(1);
    const q2 = fakeQuery([init(), result({ total_cost_usd: 0.4 })]);
    await collect(new Assistant(c, q2.fn, now).ask({ question: 'b', user: 'T' }));
    expect(q2.calls[0].options?.maxBudgetUsd).toBeCloseTo(0.4);
    const q3 = fakeQuery([init(), result()]);
    const ev = await collect(new Assistant(c, q3.fn, now).ask({ question: 'c', user: 'T' }));
    expect(q3.calls).toHaveLength(0);
    expect(ev.at(-1)).toMatchObject({ ok: false, subtype: 'daily_budget' });
  });

  it('uses the result text when nothing was streamed', async () => {
    const q = fakeQuery([init(), result()]);
    const ev = await collect(new Assistant(await cfg(), q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: true, answer: 'Der Akku ist zu 80 % voll.' });
  });

  it('logs only the share of a follow-up question', async () => {
    const c = await cfg();
    const now = () => new Date('2026-12-02T12:00:00Z');
    await collect(new Assistant(c, fakeQuery([init(), result({ total_cost_usd: 0.3 })]).fn, now).ask({ question: 'a', user: 'T' }));
    // the resumed session reports the running total 0.3 + 0.2
    const ev = await collect(
      new Assistant(c, fakeQuery([init(), result({ total_cost_usd: 0.5 })]).fn, now).ask({ question: 'b', user: 'T', resume: 'sess-1' }),
    );
    expect((ev.at(-1) as { costUsd: number }).costUsd).toBeCloseTo(0.2);
    expect(await new (await import('../src/log.js')).ConversationLog(c.dataDir, c.timeZone).spentToday(now())).toBeCloseTo(0.5);
  });

  it('counts the reserved budget when a question ends without a result', async () => {
    const c = await cfg({ maxBudgetUsd: 2 });
    const q = fakeQuery([init(), delta('halb')], new Error('Claude Code process aborted by user'));
    const ev = await collect(new Assistant(c, q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: false, costUsd: 2, answer: 'halb' });
    const line = JSON.parse((await readFile(join(c.dataDir, 'log', (await import('../src/log.js')).dayKey(new Date(), c.timeZone) + '.jsonl'), 'utf8')).trim());
    expect(line.costEstimated).toBe(true);
  });

  it('releases the reservation also when setup fails before the query', async () => {
    const c = await cfg({ dailyBudgetUsd: 3, maxBudgetUsd: 3 });
    const a = new Assistant(c, (() => {
      throw new Error('kaputt');
    }) as unknown as QueryFn);
    const ev = await collect(a.ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: false, subtype: 'exception', costUsd: 0 });
    // the full daily budget is still available for the next question
    const q = fakeQuery([init(), result()]);
    await collect(new Assistant(c, q.fn).ask({ question: 'y', user: 'T' }));
    expect(q.calls[0].options?.maxBudgetUsd).toBe(3);
  });

  it('lets parallel questions share the daily budget', async () => {
    const c = await cfg({ dailyBudgetUsd: 4, maxBudgetUsd: 3 });
    const q = fakeQuery([init(), result({ total_cost_usd: 0.1 })]);
    const a = new Assistant(c, q.fn);
    await Promise.all([collect(a.ask({ question: 'a', user: 'T' })), collect(a.ask({ question: 'b', user: 'T' }))]);
    const caps = q.calls.map((x) => x.options?.maxBudgetUsd).sort();
    expect(caps).toEqual([1, 3]);
  });

  it('answers with the text after the last tool call, without work notes', async () => {
    const start = (type: string) => ({
      type: 'stream_event',
      parent_tool_use_id: null,
      session_id: 'sess-1',
      event: { type: 'content_block_start', index: 0, content_block: { type } },
    });
    const q = fakeQuery([init(), start('text'), delta('Now the thermostat.'), start('tool_use'), start('text'), delta('Im Wohnzimmer sind es 21 °C.'), result()]);
    const ev = await collect(new Assistant(await cfg(), q.fn).ask({ question: 'x', user: 'T' }));
    expect(ev.at(-1)).toMatchObject({ ok: true, answer: 'Im Wohnzimmer sind es 21 °C.' });
  });
});
