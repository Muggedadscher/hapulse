import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { HassEntityMap } from '@hapulse/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { HouseWatch, type HaLink } from '../src/house.js';
import type { Note } from '../src/note.js';
import { Store } from '../src/store.js';
import { MIN, NOW, device, entity, map, registries } from './helpers.js';

/** Home Assistant as the service sees it. */
class FakeHa implements HaLink {
  entities: (e: HassEntityMap) => void = () => {};
  status: (s: 'connected' | 'connecting' | 'disconnected') => void = () => {};
  settings: (doc: never) => void = () => {};
  forecasts: string[] = [];
  closed = 0;
  doc: unknown = null;
  reg = registries({ 'binary_sensor.rauch': 'Küche' });
  subscribeEntities = ((cb: (e: HassEntityMap) => void) => ((this.entities = cb), () => {})) as HaLink['subscribeEntities'];
  fetchRegistries = async () => this.reg;
  onStatus = ((cb: never) => ((this.status = cb), () => {})) as HaLink['onStatus'];
  subscribeSystemData = ((_k: string, cb: (v: never) => void) => ((this.settings = cb), cb(this.doc as never), () => {})) as HaLink['subscribeSystemData'];
  subscribeWeatherForecast = ((id: string) => (this.forecasts.push(id), () => {})) as unknown as HaLink['subscribeWeatherForecast'];
  dropIfDead = async () => false;
  close = () => void this.closed++;
}

let clock = NOW;
let sent: Note[];
let ha: FakeHa;
let store: Store;
const urls: string[] = [];
let answer: (url: string) => Response;

function watch() {
  store = new Store(mkdtempSync(join(tmpdir(), 'hp-push-')));
  store.data.devices = [device()];
  return new HouseWatch({ store, send: (n) => sent.push(...n), now: () => clock });
}
beforeEach(() => {
  clock = NOW;
  sent = [];
  urls.length = 0;
  ha = new FakeHa();
  answer = () => Response.json([]);
  vi.stubGlobal('fetch', async (u: string | URL) => (urls.push(String(u)), answer(String(u))));
});
afterEach(() => vi.unstubAllGlobals());

const ovenReg = {
  areas: [], devices: [{ id: 'd1', name: 'Ofen', area_id: null }],
  entities: [['sensor.z', 'operation_state'], ['sensor.t', 'oven_current_cavity_temperature']].map(([entity_id, translation_key]) => ({ entity_id, translation_key, platform: 'home_connect', device_id: 'd1', area_id: null })),
} as never;

const smoke = (s: string) => entity('binary_sensor.rauch', s, { device_class: 'smoke', friendly_name: 'Melder' });

describe('house', () => {
  it('tells the Live Activities about a change at once, and on every tick for what failed', async () => {
    let calls = 0;
    store = new Store(mkdtempSync(join(tmpdir(), 'hp-push-')));
    const w = new HouseWatch({ store, send: () => {}, live: () => void calls++, now: () => clock });
    ha.reg = ovenReg;
    await w.start(ha);
    ha.entities(map(entity('sensor.z', 'run'), entity('sensor.t', '20')));
    expect(calls).toBe(1);
    expect(store.data.live.cards).toHaveLength(1);
    ha.entities(map(entity('sensor.z', 'run'), entity('sensor.t', '20')));
    expect(calls).toBe(1);
    await w.tick();
    expect(calls).toBe(2);
    w.stop();
  });

  it('names the room of a danger found right after the start', async () => {
    const w = watch();
    await w.start(ha);
    ha.entities(map(smoke('on')));
    expect(sent).toHaveLength(1);
    expect(sent[0]!.title).toEqual({ key: 'push.smoke.room', vars: { room: 'Küche' } });
    w.stop();
    expect(ha.closed).toBe(1);
  });

  it('judges nothing by old states while Home Assistant is away', async () => {
    const w = watch();
    await w.start(ha);
    ha.entities(map(entity('binary_sensor.f', 'on', { device_class: 'problem', friendly_name: 'F' })));
    ha.status('connecting');
    expect(w.state.home).toBe('connecting');
    clock += 20 * MIN;
    await w.tick();
    expect(sent).toHaveLength(0);
    ha.status('connected');
    await w.tick();
    expect(sent).toHaveLength(1);
    w.stop();
  });

  it('takes Sentinel from the shared settings, keeps the token out of errors, polls persons only on demand', async () => {
    ha.doc = { settings: { customization: { scryptedUrl: 'https://nvr.example.org' } }, secrets: { scryptedToken: 'geheim' } };
    const w = watch();
    await w.start(ha);
    expect(w.state.cameras).not.toBe('off');
    expect(urls.some((u) => u.includes('api/cameras'))).toBe(true);
    ha.entities({});
    await w.tick();
    expect(urls.some((u) => u.includes('recent-events'))).toBe(false);
    store.data.prefs['u-anna'] = { ...store.prefs('u-anna'), person: true };
    await w.tick();
    expect(urls.some((u) => u.includes('recent-events'))).toBe(true);
    const what = { type: 'snapshot', cameraId: '33', live: true } as const;
    answer = () => new Response('x', { status: 500 });
    await expect(w.loadPicture(what)).rejects.toThrow('status 500');
    answer = () => { throw new TypeError(`fetch failed ${urls.at(-1)}`); };
    await expect(w.loadPicture(what)).rejects.toThrow(/^Sentinel not reachable$/);
    answer = () => new Response('<html>', { headers: { 'content-type': 'text/html' } });
    await expect(w.loadPicture(what)).rejects.toThrow('no picture');
    answer = () => new Response('JPEG', { headers: { 'content-type': 'image/jpeg' } });
    expect((await w.loadPicture(what)).toString()).toBe('JPEG');
    w.stop();
  });

  it('subscribes the forecast once and again when it has gone silent', async () => {
    const w = watch();
    await w.start(ha);
    const weather = map(entity('weather.home', 'sunny', { supported_features: 2 }));
    ha.entities(weather);
    ha.entities({ ...weather });
    expect(ha.forecasts).toEqual(['weather.home']);
    clock += 4 * 60 * MIN;
    await w.tick();
    expect(ha.forecasts).toEqual(['weather.home', 'weather.home']);
    w.stop();
  });
});
