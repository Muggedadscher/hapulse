import { mkdtempSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { LoginRateLimited, type HaUser } from '../../assistant/src/haAuth.js';
import { loadConfig } from '../src/config.js';
import { LivePost } from '../src/livepost.js';
import { Pictures } from '../src/pictures.js';
import { Post } from '../src/post.js';
import { Rules } from '../src/rules.js';
import { MAX_BODY, MAX_MESSAGE, MESSAGES_PER_HOUR, createPushServer, type ServerDeps } from '../src/server.js';
import { MAX_MESSAGES, Store } from '../src/store.js';
import { FakeApns, MIN, NOW, device, entity, house, map } from './helpers.js';

const users: Record<string, HaUser> = { anna: { id: 'u-anna', name: 'Anna', isAdmin: false }, boss: { id: 'u-boss', name: 'Boss', isAdmin: true } };
const REG = { id: 'phone-0001', token: 'AB'.repeat(32), env: 'sandbox', name: 'iPhone von Anna', model: 'iphone', permission: 'allowed', locale: 'de-DE', origin: 'https://haus.example.org/x?y' };

let server: Server | null = null;
let base = '';
let clock = NOW;
let store: Store;
let apns: FakeApns;
let pictures: Pictures;
let rules: Rules;
const wet = house({ entities: map(entity('binary_sensor.w', 'on', { device_class: 'moisture', friendly_name: 'Melder' }), entity('person.a', 'home', { friendly_name: 'Anna S.', user_id: 'u-anna' })) });

async function start(over: Partial<ServerDeps> = {}) {
  clock = NOW;
  store = new Store(mkdtempSync(join(tmpdir(), 'hp-push-')));
  apns = new FakeApns();
  rules = new Rules(store.data.rules);
  pictures = new Pictures(async () => Buffer.from('JPEG'), () => clock);
  const post = new Post({ store, apns, pictures, timeZone: 'Europe/Berlin', now: () => clock });
  const watch = { rules, house: wet, state: { home: 'connected', cameras: 'off' } as const, personName: (id: string) => (id === 'u-anna' ? 'Anna S.' : null) };
  server = createServer(createPushServer({ allowedPeers: ['127.0.0.1'], messageTo: 'u-boss', validate: async (t) => users[t] ?? null, store, post, live: new LivePost({ store, apns, timeZone: 'Europe/Berlin', now: () => clock }), pictures, apns, watch, now: () => clock, ...over }));
  await new Promise<void>((r) => server!.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/push/api/`;
}
afterEach(() => new Promise((r) => (server ? server.close(r) : r(null))));

async function call(who: string | null, method: string, path: string, body?: unknown) {
  const res = await fetch(base + path, { method, headers: who ? { Authorization: `Bearer ${who}` } : {}, ...(body === undefined ? {} : { body: typeof body === 'string' ? body : JSON.stringify(body) }) });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
}

describe('who may', () => {
  it('nobody without a valid sign-in, only from the known address', async () => {
    await start();
    for (const [m, p] of [['GET', 'me'], ['PUT', 'prefs'], ['PUT', 'device'], ['PUT', 'live'], ['DELETE', 'device'], ['POST', 'test'], ['POST', 'message'], ['PUT', 'message'], ['DELETE', 'message'], ['POST', 'action'], ['GET', 'admin']] as const) {
      expect((await call(null, m, p)).status).toBe(401);
      expect((await call('stranger', m, p)).status).toBe(401);
    }
    server!.close();
    await start({ allowedPeers: ['192.0.2.1'] });
    expect((await call('anna', 'GET', 'me')).status).toBe(403);
  });

  it('says when Home Assistant cannot be asked', async () => {
    await start({ validate: async () => { throw new Error('down'); } });
    expect(await call('anna', 'GET', 'me')).toEqual({ status: 503, body: { error: 'home_assistant_unreachable' } });
    server!.close();
    await start({ validate: async () => { throw new LoginRateLimited(); } });
    expect((await call('anna', 'GET', 'me')).status).toBe(429);
  });

  it('the admin page is for admins', async () => {
    await start();
    store.data.devices = [device(), device({ id: 'off-00001', userName: 'Paul', permission: 'denied' })];
    expect((await call('anna', 'GET', 'admin')).status).toBe(403);
    const { body } = await call('boss', 'GET', 'admin');
    expect(body.devices.map((d: { user: string; state: string }) => [d.user, d.state])).toEqual([['Anna', 'active'], ['Paul', 'denied']]);
    expect(body.key).toEqual({ production: true, sandbox: true });
    expect(JSON.stringify(body)).not.toContain('abab');
    apns.answers = [{ state: 'failed', reason: 'InvalidProviderToken' }];
    await call('anna', 'POST', 'test', { id: 'device-0001' });
    expect((await call('boss', 'GET', 'admin')).body.problem).toEqual({ at: NOW, reason: 'InvalidProviderToken' });
    clock += MIN;
    await call('anna', 'POST', 'test', { id: 'device-0001' });
    expect((await call('boss', 'GET', 'admin')).body).toMatchObject({ problem: null, last: { kind: 'test' } });
  });
});

describe('devices and choices', () => {
  it('signs a device in for the person of the token, whatever the body says', async () => {
    await start();
    const r = await call('anna', 'PUT', 'device', { ...REG, userId: 'u-boss' });
    expect(r).toMatchObject({ status: 200, body: { device: { id: REG.id, user: 'Anna', state: 'active' } } });
    expect(store.data.devices[0]).toMatchObject({ userId: 'u-anna', token: 'ab'.repeat(32), env: 'sandbox', origin: 'https://haus.example.org', critical: false });
    expect((await call('anna', 'GET', 'me')).body.devices).toHaveLength(1);
    expect((await call('boss', 'GET', 'me')).body.devices).toHaveLength(0);
  });

  it.each([[{ id: 'a/b' }], [{ token: 'xyz' }], [{ token: '../'.repeat(20) }], [{ permission: 'maybe' }]])('refuses %o', async (bad) => {
    await start();
    expect((await call('anna', 'PUT', 'device', { ...REG, ...bad })).status).toBe(400);
    expect(store.data.devices).toEqual([]);
  });

  it('removes only the own device, an admin any', async () => {
    await start();
    store.data.devices = [device({ userId: 'u-paul' })];
    expect((await call('anna', 'DELETE', 'device', { id: 'device-0001' })).status).toBe(204);
    expect(store.data.devices).toHaveLength(1);
    await call('boss', 'DELETE', 'device', { id: 'device-0001' });
    expect(store.data.devices).toHaveLength(0);
  });

  it('changes single choices per person', async () => {
    await start();
    expect((await call('anna', 'PUT', 'prefs', { person: true })).body.prefs).toMatchObject({ person: true, ring: true });
    expect((await call('anna', 'PUT', 'prefs', { ring: false })).body.prefs).toMatchObject({ person: true, ring: false });
    expect((await call('boss', 'GET', 'me')).body.prefs).toMatchObject({ person: false, ring: true });
  });

  it('refuses broken and huge bodies', async () => {
    await start();
    expect((await call('anna', 'PUT', 'prefs', '{')).status).toBe(400);
    expect((await call('anna', 'PUT', 'prefs', '[]')).status).toBe(400);
    expect((await call('anna', 'PUT', 'prefs', `{"a":"${'x'.repeat(MAX_BODY)}"}`)).status).toBe(413);
  });
});

describe('test and answers', () => {
  it('sends a test to the own device and says why it cannot', async () => {
    await start();
    await call('anna', 'PUT', 'device', REG);
    expect((await call('boss', 'POST', 'test', { id: REG.id })).status).toBe(404);
    expect((await call('anna', 'POST', 'test', { id: REG.id })).body).toEqual({ ok: true });
    expect(JSON.parse(apns.sent[0]!.payload).aps.alert.title).toBe('Mitteilungen kommen an');
    expect((await call('anna', 'POST', 'test', { id: REG.id })).status).toBe(429);
    clock += MIN;
    apns.keys.clear();
    expect((await call('anna', 'POST', 'test', { id: REG.id })).body).toEqual({ ok: false, reason: 'key' });
    clock += MIN;
    store.data.devices[0]!.permission = 'denied';
    expect((await call('anna', 'POST', 'test', { id: REG.id })).body).toEqual({ ok: false, reason: 'denied' });
  });

  it('"Ich kümmere mich" tells everyone who it is', async () => {
    await start();
    store.data.devices = [device({ userId: 'u-paul' })];
    const [danger] = rules.entities({}, wet, NOW);
    expect((await call('anna', 'POST', 'action', { action: 'take', note: danger!.id })).status).toBe(204);
    expect(JSON.parse(apns.sent[0]!.payload).aps.alert.body).toBe('Anna S. kümmert sich darum.');
    expect((await call('anna', 'POST', 'action', { action: 'take', note: 'x' })).status).toBe(404);
    expect((await call('anna', 'POST', 'action', { action: 'unlock' })).status).toBe(400);
  });

  it('"Heute nicht mehr" lasts until midnight', async () => {
    await start();
    await call('anna', 'POST', 'action', { action: 'rain-off-today' });
    expect(new Date(store.data.rainOffUntil['u-anna']!).getHours()).toBe(0);
    expect(store.data.rainOffUntil['u-anna']! - NOW).toBeLessThanOrEqual(24 * 60 * MIN);
  });
});

describe('message to the one who looks after the house', () => {
  const boss = (over = {}) => device({ id: 'boss-00001', userId: 'u-boss', userName: 'Boss', ...over });
  const alert = (i = 0) => JSON.parse(apns.sent[i]!.payload).aps.alert;

  it('reaches only that person, with the name of the one who wrote', async () => {
    await start();
    store.data.devices = [device(), device({ id: 'paul-0001', userId: 'u-paul' }), boss()];
    // whoever the body names as recipient or sender: nobody listens to it
    const r = await call('anna', 'POST', 'message', { text: ' Hallo,\r\nder Akku\u0007 steht. ', to: 'u-paul', from: 'Paul' });
    expect(r).toEqual({ status: 200, body: { ok: true } });
    expect(apns.sent).toHaveLength(1);
    expect(alert()).toEqual({ title: 'Nachricht von Anna S.', body: 'Hallo,\nder Akku steht.' });
  });

  it('goes out even when that person switched everything off', async () => {
    await start();
    store.data.devices = [boss()];
    await call('boss', 'PUT', 'prefs', { ring: false, rain: false, waste: false, person: false, faults: false });
    expect((await call('anna', 'POST', 'message', { text: 'a' })).body).toEqual({ ok: true });
  });

  it('refuses empty and too long words and an unset recipient', async () => {
    await start();
    store.data.devices = [boss()];
    for (const text of [undefined, 5, '', ' \n ']) expect(await call('anna', 'POST', 'message', { text })).toEqual({ status: 400, body: { error: 'no_text' } });
    expect((await call('anna', 'POST', 'message', { text: 'ä'.repeat(MAX_MESSAGE + 1) })).body).toEqual({ error: 'too_long' });
    expect((await call('anna', 'POST', 'message', { text: '😀'.repeat(MAX_MESSAGE) })).body).toEqual({ ok: true });
    server!.close();
    await start({ messageTo: null });
    expect(await call('anna', 'POST', 'message', { text: 'a' })).toEqual({ status: 404, body: { error: 'no_recipient' } });
    expect(apns.sent).toEqual([]);
  });

  it('says why it did not arrive', async () => {
    await start();
    const why = async () => (await call('anna', 'POST', 'message', { text: 'a' })).body;
    expect(await why()).toEqual({ ok: false, reason: 'no_device' });
    store.data.devices = [boss({ permission: 'denied' })];
    expect(await why()).toEqual({ ok: false, reason: 'denied' });
    store.data.devices = [boss()];
    apns.keys.clear();
    expect(await why()).toEqual({ ok: false, reason: 'key' });
    apns.keys.add('production');
    apns.answers = [{ state: 'failed', reason: 'TopicDisallowed' }];
    expect(await why()).toEqual({ ok: false, reason: 'apple' });
    apns.answers = [{ state: 'gone', reason: 'Unregistered' }];
    expect(await why()).toEqual({ ok: false, reason: 'lost' });
  });

  it('limits how many one person sends', async () => {
    await start();
    store.data.devices = [boss()];
    for (let i = 0; i < MESSAGES_PER_HOUR; i++) expect((await call('anna', 'POST', 'message', { text: `${i}` })).status).toBe(200);
    expect((await call('anna', 'POST', 'message', { text: 'x' })).status).toBe(429);
    expect((await call('boss', 'POST', 'message', { text: 'x' })).status).toBe(200);
    clock += 61 * MIN;
    expect((await call('anna', 'POST', 'message', { text: 'x' })).status).toBe(200);
  });
});

describe('messages to read again', () => {
  const boss = () => device({ id: 'boss-00001', userId: 'u-boss', userName: 'Boss' });
  const mine = async (who = 'boss') => (await call(who, 'GET', 'me')).body.messages;

  it('are kept for that person only, newest first, with the id of the notification', async () => {
    await start();
    store.data.devices = [boss(), device()];
    await call('anna', 'POST', 'message', { text: 'eins' });
    clock += MIN;
    await call('boss', 'POST', 'message', { text: 'zwei\nZeilen' });
    const id = JSON.parse(apns.sent[0]!.payload).hp.id;
    expect(await mine()).toEqual([
      { id: expect.any(String), from: 'Boss', text: 'zwei\nZeilen', at: NOW + MIN, read: false },
      { id, from: 'Anna S.', text: 'eins', at: NOW, read: false },
    ]);
    // the sender does not see them, neither can she mark or delete them
    expect(await mine('anna')).toEqual([]);
    expect((await call('anna', 'PUT', 'message', { read: [id] })).status).toBe(204);
    expect((await call('anna', 'DELETE', 'message', { id })).status).toBe(204);
    expect((await mine()).map((m: { read: boolean }) => m.read)).toEqual([false, false]);
  });

  it('are marked as read and deleted by that person, also on disk', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'hp-push-'));
    await start();
    server!.close();
    const kept = new Store(dir);
    await start({ store: kept });
    kept.data.messages = ['a', 'b'].map((id, i) => ({ id, to: 'u-boss', from: 'Anna', text: id, at: i, read: false }));
    expect((await call('boss', 'PUT', 'message', { read: ['a', 'x', 5] })).status).toBe(204);
    expect((await call('boss', 'PUT', 'message', { read: 'a' })).status).toBe(400);
    expect(new Store(dir).messages('u-boss').map((m) => [m.id, m.read])).toEqual([['b', false], ['a', true]]);
    expect((await call('boss', 'DELETE', 'message', { id: 'a' })).status).toBe(204);
    expect((await call('boss', 'DELETE', 'message', { id: 'a' })).status).toBe(204);
    expect((await call('boss', 'DELETE', 'message', {})).status).toBe(204);
    expect(new Store(dir).messages('u-boss').map((m) => m.id)).toEqual(['b']);
  });

  it('are not kept when no device got them', async () => {
    await start();
    store.data.devices = [boss()];
    apns.answers = [{ state: 'failed', reason: 'TopicDisallowed' }];
    expect((await call('anna', 'POST', 'message', { text: 'a' })).body.ok).toBe(false);
    expect(store.data.messages).toEqual([]);
  });

  it('only the newest stay, and a failed one costs no old one', async () => {
    await start();
    store.data.devices = [boss()];
    const old = (to: string, i: number) => ({ id: `${to}-${i}`, to, from: 'Anna', text: 'x', at: i, read: true });
    store.data.messages = [old('u-paul', 0), ...Array.from({ length: MAX_MESSAGES }, (_, i) => old('u-boss', i))];
    apns.answers = [{ state: 'failed', reason: 'TopicDisallowed' }];
    await call('anna', 'POST', 'message', { text: 'a' });
    expect(store.messages('u-boss').at(-1)!.id).toBe('u-boss-0');
    await call('anna', 'POST', 'message', { text: 'b' });
    expect(store.messages('u-boss')).toHaveLength(MAX_MESSAGES);
    expect([store.messages('u-boss')[0]!.text, store.messages('u-boss').at(-1)!.id, store.messages('u-paul').length]).toEqual(['b', 'u-boss-1', 1]);
  });
});

describe('pictures', () => {
  it('only with the address from the notification', async () => {
    await start();
    const id = pictures.add({ id: 'n', kind: 'ring', level: 'active', title: { key: 'x' }, body: { key: 'x' }, data: { at: NOW }, picture: { type: 'snapshot', cameraId: '1', live: true }, ttlSec: 1 })!;
    for (const p of [id, `${id}/live`]) {
      const res = await fetch(`${base}picture/${p}`);
      expect([res.status, res.headers.get('content-type'), res.headers.get('x-taken-at'), res.headers.get('cache-control')]).toEqual([200, 'image/jpeg', String(NOW), 'no-store']);
      expect(await res.text()).toBe('JPEG');
    }
    for (const p of ['', 'x', 'A'.repeat(24), `${id}/other`, '..%2Fadmin']) expect((await fetch(`${base}picture/${p}`)).status).toBe(404);
  });
});

describe('settings', () => {
  const ENV = { HA_URL: 'http://192.0.2.10:8123/', HA_TOKEN: 't' };
  it('runs without a key and names what is wrong', () => {
    expect(loadConfig(ENV)).toMatchObject({ haUrl: 'http://192.0.2.10:8123', keys: {}, sentinel: null, port: 8788, timeZone: 'Europe/Berlin' });
    expect(loadConfig(ENV).messageTo).toBeNull();
    expect(loadConfig({ ...ENV, PUSH_MESSAGE_TO: 'a1'.repeat(16) }).messageTo).toBe('a1'.repeat(16));
    expect(() => loadConfig({ ...ENV, PUSH_MESSAGE_TO: 'Jannick' })).toThrow('PUSH_MESSAGE_TO');
    expect(() => loadConfig({ HA_TOKEN: 't' })).toThrow('HA_URL');
    expect(() => loadConfig({ ...ENV, PUSH_TIME_ZONE: 'Mars' })).toThrow('PUSH_TIME_ZONE');
    const read = () => '-----BEGIN PRIVATE KEY-----';
    expect(() => loadConfig({ ...ENV, APNS_KEY_FILE: '/k' }, read)).toThrow('APNS_KEY_ID');
    expect(loadConfig({ ...ENV, APNS_SANDBOX_KEY_FILE: '/k', APNS_SANDBOX_KEY_ID: 'ABCDEFGHIJ', APNS_TEAM_ID: 'ABCDEFGHIJ' }, read).keys).toHaveProperty('sandbox');
  });
});

describe('Live Activities', () => {
  it('takes the addresses of the own device only', async () => {
    await start();
    await call('anna', 'PUT', 'device', REG);
    const token = 'EF'.repeat(40);
    expect((await call('anna', 'PUT', 'live', { id: REG.id, start: token })).status).toBe(204);
    expect((await call('anna', 'PUT', 'live', { id: REG.id, card: 'oven-1a-2b', token })).status).toBe(204);
    expect(store.data.liveDevices[REG.id]!.start).toBe(token.toLowerCase());
    expect((await call('boss', 'PUT', 'live', { id: REG.id, start: '' })).status).toBe(404);
    expect((await call('anna', 'PUT', 'live', { id: REG.id, start: 'nope' })).body).toEqual({ error: 'bad_token' });
    expect((await call('anna', 'PUT', 'live', { id: REG.id, card: '../x', token })).body).toEqual({ error: 'bad_card' });
    await call('anna', 'DELETE', 'device', { id: REG.id });
    expect(store.data.liveDevices).toEqual({});
  });
});
