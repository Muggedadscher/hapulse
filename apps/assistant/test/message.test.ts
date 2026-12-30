import { mkdtemp, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { checkChange } from '../src/changes.js';
import type { HaTools } from '../src/haTools.js';
import { MAX_MESSAGE, MESSAGE_TOOL, pushMessenger, type MessageResult } from '../src/message.js';
import { ChangeDesk } from '../src/proposals.js';

const noHa: HaTools = { call: async () => Promise.reject(new Error('a message never asks Home Assistant')) };
const papa = { userId: 'u-papa', user: 'Papa', sessionId: 's-1' };
const TEXT = 'Der Akku steht seit 11:40 Uhr auf Ruhe. Weißt du, woran das liegt?';

async function desk(answer: MessageResult | Error | null) {
  const sent: { text: string; token: string }[] = [];
  const dir = await mkdtemp(join(tmpdir(), 'message-'));
  const messenger = answer && {
    async send(text: string, token: string) {
      sent.push({ text, token });
      if (answer instanceof Error) throw answer;
      return answer;
    },
  };
  return { d: new ChangeDesk(noHa, dir, 'Europe/Berlin', undefined, undefined, messenger), sent, dir };
}

describe('a message as a proposal', () => {
  it('carries only words, and only so many', () => {
    expect(checkChange(MESSAGE_TOOL, { text: ` ${TEXT} ` })).toEqual({ ok: true, spec: { kind: 'message', text: TEXT } });
    for (const bad of [{}, { text: '  ' }, { text: 5 }, { text: 'x'.repeat(MAX_MESSAGE + 1) }, { text: TEXT, to: 'notify.alle' }]) {
      expect(checkChange(MESSAGE_TOOL, bad)).toMatchObject({ ok: false });
    }
  });

  it('goes out only when the person sends it, with their own login', async () => {
    const { d, sent, dir } = await desk({ ok: true });
    const r = await d.propose({ tool: MESSAGE_TOOL, input: { text: TEXT }, ...papa });
    if (!r.ok) throw new Error(r.reason);
    const [card] = d.forUser('u-papa');
    expect(card).toMatchObject({ kind: 'message', title: 'Nachricht an Jannick', call: { text: TEXT }, before: null, status: 'pending' });
    expect(sent).toEqual([]);
    await expect(d.approve(card!.id, 'u-mama', 'tok-mama')).rejects.toMatchObject({ status: 404 });
    expect(await d.approve(card!.id, 'u-papa', 'tok-papa')).toMatchObject({ status: 'done' });
    expect(sent).toEqual([{ text: TEXT, token: 'tok-papa' }]);
    // never twice
    await expect(d.approve(card!.id, 'u-papa', 'tok-papa')).rejects.toMatchObject({ status: 409 });
    expect(sent).toHaveLength(1);
    expect(d.takeNews('s-1')).toEqual([expect.stringMatching(/wurde gesendet/)]);
    expect(await readFile(join(dir, 'changes', 'log.jsonl'), 'utf8')).not.toContain('tok-papa');
  });

  it('says when it did not go out, or was thrown away', async () => {
    for (const [answer, why] of [[{ ok: false, error: 'Apple mag nicht.' }, 'Apple mag nicht.'], [new Error('boom'), 'Der Mitteilungsdienst ist gerade nicht erreichbar.']] as const) {
      const { d } = await desk(answer);
      await d.propose({ tool: MESSAGE_TOOL, input: { text: TEXT }, ...papa });
      expect(await d.approve(d.forUser('u-papa')[0]!.id, 'u-papa', 't')).toMatchObject({ status: 'failed', error: why });
      expect(d.takeNews('s-1')[0]).toMatch(/nicht gesendet/);
    }
    const { d, sent } = await desk({ ok: true });
    await d.propose({ tool: MESSAGE_TOOL, input: { text: TEXT }, ...papa });
    expect(await d.reject(d.forUser('u-papa')[0]!.id, 'u-papa')).toMatchObject({ status: 'rejected' });
    expect(sent).toEqual([]);
  });

  it('is refused without the notification service', async () => {
    const { d } = await desk(null);
    expect(await d.propose({ tool: MESSAGE_TOOL, input: { text: TEXT }, ...papa })).toMatchObject({ ok: false, reason: expect.stringMatching(/nicht eingerichtet/) });
  });
});

describe('pushMessenger', () => {
  const via = (status: number, body: unknown) => {
    const seen: { url: string; init: RequestInit }[] = [];
    const m = pushMessenger('http://192.0.2.30:8788', (async (url: string, init: RequestInit) => {
      seen.push({ url, init });
      return new Response(typeof body === 'string' ? body : JSON.stringify(body), { status });
    }) as unknown as typeof fetch);
    return { m, seen };
  };

  it('hands words and login to the notification service', async () => {
    const { m, seen } = via(200, { ok: true });
    expect(await m.send(TEXT, 'tok')).toEqual({ ok: true });
    expect(seen[0]!.url).toBe('http://192.0.2.30:8788/push/api/message');
    expect(seen[0]!.init).toMatchObject({ method: 'POST', headers: { Authorization: 'Bearer tok' }, body: JSON.stringify({ text: TEXT }) });
  });

  it.each([
    [200, { ok: false, reason: 'denied' }, /iPhone nimmt gerade keine/],
    [200, { ok: false, reason: 'apple' }, /Apple/],
    [404, { error: 'no_recipient' }, /kein Empfänger/],
    [404, { error: 'not_found' }, /nicht angenommen/],
    [401, { error: 'unauthorized' }, /Anmeldung ist abgelaufen/],
    [429, { error: 'too_many' }, /zu viele Nachrichten/],
    [200, '<html>', /nicht erreichbar/],
  ])('says why not: %i %o', async (status, body, why) => {
    expect(await via(status, body).m.send(TEXT, 'tok')).toEqual({ ok: false, error: expect.stringMatching(why) });
  });

  it('does not claim to know after a timeout', async () => {
    const hang = ((_: string, init: RequestInit) => new Promise((_ok, no) => init.signal!.addEventListener('abort', () => no(init.signal!.reason)))) as unknown as typeof fetch;
    expect(await pushMessenger('http://192.0.2.30:8788', hang, 10).send(TEXT, 't')).toEqual({ ok: false, error: expect.stringMatching(/unklar/) });
  });
});
