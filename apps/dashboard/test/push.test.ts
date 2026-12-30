// [fork] Settings → "Mitteilungen": the service's answers, the words, and a choice that is or is not saved. As the app's
// PushTests.swift.
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { HassEntity, Registries } from '@hapulse/core';
import de from '../../../packages/core/locales/de.json';
import { PUSH_DEFAULTS, PushError, demoPush, pushService, readMine, readOverview, readPrefs } from '../src/push/client';
import type { PushDeviceState, PushPrefs, PushService } from '../src/push/client';
import { changePush, deletePushMessage, loadPush, markPushRead, resetPush, usePushStore } from '../src/push/pushStore';
import { dangersText, isParcel, personText, pushDangers, pushHasLive, pushHasRain, pushReplies, pushSilence, ringText, setPushReply } from '../src/push/pushText';
import { pushDeviceOf } from '../src/push/PushConnection';
import type { TFunction } from '../src/i18n/useT';

const conn = vi.hoisted(() => ({ live: null as unknown }));
vi.mock('../src/stores/connectionStore', async (original) => ({
  ...(await original<typeof import('../src/stores/connectionStore')>()),
  getLiveConnection: () => conn.live,
}));

const t = ((key: string, vars: Record<string, string> = {}) =>
  (de as Record<string, string>)[key]!.replace(/\{(\w+)\}/g, (_, n: string) => vars[n]!)) as unknown as TFunction;
const entity = (entity_id: string, device_class?: string) =>
  ({ entity_id, state: 'off', attributes: device_class ? { device_class } : {} }) as unknown as HassEntity;
const device = (state: PushDeviceState) => ({ id: state, name: 'iPhone', pad: false, user: 'Alice', state, seenAt: 1 });

describe('what this home can report', () => {
  it('danger sensors by their class, in a fixed order', () => {
    const all = [
      entity('alarm_control_panel.home'), entity('binary_sensor.a', 'moisture'), entity('binary_sensor.b', 'smoke'),
      entity('binary_sensor.c', 'carbon_monoxide'), entity('sensor.d', 'moisture'),
    ];
    expect(pushDangers(all)).toEqual(['smoke', 'gas', 'leak', 'alarm']);
    expect(pushDangers([entity('light.a')])).toEqual([]);
    expect(dangersText(['smoke', 'leak', 'alarm'], 'de', t)).toBe('Rauch, Wasser und Alarm');
  });

  it('rain needs a forecast and a window', () => {
    expect(pushHasRain([entity('weather.home'), entity('binary_sensor.w', 'window')])).toBe(true);
    expect(pushHasRain([entity('weather.home'), entity('binary_sensor.w', 'door')])).toBe(false);
    expect(pushHasRain([entity('binary_sensor.w', 'window')])).toBe(false);
    const registry = (translation_key: string) => ({ areas: [], devices: [], entities: [{ entity_id: 'sensor.x', platform: 'home_connect', translation_key }] }) as unknown as Registries;
    expect(pushHasLive([entity('cover.garage', 'garage')], null)).toBe(true);
    expect(pushHasLive([entity('cover.blind', 'blind')], registry('operation_state'))).toBe(false); // a dishwasher
    expect(pushHasLive([], registry('oven_current_cavity_temperature'))).toBe(true);
  });

  it('names one or two cameras, of many none', () => {
    expect(personText(['Pool'], 'de', t)).toBe('Pool, nur wenn niemand zu Hause ist');
    expect(personText(['Pool', 'Tor'], 'de', t)).toBe('Pool und Tor, nur wenn niemand zu Hause ist');
    expect(personText(['Pool', 'Tor', 'Hof'], 'de', t)).toBe('Nur wenn niemand zu Hause ist');
  });

  it('the row "Klingel" says how a ring is told', () => {
    expect(ringText(PUSH_DEFAULTS, t)).toBe('Mit Bild');
    expect(ringText({ ...PUSH_DEFAULTS, ringPicture: false }, t)).toBe('Ohne Bild');
    expect(ringText({ ...PUSH_DEFAULTS, ring: false }, t)).toBe('Aus');
  });
});

describe('replies in the notification', () => {
  const options = ['Komme gleich', 'Paket bitte abstellen', 'Nicht da'];
  const on = (off: string[]) => pushReplies(options, off).filter((r) => r.on).map((r) => r.text);

  it('two fit; a third takes the place of the second', () => {
    expect(on([])).toEqual(options.slice(0, 2));
    const off = setPushReply('Nicht da', true, options, []);
    expect(on(off)).toEqual(['Komme gleich', 'Nicht da']);
    expect(on(setPushReply('Komme gleich', false, options, off))).toEqual(['Nicht da']);
  });

  it('switching one off does not switch the third on, and a doorbell that is away keeps its own', () => {
    const off = setPushReply('Komme gleich', false, options, ['Von einer anderen Klingel']);
    expect(on(off)).toEqual(['Paket bitte abstellen']);
    expect(off).toContain('Von einer anderen Klingel');
  });

  it('a parcel has a symbol of its own', () => {
    expect(options.map(isParcel)).toEqual([false, true, false]);
  });
});

it('says why nothing arrives', () => {
  expect(pushSilence([])).toBe('none');
  expect(pushSilence([device('unasked')])).toBe('none');
  expect(pushSilence([device('unasked'), device('denied')])).toBe('denied');
  expect(pushSilence([device('denied'), device('active')])).toBeNull();
  expect(pushSilence([device('lost')])).toBeNull();
});

it("a device's address", () => {
  expect(pushDeviceOf(`push.${encodeURIComponent('a/b')}`)).toBe('a/b');
  for (const sub of ['push', 'push.', 'music', 'push.%E0%A4%A']) expect(pushDeviceOf(sub), sub).toBeNull();
});

describe('the service', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    conn.live = null;
  });
  const answer = (status: number, body: string) => {
    conn.live = { restAuth: async () => ({ hassUrl: '', accessToken: 'abc' }) };
    const fetch = vi.fn(async (_url: string, _init: RequestInit) => new Response(status === 204 ? null : body, { status }));
    vi.stubGlobal('fetch', fetch);
    return fetch;
  };
  const problem = (p: Promise<unknown>) => p.then(() => 'none', (e: unknown) => (e instanceof PushError ? e.problem : String(e)));

  it('reads the answers and fills what is missing', () => {
    expect(readPrefs({ person: true, ringSound: 'loud', ringRepliesOff: ['a', 1] })).toEqual({ ...PUSH_DEFAULTS, person: true, ringRepliesOff: ['a'] });
    expect(readMine({ prefs: {}, devices: [{ id: 'a', name: 'iPad', model: 'ipad', user: 'Bob', state: 'new', seenAt: 5 }, { name: 'x' }] }).devices)
      .toEqual([{ id: 'a', name: 'iPad', pad: true, user: 'Bob', state: 'lost', seenAt: 5 }]);
    const m = { id: 'm1', from: 'Bob', text: 'Hallo', at: 5, read: true };
    expect(readMine({ prefs: {}, messages: [m, { id: 'm2', text: 'x' }, { id: 'm3' }, 'x'] }).messages)
      .toEqual([m, { id: 'm2', from: '', text: 'x', at: 0, read: false }]);
    expect(readMine({ prefs: {} }).messages).toEqual([]); // an older service
    expect(readOverview({ state: { home: 'off' }, key: { production: false, sandbox: true }, last: { at: 7 }, problem: { reason: 'x' }, devices: [] }))
      .toEqual({ homeConnected: false, hasKey: true, lastAt: 7, problem: true, devices: [] });
    expect(readOverview({ key: { production: false, sandbox: false }, last: null, problem: null, devices: [] }))
      .toEqual({ homeConnected: true, hasKey: false, lastAt: null, problem: false, devices: [] });
  });

  it('sends the token to the own address, and only what changed', async () => {
    const fetch = answer(200, '{"prefs":{"rain":false}}');
    expect((await pushService().save({ rain: false })).rain).toBe(false);
    const [url, init] = fetch.mock.calls[0]!;
    expect(url).toBe('/push/api/prefs');
    expect(init).toMatchObject({ method: 'PUT', body: '{"rain":false}', headers: { Authorization: 'Bearer abc' } });
    answer(204, '');
    await expect(pushService().forget('a')).resolves.toBeUndefined();
    const message = answer(204, '');
    await pushService().readMessages(['m1']);
    await pushService().deleteMessage('m1');
    expect(message.mock.calls.map(([to, i]) => [to, i.method, i.body])).toEqual([
      ['/push/api/message', 'PUT', '{"read":["m1"]}'], ['/push/api/message', 'DELETE', '{"id":"m1"}'],
    ]);
  });

  it('tells a home without the service from one whose service does not work', async () => {
    answer(200, '<!doctype html>');
    expect(await problem(pushService().mine())).toBe('absent');
    answer(404, 'Not Found');
    expect(await problem(pushService().mine())).toBe('absent');
    answer(404, '{"error":"unknown"}');
    expect(await problem(pushService().mine())).toBe('failed');
    answer(502, '<html>');
    expect(await problem(pushService().mine())).toBe('failed');
    answer(200, '{}');
    expect(await problem(pushService().mine())).toBe('failed');
    conn.live = null;
    expect(await problem(pushService().mine())).toBe('failed');
  });
});

describe('a choice', () => {
  afterEach(resetPush);
  const store = usePushStore;
  const service = (over: Partial<PushService>): PushService => ({ ...demoPush(), ...over });

  it('stands at once and stays when the service took it', async () => {
    const s = demoPush();
    await loadPush(s);
    expect(store.getState().phase).toBe('ready');
    const done = changePush({ person: true }, s);
    expect(store.getState().prefs.person).toBe(true);
    await done;
    expect(store.getState()).toMatchObject({ prefs: { person: true }, saveFailed: false });
  });

  it('goes back when it was not saved, and the next one clears that', async () => {
    const s = demoPush();
    await loadPush(s);
    await changePush({ rain: false }, service({ save: () => Promise.reject(new PushError('failed')) }));
    expect(store.getState()).toMatchObject({ prefs: { rain: true }, saveFailed: true });
    await changePush({ waste: false }, s);
    expect(store.getState()).toMatchObject({ prefs: { rain: true, waste: false }, saveFailed: false });
  });

  it('two quick ones go one after the other, and an older answer does not undo the newer', async () => {
    const sent: Partial<PushPrefs>[] = [];
    let now = PUSH_DEFAULTS;
    let first: () => void = () => undefined;
    const s = service({
      save: async (c) => {
        sent.push(c);
        if (sent.length === 1) await new Promise<void>((go) => (first = go));
        return (now = { ...now, ...c });
      },
    });
    await loadPush(s);
    const a = changePush({ rain: false }, s);
    const b = changePush({ faults: false }, s);
    await Promise.resolve();
    expect(sent).toEqual([{ rain: false }]);
    first();
    await a;
    expect(store.getState().prefs).toMatchObject({ rain: false, faults: false });
    await b;
    expect(sent).toEqual([{ rain: false }, { faults: false }]);
  });

  it('a home without the service has no page; a failure later keeps what is on screen', async () => {
    await loadPush(service({ mine: () => Promise.reject(new PushError('absent')) }));
    expect(store.getState().phase).toBe('absent');
    await loadPush(service({ mine: () => Promise.reject(new PushError('failed')) }));
    expect(store.getState().phase).toBe('failed');
    await loadPush(demoPush());
    await loadPush(service({ mine: () => Promise.reject(new PushError('failed')) }));
    expect(store.getState().phase).toBe('ready');
  });

  it('an answer for the last person is dropped', async () => {
    let go: () => void = () => undefined;
    const slow = loadPush(service({ mine: () => new Promise((r) => (go = () => r({ prefs: PUSH_DEFAULTS, devices: [], messages: [] }))) }));
    resetPush();
    go();
    await slow;
    expect(store.getState().phase).toBe('unknown');
  });
});

describe('the messages', () => {
  afterEach(resetPush);
  const list = () => usePushStore.getState().messages;
  const ids = () => list().map((m) => m.id.at(-1)).join('');
  const failing = (s: PushService, over: Partial<PushService>): PushService => ({ ...s, ...over });
  const failed = () => Promise.reject(new PushError('failed'));

  it('those that were on screen count as read, the others do not', async () => {
    const s = demoPush();
    await loadPush(failing(s, { mine: async () => ({ ...(await s.mine()), messages: (await s.mine()).messages.map((m) => ({ ...m, read: false })) }) }));
    const told: string[][] = [];
    await markPushRead(new Set(['message-demo-0', 'message-demo-1', 'x']), failing(s, { readMessages: async (r) => void told.push(r) }));
    expect(told).toEqual([['message-demo-0', 'message-demo-1']]);
    expect(list().map((m) => m.read)).toEqual([true, true, false, false]);
    await markPushRead(new Set(['message-demo-0']), failing(s, { readMessages: async (r) => void told.push(r) }));
    expect(told).toHaveLength(1);
  });

  it('are unread again when the service was not told', async () => {
    const s = demoPush();
    await loadPush(s);
    const done = markPushRead(new Set(['message-demo-0']), failing(s, { readMessages: failed }));
    expect(list()[0]!.read).toBe(true);
    await done;
    expect(list()[0]!.read).toBe(false);
  });

  it('a deleted one goes at once, stays away from a late answer, and comes back when it was not deleted', async () => {
    const s = demoPush();
    const old = await s.mine();
    await loadPush(s);
    const done = deletePushMessage('message-demo-1', s);
    expect(ids()).toBe('023');
    expect(await done).toBe(true);
    await loadPush(failing(s, { mine: async () => old }));
    expect(ids()).toBe('023');
    expect(await deletePushMessage('message-demo-2', failing(s, { deleteMessage: failed }))).toBe(false);
    expect(ids()).toBe('023');
  });

  it('go with the person', async () => {
    await loadPush(demoPush());
    resetPush();
    expect(list()).toEqual([]);
  });
});
