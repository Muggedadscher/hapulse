import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterEach, describe, expect, it } from 'vitest';
import type { AgentEvent, AskInput } from '../src/agent.js';
import { LoginRateLimited, type HaUser } from '../src/haAuth.js';
import { DecisionError } from '../src/proposals.js';
import { MAX_BODY, createChatServer, peerAddress, type AssistantLike, type ServerDeps } from '../src/server.js';

const PAPA: HaUser = { id: 'u-papa', name: 'Papa', isAdmin: false };
const JANNICK: HaUser = { id: 'u-jannick', name: 'Jannick', isAdmin: true };
const SID = '0b7c6c1e-1111-4222-8333-944455556666';

interface Fake extends AssistantLike {
  asked: AskInput[];
  owners: Map<string, string>;
}

function fakeAssistant(script: (input: AskInput) => AsyncGenerator<AgentEvent> = defaultScript): Fake {
  const asked: AskInput[] = [];
  const owners = new Map<string, string>();
  return {
    asked,
    owners,
    ask(input) {
      asked.push(input);
      return script(input);
    },
    async sessionOwner(id) {
      return owners.get(id) ?? null;
    },
    async budget() {
      return { spentUsd: 1.23456, dailyUsd: 10 };
    },
  };
}

async function* defaultScript(input: AskInput): AsyncGenerator<AgentEvent> {
  yield { type: 'warning', message: 'unknown tool x' };
  yield { type: 'tool', name: 'ha_get_state' };
  yield { type: 'text', text: 'Es sind ' };
  yield { type: 'text', text: '21,5 °C.' };
  yield { type: 'done', ok: true, subtype: 'success', answer: 'Es sind 21,5 °C.', costUsd: 0.05, turns: 2, sessionId: input.resume ?? SID };
}

const tokens: Record<string, HaUser> = { 'tok-papa': PAPA, 'tok-jannick': JANNICK };

let server: Server | null = null;
const lines: string[] = [];

async function start(over: Partial<ServerDeps> = {}, assistant: Fake = fakeAssistant()) {
  lines.length = 0;
  const chat = createChatServer({
    cfg: { model: 'claude-opus-5-5', allowedPeers: ['127.0.0.1'], maxQuestionChars: 50 },
    assistant,
    validate: async (t) => tokens[t] ?? null,
    log: (l) => lines.push(l),
    heartbeatMs: 20,
    ...over,
  });
  server = createServer((req, res) => chat.handle(req, res));
  await new Promise<void>((r) => server!.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  return { base, chat, assistant };
}

afterEach(async () => {
  if (server) {
    server.closeAllConnections();
    await new Promise((r) => server!.close(r));
    server = null;
  }
});

const ask = (base: string, body: unknown, token = 'tok-papa', headers: Record<string, string> = {}) =>
  fetch(`${base}/assistant/api/ask`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });

function parseSse(text: string): { event: string; data: Record<string, unknown> }[] {
  return text
    .split('\n\n')
    .filter((b) => b.startsWith('event:'))
    .map((b) => {
      const [ev, data] = b.split('\n');
      return { event: ev.slice(7), data: JSON.parse(data.slice(6)) };
    });
}

describe('peerAddress', () => {
  it('strips the IPv4-mapped prefix', () => {
    expect(peerAddress('::ffff:192.0.2.5')).toBe('192.0.2.5');
    expect(peerAddress('192.0.2.5')).toBe('192.0.2.5');
    expect(peerAddress('::1')).toBe('::1');
    expect(peerAddress(undefined)).toBe('');
  });
});

describe('chat server', () => {
  it('refuses peers that are not allowed', async () => {
    const { base } = await start({ cfg: { model: 'm', allowedPeers: ['192.0.2.1'], maxQuestionChars: 50 } });
    const r = await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } });
    expect(r.status).toBe(403);
    expect(lines.some((l) => l.startsWith('refused peer 127.0.0.1'))).toBe(true);
  });

  it('needs a valid Home Assistant token', async () => {
    const { base } = await start();
    expect((await fetch(`${base}/assistant/api/status`)).status).toBe(401);
    expect((await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer nope' } })).status).toBe(401);
    expect((await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Basic tok-papa' } })).status).toBe(401);
  });

  it('answers 503 when Home Assistant cannot check the login', async () => {
    const { base } = await start({
      validate: async () => {
        throw new Error('down');
      },
    });
    const r = await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } });
    expect(r.status).toBe(503);
  });

  it('reports user, model and budget', async () => {
    const { base } = await start();
    const r = await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } });
    expect(r.status).toBe(200);
    expect(r.headers.get('cache-control')).toBe('no-store');
    expect(await r.json()).toEqual({
      user: { name: 'Papa', isAdmin: false },
      model: 'claude-opus-5-5',
      budget: { spentUsd: 1.2346, dailyUsd: 10 },
      busy: false,
      writes: false,
      proposals: [],
    });
  });

  it('knows only its routes and methods', async () => {
    const { base } = await start();
    expect((await fetch(`${base}/assistant/api/other`, { headers: { Authorization: 'Bearer tok-papa' } })).status).toBe(404);
    expect((await fetch(`${base}/`)).status).toBe(404);
    expect((await fetch(`${base}/assistant/api/ask`, { headers: { Authorization: 'Bearer tok-papa' } })).status).toBe(405);
    expect((await fetch(`${base}/assistant/api/status`, { method: 'POST', headers: { Authorization: 'Bearer tok-papa' } })).status).toBe(405);
  });

  it('streams the answer as server-sent events, without operator warnings', async () => {
    const { base, assistant } = await start();
    const r = await ask(base, { question: '  Wie warm ist es?  ' });
    expect(r.status).toBe(200);
    expect(r.headers.get('content-type')).toMatch(/^text\/event-stream/);
    expect(r.headers.get('x-accel-buffering')).toBe('no');
    const events = parseSse(await r.text());
    expect(events.map((e) => e.event)).toEqual(['tool', 'text', 'text', 'done']);
    expect(events[0].data).toEqual({ name: 'ha_get_state' });
    expect(events[3].data).toMatchObject({ ok: true, answer: 'Es sind 21,5 °C.', sessionId: SID });
    expect(assistant.asked[0]).toMatchObject({ question: 'Wie warm ist es?', user: 'Papa', userId: 'u-papa', resume: undefined });
    expect(lines).toContain('warning: unknown tool x');
    // the journal gets neither the question nor a token
    expect(lines.join('\n')).not.toMatch(/warm|tok-/);
  });

  it('checks the question', async () => {
    const { base, assistant } = await start();
    expect((await ask(base, { question: '   ' })).status).toBe(400);
    expect((await ask(base, { question: 'x'.repeat(51) })).status).toBe(400);
    expect((await ask(base, '{kaputt')).status).toBe(400);
    expect((await ask(base, 'null')).status).toBe(400);
    expect((await ask(base, { question: 'hi' }, 'tok-papa', { 'Content-Type': 'text/plain' })).status).toBe(415);
    const big = await ask(base, { question: 'x'.repeat(MAX_BODY) });
    expect(big.status).toBe(413);
    expect(assistant.asked).toHaveLength(0);
  });

  it('answers 413 also for a chunked body without a length', async () => {
    const { base, assistant } = await start();
    const chunk = new TextEncoder().encode('x'.repeat(4096));
    let n = 0;
    const body = new ReadableStream<Uint8Array>({
      pull(c) {
        if (n++ < 8) c.enqueue(chunk);
        else c.close();
      },
    });
    const r = await fetch(`${base}/assistant/api/ask`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer tok-papa' },
      body,
      duplex: 'half',
    } as RequestInit);
    expect(r.status).toBe(413);
    expect(assistant.asked).toHaveLength(0);
  });

  it('continues only the asker’s own conversation', async () => {
    const assistant = fakeAssistant();
    assistant.owners.set(SID, 'u-jannick');
    const { base } = await start({}, assistant);
    expect((await ask(base, { question: 'weiter', sessionId: 'not-a-uuid' })).status).toBe(400);
    expect((await ask(base, { question: 'weiter', sessionId: SID })).status).toBe(403);
    const unknown = '0b7c6c1e-1111-4222-8333-000000000000';
    expect((await ask(base, { question: 'weiter', sessionId: unknown })).status).toBe(404);
    const ok = await ask(base, { question: 'weiter', sessionId: SID }, 'tok-jannick');
    expect(ok.status).toBe(200);
    await ok.text();
    expect(assistant.asked).toHaveLength(1);
    expect(assistant.asked[0].resume).toBe(SID);
  });

  it('runs one question per person at a time and sends heartbeats', async () => {
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    const assistant = fakeAssistant(async function* (input) {
      yield { type: 'text', text: 'denke' };
      await gate;
      yield { type: 'done', ok: true, subtype: 'success', answer: 'fertig', costUsd: 0, turns: 1, sessionId: SID };
    });
    const { base, chat } = await start({}, assistant);
    const first = await ask(base, { question: 'eins' });
    expect(first.status).toBe(200);
    const reader = first.body!.getReader();
    await reader.read();
    expect(chat.running()).toBe(1);
    const second = await ask(base, { question: 'zwei' });
    expect(second.status).toBe(429);
    const status = await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } });
    expect((await status.json()).busy).toBe(true);
    // someone else may ask meanwhile
    const other = await ask(base, { question: 'drei' }, 'tok-jannick');
    expect(other.status).toBe(200);
    await new Promise((r) => setTimeout(r, 60));
    release();
    let rest = '';
    const dec = new TextDecoder();
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      rest += dec.decode(value);
    }
    expect(rest).toContain(': ping');
    expect(rest).toContain('event: done');
    await other.text();
    expect(chat.running()).toBe(0);
  });

  it('keeps answering when the browser goes away, and hands the answer over in status', async () => {
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    let signal: AbortSignal | undefined;
    const assistant = fakeAssistant(async function* (input) {
      signal = input.signal;
      yield { type: 'text', text: 'start' };
      await gate;
      yield { type: 'done', ok: true, subtype: 'success', answer: 'Der Akku ist voll.', costUsd: 0.04, turns: 2, sessionId: SID };
    });
    let t = 1_000_000;
    const { base, chat } = await start({ now: () => t }, assistant);
    const r = await ask(base, { question: 'Akku?' });
    const reader = r.body!.getReader();
    await reader.read();
    await reader.cancel();
    await new Promise((r) => setTimeout(r, 30));
    expect(signal?.aborted).toBe(false);
    expect(chat.running()).toBe(1);
    const busy = await (await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } })).json();
    expect(busy.busy).toBe(true);
    expect(busy.last).toBeUndefined();
    release();
    for (let i = 0; i < 50 && chat.running() > 0; i++) await new Promise((r) => setTimeout(r, 10));
    const status = async (token: string) =>
      (await fetch(`${base}/assistant/api/status`, { headers: { Authorization: `Bearer ${token}` } })).json();
    const after = await status('tok-papa');
    expect(after.busy).toBe(false);
    expect(after.last).toMatchObject({ question: 'Akku?', ok: true, answer: 'Der Akku ist voll.', sessionId: SID });
    // only for the person who asked, and only for 30 minutes
    expect((await status('tok-jannick')).last).toBeUndefined();
    t += 31 * 60_000;
    expect((await status('tok-papa')).last).toBeUndefined();
  });

  it('limits questions over all people', async () => {
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    const assistant = fakeAssistant(async function* () {
      yield { type: 'text', text: '…' };
      await gate;
      yield { type: 'done', ok: true, subtype: 'success', answer: 'ok', costUsd: 0, turns: 1, sessionId: SID };
    });
    const many: Record<string, HaUser> = {};
    for (let i = 0; i < 6; i++) many[`tok-${i}`] = { id: `u${i}`, name: `P${i}`, isAdmin: false };
    const { base } = await start({ validate: async (t) => many[t] ?? null }, assistant);
    const res = [];
    for (let i = 0; i < 4; i++) res.push(await ask(base, { question: 'x' }, `tok-${i}`));
    expect(res.map((r) => r.status)).toEqual([200, 200, 200, 200]);
    expect((await ask(base, { question: 'x' }, 'tok-4')).status).toBe(429);
    release();
    await Promise.all(res.map((r) => r.text()));
    expect((await ask(base, { question: 'x' }, 'tok-5')).status).toBe(200);
  });

  it('answers 429 while login checks are paused', async () => {
    const { base } = await start({
      validate: async () => {
        throw new LoginRateLimited();
      },
    });
    const r = await fetch(`${base}/assistant/api/status`, { headers: { Authorization: 'Bearer x' } });
    expect(r.status).toBe(429);
  });

  it('keeps internal error texts out of the browser', async () => {
    const assistant = fakeAssistant(async function* () {
      yield { type: 'done', ok: false, subtype: 'exception', answer: '', costUsd: 3, turns: 0, sessionId: SID, error: 'spawn /opt/x ENOENT' };
    });
    const { base } = await start({}, assistant);
    const events = parseSse(await (await ask(base, { question: 'x' })).text());
    expect(events.at(-1)?.data).toMatchObject({ subtype: 'exception', error: 'Interner Fehler.' });
    const budget = fakeAssistant(async function* () {
      yield { type: 'done', ok: false, subtype: 'daily_budget', answer: '', costUsd: 0, turns: 0, sessionId: '', error: 'Das Tagesbudget ist aufgebraucht.' };
    });
    await new Promise((r) => server!.close(r));
    server = null;
    const s2 = await start({}, budget);
    const e2 = parseSse(await (await ask(s2.base, { question: 'x' })).text());
    expect(e2.at(-1)?.data).toMatchObject({ error: 'Das Tagesbudget ist aufgebraucht.' });
  });

  it('abortAll stops running questions', async () => {
    const assistant = fakeAssistant(async function* (input) {
      yield { type: 'text', text: 'start' };
      await new Promise<void>((r) => input.signal!.addEventListener('abort', () => r(), { once: true }));
      yield { type: 'done', ok: false, subtype: 'aborted', answer: '', costUsd: 0, turns: 0, sessionId: SID, error: 'Abgebrochen.' };
    });
    const { base, chat } = await start({}, assistant);
    const r = await ask(base, { question: 'lang' });
    const reader = r.body!.getReader();
    await reader.read();
    chat.abortAll();
    let text = '';
    const dec = new TextDecoder();
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      text += dec.decode(value);
    }
    expect(parseSse(text).at(-1)?.data).toMatchObject({ subtype: 'aborted' });
  });
});

describe('stage 3: decisions', () => {
  const view = (status: string) => ({
    id: 'abcdefghijkl',
    title: 'light.turn_on: light.kueche',
    kind: 'service' as const,
    tool: 'ha_call_service',
    call: { domain: 'light' },
    before: null,
    status: status as 'pending',
    expiresAt: '2026-12-03T09:00:00.000Z',
  });

  function fakeDesk() {
    const decided: string[] = [];
    return {
      decided,
      forUser: (userId: string) => (userId === PAPA.id ? [view('pending')] : []),
      async approve(id: string, userId: string, token: string) {
        if (userId !== PAPA.id) throw new DecisionError(404, 'Diesen Vorschlag gibt es nicht (mehr).');
        decided.push(`approve ${id} ${token}`);
        return view('done');
      },
      async reject(id: string, userId: string) {
        decided.push(`reject ${id} ${userId}`);
        return view('rejected');
      },
    };
  }

  const change = (base: string, body: unknown, token = 'tok-papa') =>
    fetch(`${base}/assistant/api/change`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify(body),
    });

  it('approves and rejects for the signed-in person only', async () => {
    const desk = fakeDesk();
    const { base } = await start({ desk });
    const ok = await change(base, { id: 'abcdefghijkl', decision: 'approve' });
    expect(ok.status).toBe(200);
    expect(await ok.json()).toEqual({ proposal: view('done') });
    expect((await change(base, { id: 'abcdefghijkl', decision: 'approve' }, 'tok-jannick')).status).toBe(404);
    expect((await change(base, { id: 'abcdefghijkl', decision: 'reject' })).status).toBe(200);
    expect(desk.decided).toEqual(['approve abcdefghijkl tok-papa', 'reject abcdefghijkl u-papa']);
    expect((await change(base, { id: 'abcdefghijkl', decision: 'approve' }, 'tok-nobody')).status).toBe(401);
  });

  it('checks the request', async () => {
    const { base } = await start({ desk: fakeDesk() });
    expect((await change(base, { id: '../x', decision: 'approve' })).status).toBe(400);
    expect((await change(base, { id: 'abcdefghijkl', decision: 'maybe' })).status).toBe(400);
    expect((await fetch(`${base}/assistant/api/change`, { headers: { Authorization: 'Bearer tok-papa' } })).status).toBe(405);
  });

  it('answers 404 without a desk and lists proposals in status', async () => {
    const { base } = await start();
    expect((await change(base, { id: 'abcdefghijkl', decision: 'approve' })).status).toBe(404);
    const withDesk = await start({ desk: fakeDesk() });
    const s = await (await fetch(`${withDesk.base}/assistant/api/status`, { headers: { Authorization: 'Bearer tok-papa' } })).json();
    expect(s).toMatchObject({ writes: true, proposals: [view('pending')] });
  });

  it('streams proposals', async () => {
    async function* script(input: AskInput): AsyncGenerator<AgentEvent> {
      yield { type: 'proposal', proposal: view('pending') };
      yield { type: 'done', ok: true, subtype: 'success', answer: 'Tippe auf Freigeben.', costUsd: 0.01, turns: 1, sessionId: input.resume ?? SID, proposals: [view('pending')] };
    }
    const { base } = await start({ desk: fakeDesk() }, fakeAssistant(script));
    const events = parseSse(await (await ask(base, { question: 'Licht an' })).text());
    expect(events.map((e) => e.event)).toEqual(['proposal', 'done']);
    expect(events[0].data).toEqual({ proposal: view('pending') });
    expect(events[1].data).toMatchObject({ proposals: [view('pending')] });
  });
});
