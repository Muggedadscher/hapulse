import type { DoorbellConfig, WeatherForecast } from '@hapulse/core';
import type { SentinelCamera, SentinelRecentEvent } from '@sentinel-nvr/web/api';
import { describe, expect, it } from 'vitest';
import { FAULT_AFTER_MS, OVER_AFTER_MS, Rules, emptyState, nobodyHome, personOf } from '../src/rules.js';
import { renderText } from '../src/text.js';
import type { Note } from '../src/note.js';
import { HOUR, MIN, NOW, entity, house, map, registries } from './helpers.js';

const TZ = Intl.DateTimeFormat().resolvedOptions().timeZone;
const words = (n: Note | null | undefined) => (n ? [renderText(n.title, 'de-DE', TZ), renderText(n.body, 'de-DE', TZ)] : null);
const rules = () => new Rules(emptyState());

const BELL = { id: 'bell-1', entityId: 'binary_sensor.klingel', name: 'Klingel Haustür', cameraId: '33', lockEntity: 'lock.haustuer', quickReplyEntity: 'select.antwort' } as unknown as DoorbellConfig;
const door = (state: string, at = NOW, user: string | null = null) => entity('lock.haustuer', state, { friendly_name: 'Haustür' }, at, user);
const reply = entity('select.antwort', 'off', { options: ['off', 'Komme gleich', 'Paket bitte abstellen'] });
const paul = entity('person.paul', 'home', { friendly_name: 'Paul', user_id: 'u-paul' });
const bellOn = (at = NOW) => entity(BELL.entityId, 'on', {}, at);
const bellOff = (at = NOW) => entity(BELL.entityId, 'off', {}, at);

describe('ring', () => {
  const before = map(bellOff(), door('locked'), reply, paul);

  it('reports a ring once, with camera, lock and replies', () => {
    const r = rules();
    const next = { ...before, ...map(bellOn()) };
    const [note, ...rest] = r.entities(before, house({ entities: next, doorbells: [BELL] }), NOW);
    expect(rest).toEqual([]);
    expect(words(note)).toEqual(['Klingel Haustür', 'Es klingelt.']);
    expect(note).toMatchObject({ kind: 'ring', level: 'time-sensitive', picture: { type: 'snapshot', cameraId: '33', live: true } });
    expect(note!.data).toMatchObject({ cameraId: '33', lockEntity: 'lock.haustuer', replyEntity: 'select.antwort' });
    expect(note!.data.replies).toContain('Komme gleich');
    expect(note!.id.length).toBeLessThanOrEqual(64);
  });

  it('is silent on the first states after a start and on a second press at once', () => {
    const r = rules();
    const on = { ...before, ...map(bellOn()) };
    expect(r.entities({}, house({ entities: on, doorbells: [BELL] }), NOW)).toEqual([]);
    expect(r.entities(before, house({ entities: on, doorbells: [BELL] }), NOW)).toHaveLength(1);
    const again = { ...before, ...map(bellOn(NOW + 2_000)) };
    expect(r.entities(before, house({ entities: again, doorbells: [BELL] }), NOW + 2_000)).toEqual([]);
  });

  it('says in the same notification who opened, silently and once', () => {
    const r = rules();
    const on = { ...before, ...map(bellOn()) };
    const [ring] = r.entities(before, house({ entities: on, doorbells: [BELL] }), NOW);
    const open = { ...on, ...map(door('unlocked', NOW + MIN, 'u-paul')) };
    const [note] = r.entities(on, house({ entities: open, doorbells: [BELL] }), NOW + MIN);
    expect(note).toMatchObject({ id: ring!.id, level: 'passive', data: { done: true } });
    expect(words(note)![1]).toBe('Paul hat geöffnet, 16:43 Uhr.');
    const shut = { ...open, ...map(door('locked', NOW + 2 * MIN)) };
    r.entities(open, house({ entities: shut, doorbells: [BELL] }), NOW + 2 * MIN);
    expect(r.entities(shut, house({ entities: open, doorbells: [BELL] }), NOW + 3 * MIN)).toEqual([]);
  });

  it('does not name anyone if the opener is unknown, and ignores a door opened without a ring', () => {
    const r = rules();
    const open = { ...before, ...map(door('unlocked', NOW)) };
    expect(r.entities(before, house({ entities: open, doorbells: [BELL] }), NOW)).toEqual([]);
    const on = { ...before, ...map(bellOn()) };
    r.entities(before, house({ entities: on, doorbells: [BELL] }), NOW);
    const [note] = r.entities(on, house({ entities: { ...on, ...map(door('unlocked', NOW)) }, doorbells: [BELL] }), NOW);
    expect(words(note)![1]).toBe('Geöffnet, 16:42 Uhr.');
  });
});

describe('danger', () => {
  const wet = (state: string, at = NOW) => entity('binary_sensor.wasser', state, { device_class: 'moisture', friendly_name: 'Wassermelder' }, at);
  const dry = entity('binary_sensor.bad', 'off', { device_class: 'moisture', friendly_name: 'Bad Melder' });
  const reg = registries({ 'binary_sensor.wasser': 'Waschküche', 'binary_sensor.bad': 'Neues Bad' });

  it('reports water with its room and the dry rooms, loud', () => {
    const [note] = rules().entities(map(wet('off'), dry), house({ entities: map(wet('on'), dry), registries: reg }), NOW);
    expect(words(note)).toEqual(['Wasser: Waschküche', 'Wassermelder meldet Nässe.']);
    expect(note).toMatchObject({ kind: 'leak', level: 'critical', data: { room: 'Waschküche', dry: ['Neues Bad'] } });
  });

  it('reports a danger that is already there after a start, but not twice across a restart', () => {
    const state = emptyState();
    const h = house({ entities: map(wet('on')), registries: reg });
    expect(new Rules(state).entities({}, h, NOW)).toHaveLength(1);
    expect(new Rules(JSON.parse(JSON.stringify(state))).entities({}, h, NOW + HOUR)).toEqual([]);
  });

  it('is over only after a quiet minute; a flicker stays one danger, unreachable is not over', () => {
    const r = rules();
    const on = map(wet('on'));
    const [first] = r.entities({}, house({ entities: on, registries: reg }), NOW);
    const gone = map(wet('unavailable', NOW + MIN));
    r.entities(on, house({ entities: gone, registries: reg }), NOW + MIN);
    expect(r.tick(house({ entities: gone, registries: reg }), NOW + HOUR)).toEqual([]);
    const off = map(wet('off', NOW + 2 * MIN));
    r.entities(gone, house({ entities: off, registries: reg }), NOW + 2 * MIN);
    expect(r.tick(house({ entities: off, registries: reg }), NOW + 2 * MIN + 10_000)).toEqual([]);
    const onAgain = map(wet('on', NOW + 2 * MIN + 20_000));
    expect(r.entities(off, house({ entities: onAgain, registries: reg }), NOW + 2 * MIN + 20_000)).toEqual([]);
    expect(r.tick(house({ entities: onAgain, registries: reg }), NOW + 10 * MIN)).toEqual([]);
    const off2 = map(wet('off', NOW + 11 * MIN));
    r.entities(onAgain, house({ entities: off2, registries: reg }), NOW + 11 * MIN);
    const [over] = r.tick(house({ entities: off2, registries: reg }), NOW + 11 * MIN + OVER_AFTER_MS);
    expect(over).toMatchObject({ id: first!.id, level: 'passive', data: { done: true } });
    expect(words(over)![1]).toBe('Vorbei seit 16:53 Uhr.');
    // a new danger is a new notification
    expect(r.entities(off2, house({ entities: map(wet('on', NOW + HOUR)), registries: reg }), NOW + HOUR)[0]!.id).not.toBe(first!.id);
  });

  it('names who takes care of it, and refuses once it is over', () => {
    const r = rules();
    const h = house({ entities: map(wet('on')), registries: reg });
    const [first] = r.entities({}, h, NOW);
    expect(words(r.take(first!.id, 'Paul', h))![1]).toBe('Paul kümmert sich darum.');
    expect(r.take('leak-unknown', 'Paul', h)).toBeNull();
    const off = house({ entities: map(wet('off', NOW + MIN)), registries: reg });
    r.entities(h.entities, off, NOW + MIN);
    expect(r.take(first!.id, 'Paul', off)).toBeNull();
  });

  it.each([
    ['smoke', 'smoke', 'Rauch erkannt'],
    ['gas', 'gas', 'Gas erkannt'],
    ['carbon_monoxide', 'gas', 'Gas erkannt'],
  ])('%s without a room', (cls, kind, title) => {
    const e = entity('binary_sensor.x', 'on', { device_class: cls, friendly_name: 'Melder' });
    // hidden in HAPulse makes no difference
    const [note] = rules().entities({}, house({ entities: map(e), hidden: new Set(['binary_sensor.x']) }), NOW);
    expect(note!.kind).toBe(kind);
    expect(words(note)![0]).toBe(title);
  });

  it('reports an alarm panel only when it is triggered', () => {
    const r = rules();
    const armed = map(entity('alarm_control_panel.haus', 'armed_away', { friendly_name: 'Haus' }));
    expect(r.entities({}, house({ entities: armed }), NOW)).toEqual([]);
    const [note] = r.entities(armed, house({ entities: map(entity('alarm_control_panel.haus', 'triggered', { friendly_name: 'Haus' })) }), NOW);
    expect(note).toMatchObject({ kind: 'alarm', level: 'critical' });
  });
});

describe('faults', () => {
  const f = (state: string, at: number) => entity('binary_sensor.speicher_fault', state, { device_class: 'problem', friendly_name: 'Speicher Fault' }, at);
  const reg = registries({}, { 'binary_sensor.speicher_fault': 'Batteriespeicher' });

  it('waits ten minutes, names the device, and says when it is fine again', () => {
    const r = rules();
    const h = house({ entities: map(f('on', NOW)), registries: reg });
    expect(r.tick(h, NOW + FAULT_AFTER_MS - 1)).toEqual([]);
    const [note] = r.tick(h, NOW + FAULT_AFTER_MS);
    expect(words(note)).toEqual(['Batteriespeicher meldet eine Störung', 'Seit 16:42 Uhr.']);
    expect(r.tick(h, NOW + HOUR)).toEqual([]);
    expect(r.tick(house({ entities: map(f('unavailable', NOW + HOUR)), registries: reg }), NOW + HOUR)).toEqual([]);
    const [over] = r.tick(house({ entities: map(f('off', NOW + HOUR)), registries: reg }), NOW + HOUR);
    expect(over).toMatchObject({ id: note!.id, level: 'passive' });
    expect(words(over)![1]).toBe('Wieder in Ordnung seit 17:42 Uhr.');
  });

  it('leaves out hidden sensors', () => {
    expect(rules().tick(house({ entities: map(f('on', NOW)), hidden: new Set(['binary_sensor.speicher_fault']) }), NOW + HOUR)).toEqual([]);
  });

  it('reports a camera that does not record, once, and when it records again; not one that is switched off', () => {
    const r = rules();
    const cam = (over: Partial<SentinelCamera>) => [{ id: '33', name: 'Pool', online: true, recording: true, ...over } as SentinelCamera];
    const since = new Map<string, number>();
    const bad = cam({ stalled: true, stalledSince: NOW - 12 * MIN } as Partial<SentinelCamera>);
    const [note] = r.cameras(bad, since, NOW);
    expect(words(note)).toEqual(['Kamera zeichnet nicht auf', 'Pool, seit 16:30 Uhr.']);
    expect(r.cameras(bad, since, NOW + MIN)).toEqual([]);
    const [over] = r.cameras(cam({ lastSegmentAt: NOW + 2 * MIN }), since, NOW + 2 * MIN);
    expect(over).toMatchObject({ id: note!.id, data: { done: true } });
    expect(since.size).toBe(0);
  });
});

describe('rain', () => {
  const at = (h: number, condition: string, mm = 0) => ({ datetime: new Date(new Date(NOW).setHours(h, 0, 0, 0)).toISOString(), condition, precipitation: mm }) as WeatherForecast;
  const hourly = [at(16, 'cloudy'), at(17, 'rainy', 1.2), at(18, 'pouring', 3)];
  const win = (id: string, state = 'on') => entity(`binary_sensor.${id}`, state, { device_class: 'window', friendly_name: id });
  const reg = registries({ 'binary_sensor.wc': 'WC', 'binary_sensor.zimmer': 'Zimmer Lena' });
  const h = (over = {}, sky = 'cloudy') =>
    house({ entities: map(win('wc'), win('zimmer'), entity('weather.home', sky)), registries: reg, weather: { entityId: 'weather.home', hourly }, ...over });

  it('warns once with the open windows', () => {
    const r = rules();
    const [note] = r.tick(h(), NOW);
    expect(words(note)).toEqual(['Regen ab 17 Uhr, 2 Fenster offen', 'WC und Zimmer Lena.']);
    expect(note!.data.rain).toEqual([0, 1.2, 3]);
    expect(r.tick(h(), NOW + 5 * MIN)).toEqual([]);
  });

  it('is silent with shut windows, while it already rains, or when the rain is far off', () => {
    expect(rules().tick(h({ entities: map(win('wc', 'off'), entity('weather.home', 'cloudy')) }), NOW)).toEqual([]);
    expect(rules().tick(h({}, 'rainy'), NOW)).toEqual([]);
    expect(rules().tick(h(), NOW - 2 * HOUR)).toEqual([]);
    expect(rules().tick(h({ hidden: new Set(['binary_sensor.wc', 'binary_sensor.zimmer']) }), NOW)).toEqual([]);
  });
});

describe('waste', () => {
  const day = (h: number, d = 22) => new Date(2026, 11, d, h, 5).getTime();
  const bin = (days: number) =>
    entity('sensor.papier', String(days), { friendly_name: 'Papiertonne', daysTo: days, types: ['Papiertonne'], upcoming: [{ date: '2026-12-23', type: 'Papiertonne' }] });

  it('announces tomorrow’s bins once in the evening', () => {
    const r = rules();
    const h = house({ entities: map(bin(1)) });
    expect(r.tick(h, day(17))).toEqual([]);
    const [note] = r.tick(h, day(18));
    expect(words(note)).toEqual(['Papiertonne', 'Wird morgen abgeholt.']);
    expect(note!.level).toBe('passive');
    expect(r.tick(h, day(19))).toEqual([]);
    expect(rules().tick(h, day(22))).toEqual([]);
  });
});

describe('persons', () => {
  const ev = (ts: number, over = {}) => ({ camera: '33', cameraName: 'Pool', ts, classes: ['person'], ...over }) as unknown as SentinelRecentEvent;

  it('knows whether nobody is home', () => {
    const p = (id: string, s: string) => entity(`person.${id}`, s);
    expect(nobodyHome(map(p('a', 'not_home'), p('b', 'unknown')))).toBe(true);
    expect(nobodyHome(map(p('a', 'not_home'), p('b', 'home')))).toBe(false);
    expect(nobodyHome(map(p('a', 'unknown')))).toBe(false);
    expect(nobodyHome({})).toBe(false);
    expect(personOf(map(paul), 'u-paul')).toBe('Paul');
    expect(personOf(map(paul), null)).toBeNull();
  });

  it('collects one quiet notification per camera and day', () => {
    const r = rules();
    const [first] = r.events([ev(NOW)], true, NOW);
    expect(words(first)).toEqual(['Person erkannt', 'Kamera Pool.']);
    expect(first).toMatchObject({ level: 'passive', picture: { type: 'event', cameraId: '33', ts: NOW } });
    expect(r.events([ev(NOW)], true, NOW + 2 * MIN)).toEqual([]);
    // two more within a minute wait and come as one
    expect(r.events([ev(NOW + 30_000), ev(NOW)], true, NOW + 31_000)).toEqual([]);
    const [second] = r.events([ev(NOW + 50_000), ev(NOW + 30_000)], true, NOW + 70_000);
    expect(second!.id).toBe(first!.id);
    expect(words(second)![1]).toBe('Kamera Pool, noch 2 weitere heute.');
  });

  it('is silent while someone is home, also about it afterwards, and about old events', () => {
    const r = rules();
    expect(r.events([ev(NOW)], false, NOW)).toEqual([]);
    expect(r.events([ev(NOW)], true, NOW + MIN)).toEqual([]);
    expect(rules().events([ev(NOW - HOUR)], true, NOW)).toEqual([]);
    expect(rules().events([ev(NOW, { classes: ['car'] })], true, NOW)).toEqual([]);
  });
});
