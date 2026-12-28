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
import { MAX_BODY, createPushServer, type ServerDeps } from '../src/server.js';
import { Store } from '../src/store.js';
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
  server = createServer(createPushServer({ allowedPeers: ['127.0.0.1'], validate: async (t) => users[t] ?? null, store, post, live: new LivePost({ store, apns, timeZone: 'Europe/Berlin', now: () => clock }), pictures, apns, watch, now: () => clock, ...over }));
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
    for (const [m, p] of [['GET', 'me'], ['PUT', 'prefs'], ['PUT', 'device'], ['PUT', 'live'], ['DELETE', 'device'], ['POST', 'test'], ['POST', 'action'], ['GET', 'admin']] as const) {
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
