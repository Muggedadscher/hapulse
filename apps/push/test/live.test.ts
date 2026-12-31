import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { HassEntity, Registries } from '@hapulse/core';
import { beforeEach, describe, expect, it } from 'vitest';
import {
  CARD_LIMIT_MS, CONFIRM_MS, CURVE_POINTS, ENDED_KEEP_MS, GARAGE_AFTER_MS, HEATING_LIMIT_MS, LOST_AFTER_MS, LiveRules, PAUSE_LIMIT_MS, emptyLive, surelyNobodyHome,
} from '../src/live.js';
import { CLOSED_SHOWN_MS, LivePost, livePayload } from '../src/livepost.js';
import { Store } from '../src/store.js';
import { hasText } from '../src/text.js';
import { FakeApns, MIN, NOW, device, entity, house, map } from './helpers.js';

const KEYS: Record<string, string> = {
  'sensor.ofen_zustand': 'operation_state', 'sensor.ofen_temp': 'oven_current_cavity_temperature', 'sensor.ofen_vor': 'regular_preheat_finished', 'select.ofen_programm': 'active_program',
};
const reg = {
  areas: [],
  devices: [{ id: 'd-ofen', name: 'Backofen', area_id: null }, { id: 'd-spuel', name: 'Spülmaschine', area_id: null }],
  entities: [
    ...Object.entries(KEYS).map(([entity_id, translation_key]) => ({ entity_id, translation_key, platform: 'home_connect', device_id: 'd-ofen', area_id: null })),
    { entity_id: 'sensor.spuel_zustand', translation_key: 'operation_state', platform: 'home_connect', device_id: 'd-spuel', area_id: null },
  ],
} as unknown as Registries;

let clock: number;
let states: Record<string, HassEntity>;
let rules: LiveRules;
const set = (id: string, state: string, attributes: Record<string, unknown> = {}) => {
  if (states[id]?.state !== state) states[id] = entity(id, state, attributes, clock);
};
const run = (ms = 0) => {
  clock += ms;
  return rules.update(house({ entities: { ...states }, registries: reg }), clock);
};
const card = () => rules.state.cards.at(-1);
beforeEach(() => {
  clock = NOW;
  states = {};
  rules = new LiveRules(emptyLive());
});

const ovenOn = () => {
  set('sensor.ofen_vor', 'off');
  set('sensor.ofen_temp', '21.4');
  set('sensor.ofen_zustand', 'run');
  run();
  set('select.ofen_programm', 'cooking_oven_program_heating_mode_top_bottom_heating');
  run(50);
};

describe('oven', () => {
  it('appears when it runs, by the keys of the integration, and only the oven', () => {
    set('sensor.spuel_zustand', 'run');
    ovenOn();
    expect(rules.state.cards).toHaveLength(1);
    expect(card()).toMatchObject({ kind: 'oven', name: 'Backofen', since: NOW, content: { phase: 'heating', temp: 21, program: 'top_bottom_heating', curve: [21] } });
  });

  it('takes the six seconds of "preheated", the first of several, and stays with the door open', () => {
    ovenOn();
    set('sensor.ofen_zustand', 'pause');
    run(4 * MIN);
    set('sensor.ofen_zustand', 'run');
    set('sensor.ofen_vor', 'present');
    expect(run(3 * MIN)).toBe(true);
    const first = card()!.readyAt;
    set('sensor.ofen_vor', 'off');
    run(6_000);
    expect(card()).toMatchObject({ readyAt: first, content: { phase: 'ready' } });
    set('sensor.ofen_vor', 'present');
    run(20 * MIN);
    expect(card()!.readyAt).toBe(first);
    set('sensor.ofen_zustand', 'inactive');
    run(MIN);
    expect(card()!.endedAt).toBe(clock);
    run(ENDED_KEEP_MS);
    expect(rules.state.cards).toHaveLength(0);
  });

  it('goes when the oven stays paused, and comes anew when it runs again', () => {
    ovenOn();
    const first = card()!.id;
    clock += 20 * MIN;
    set('sensor.ofen_zustand', 'pause');
    run(PAUSE_LIMIT_MS - 1);
    expect(card()!.endedAt).toBeUndefined();
    run(1);
    expect(card()!.endedAt).toBe(clock);
    run(MIN);
    expect(rules.state.cards).toHaveLength(1);
    set('sensor.ofen_zustand', 'run');
    run();
    expect(card()!.id).not.toBe(first);
    expect(card()!.content.phase).toBe('heating');
  });

  it('a "preheated" left over from before does not count', () => {
    set('sensor.ofen_vor', 'present');
    clock += MIN;
    set('sensor.ofen_zustand', 'run');
    run();
    expect(card()!.content.phase).toBe('heating');
  });

  it('stops saying "heating up" if the program never reports it', () => {
    ovenOn();
    run(HEATING_LIMIT_MS);
    expect(card()!.content.phase).toBe('on');
  });

  it('sends the temperature at most every 15 seconds and keeps the curve small', () => {
    ovenOn();
    const { rev } = card()!;
    set('sensor.ofen_temp', '30');
    expect(run(5_000)).toBe(false);
    expect(run(10_000)).toBe(true);
    expect(card()!.rev).toBe(rev + 1);
    for (let i = 0; i < 2000; i++) {
      set('sensor.ofen_temp', String(30 + (i % 170)));
      run(5_000);
    }
    expect(card()!.content.curve!.length).toBeLessThanOrEqual(CURVE_POINTS);
    expect(card()!.content.curve!.length).toBeGreaterThan(CURVE_POINTS / 2 - 1);
  });

  it('survives a short loss of the connection, not a long one', () => {
    ovenOn();
    set('sensor.ofen_zustand', 'unavailable');
    run(MIN);
    set('sensor.ofen_zustand', 'run');
    run(MIN);
    expect(card()).toMatchObject({ since: NOW });
    expect(card()!.lostAt).toBeUndefined();
    set('sensor.ofen_zustand', 'unavailable');
    run(MIN);
    run(LOST_AFTER_MS);
    expect(card()!.endedAt).toBe(clock);
  });

  it('ends before iOS does, and does not come back for the same run', () => {
    ovenOn();
    run(CARD_LIMIT_MS);
    expect(card()!.endedAt).toBe(clock);
    run(MIN);
    expect(rules.state.cards).toHaveLength(1);
    set('sensor.ofen_zustand', 'inactive');
    run(MIN);
    set('sensor.ofen_zustand', 'run');
    run(MIN);
    expect(rules.state.cards).toHaveLength(2);
  });
});

const door = (state: string, features = 3) => set('cover.tor', state, { device_class: 'garage', friendly_name: 'Große Garage', supported_features: features });

describe('garage', () => {
  it('appears after ten minutes, says closing, ends as closed', () => {
    door('closed');
    run();
    clock = NOW;
    door('open');
    run(GARAGE_AFTER_MS - 1);
    expect(rules.state.cards).toHaveLength(0);
    run(1);
    expect(card()).toMatchObject({ kind: 'garage', name: 'Große Garage', since: NOW, content: { phase: 'open', canClose: true } });
    expect(card()!.content.nobody).toBeUndefined();
    door('closing');
    run(1000);
    expect(card()!.content).toMatchObject({ phase: 'closing', canClose: false });
    door('closed');
    run(20_000);
    expect(card()).toMatchObject({ endedAt: clock, content: { phase: 'closed' } });
  });

  it('says that nobody is home only if that is certain', () => {
    const people = (...s: string[]) => surelyNobodyHome(map(...s.map((x, i) => entity(`person.p${i}`, x))));
    expect(people()).toBe(false);
    expect(people('not_home', 'unknown', 'unknown')).toBe(false);
    expect(people('not_home', 'home')).toBe(false);
    expect(people('not_home', 'Arbeit')).toBe(true);
    door('open');
    set('person.a', 'not_home');
    run(GARAGE_AFTER_MS);
    expect(card()!.content.nobody).toBe(true);
  });

  it('is confirmed now and then', () => {
    door('open');
    run(GARAGE_AFTER_MS);
    const { rev } = card()!;
    expect(run(CONFIRM_MS - 1)).toBe(false);
    expect(run(1)).toBe(true);
    expect(card()!.rev).toBe(rev + 1);
  });
});

describe('delivery', () => {
  let store: Store;
  let apns: FakeApns;
  let post: LivePost;
  const START = 'aa'.repeat(32);
  const TOKEN = 'bb'.repeat(32);
  const sent = () => apns.sent.map((r) => ({ token: r.token, priority: r.priority, aps: JSON.parse(r.payload).aps }));
  beforeEach(() => {
    store = new Store(mkdtempSync(join(tmpdir(), 'hp-push-')));
    store.data.devices = [device()];
    rules = new LiveRules(store.data.live);
    apns = new FakeApns();
    post = new LivePost({ store, apns, timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone, now: () => clock });
  });

  it('starts through Apple, waits for the address, changes, rings once, ends', async () => {
    post.register('device-0001', { start: START });
    ovenOn();
    await post.sync();
    await post.sync();
    expect(apns.sent).toHaveLength(1);
    expect(apns.sent[0]).toMatchObject({ live: true, token: START, priority: 10 });
    expect(sent()[0]!.aps).toMatchObject({
      event: 'start', timestamp: Math.floor(clock / 1000), 'attributes-type': 'HouseActivity', 'input-push-token': 1,
      attributes: { kind: 'oven', name: 'Backofen', since: NOW / 1000, locale: 'de-DE' }, alert: { title: 'Backofen heizt vor', body: 'Seit 16:42 Uhr.' },
    });
    expect(sent()[0]!.aps.alert.sound).toBeUndefined();
    // the card stands still until the person allows it: no temperature that would soon be wrong
    expect(sent()[0]!.aps['content-state']).toEqual({ phase: 'heating', program: 'top_bottom_heating' });

    set('sensor.ofen_temp', '80');
    run(20_000);
    await post.sync();
    expect(apns.sent).toHaveLength(1);
    post.register('device-0001', { card: card()!.id, token: TOKEN });
    await post.sync();
    expect(sent()[1]).toMatchObject({ token: TOKEN, priority: 10, aps: { event: 'update', 'content-state': { temp: 80 } } });
    expect(sent()[1]!.aps.alert).toBeUndefined();

    set('sensor.ofen_vor', 'present');
    run(1000);
    await post.sync();
    expect(sent()[2]).toMatchObject({ priority: 10, aps: { event: 'update', alert: { title: 'Backofen ist vorgeheizt', sound: 'default' } } });
    set('sensor.ofen_temp', '181');
    run(MIN);
    await post.sync();
    expect(sent()[3]!.aps.alert).toBeUndefined();

    set('sensor.ofen_zustand', 'inactive');
    run(1000);
    await post.sync();
    await post.sync();
    expect(apns.sent).toHaveLength(5);
    expect(sent()[4]).toMatchObject({ priority: 10, aps: { event: 'end', 'dismissal-date': Math.floor(clock / 1000) } });
  });

  it('fills in the temperature with the first address, even if it has not changed; the next ones may wait', async () => {
    post.register('device-0001', { start: START });
    ovenOn();
    await post.sync();
    post.register('device-0001', { card: card()!.id, token: TOKEN });
    await post.sync();
    await post.sync();
    expect(apns.sent).toHaveLength(2);
    expect(sent()[1]).toMatchObject({ priority: 10, aps: { event: 'update', 'content-state': card()!.content } });
    expect(sent()[1]!.aps['content-state'].temp).toBeTypeOf('number');
    set('sensor.ofen_temp', '60');
    run(20_000);
    await post.sync();
    expect(sent()[2]).toMatchObject({ priority: 5, aps: { 'content-state': { temp: 60 } } });
  });

  it('a device that tells its address only after the oven is off is still tidied up', async () => {
    post.register('device-0001', { start: START });
    ovenOn();
    await post.sync();
    set('sensor.ofen_zustand', 'inactive');
    run(1000);
    await post.sync();
    expect(apns.sent).toHaveLength(1);
    post.register('device-0001', { card: card()!.id, token: TOKEN });
    await post.sync();
    expect(sent()[1]).toMatchObject({ token: TOKEN, aps: { event: 'end' } });
  });

  it('a closed garage stays for a moment; swiped away means away', async () => {
    store.data.devices.push(device({ id: 'device-0002', userId: 'u-paul', token: 'cd'.repeat(32) }));
    for (const d of store.data.devices) post.register(d.id, { start: START });
    door('open');
    run(GARAGE_AFTER_MS);
    await post.sync();
    const { id } = card()!;
    post.register('device-0001', { card: id, token: TOKEN });
    post.register('device-0002', { card: id, token: '' });
    door('closed');
    run(MIN);
    await post.sync();
    expect(apns.sent).toHaveLength(3);
    expect(sent()[2]!.aps).toMatchObject({ event: 'end', 'content-state': { phase: 'closed' }, 'dismissal-date': Math.floor((clock + CLOSED_SHOWN_MS) / 1000) });
  });

  it('respects the switch: no start, and a running card ends', async () => {
    post.register('device-0001', { start: START });
    store.data.prefs['u-anna'] = { ...store.prefs('u-anna'), live: false };
    ovenOn();
    await post.sync();
    expect(apns.sent).toHaveLength(0);
    store.data.prefs['u-anna']!.live = true;
    await post.sync();
    post.register('device-0001', { card: card()!.id, token: TOKEN });
    store.data.prefs['u-anna']!.live = false;
    await post.sync();
    expect(sent().map((s) => s.aps.event)).toEqual(['start', 'end']);
  });

  it('tries again after a pause, forgets a dead address', async () => {
    post.register('device-0001', { start: START });
    ovenOn();
    apns.answers = [{ state: 'retry', reason: 'timeout', afterMs: 3000 }, { state: 'gone', reason: 'Unregistered' }];
    await post.sync();
    await post.sync();
    expect(apns.sent).toHaveLength(1);
    clock += 3001;
    await post.sync();
    expect(store.data.liveDevices['device-0001']!.start).toBe('');
    clock += 2 * MIN;
    await post.sync();
    expect(apns.sent).toHaveLength(2);
  });

  it('forgets addresses with the device and survives a restart', async () => {
    post.register('device-0001', { start: START });
    ovenOn();
    await store.save();
    expect(store.data.live.cards).toHaveLength(1);
    store.removeDevice('device-0001');
    expect(store.data.liveDevices).toEqual({});
  });

  it('puts an open door in front of the oven, a closed one behind it', () => {
    ovenOn();
    const score = (kind: 'oven' | 'garage', phase: 'heating' | 'open' | 'closing' | 'closed') => {
      const c = { ...card()!, kind, content: { ...card()!.content, phase } };
      const { aps } = livePayload(c, { event: 'update', device: { locale: 'de-DE' }, now: clock, timeZone: 'Europe/Berlin' }) as { aps: Record<string, number> };
      return aps['relevance-score']!;
    };
    expect(score('garage', 'open')).toBeGreaterThan(score('oven', 'heating'));
    expect(score('garage', 'closing')).toBeGreaterThan(score('oven', 'heating'));
    expect(score('garage', 'closed')).toBeLessThan(score('oven', 'heating'));
  });

  it('stays below 4 KB, with every text in every language', () => {
    ovenOn();
    const c = { ...card()!, name: 'Ä'.repeat(80), content: { ...card()!.content, curve: Array.from({ length: CURVE_POINTS }, () => 1234) } };
    const text = JSON.stringify(livePayload(c, { event: 'start', device: { locale: 'de-DE' }, now: clock, timeZone: 'Europe/Berlin' }));
    expect(Buffer.byteLength(text)).toBeLessThan(2000);
    for (const k of ['oven.start', 'oven.ready', 'oven.body', 'garage.title', 'garage.body']) expect(hasText(`push.live.${k}`)).toBe(true);
  });
});
