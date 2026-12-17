// [fork] Doorbell: the pure rules in core (doorbell.ts, the hint) and the store of the ring window.
import { beforeEach, describe, expect, it } from 'vitest';
import {
  collectHints,
  doorbellCandidates,
  doorbellRingAt,
  doorbellRingsFromHistory,
  missedRings,
  quickReplyOptions,
  sanitizeDoorbells,
  suggestDoorbellCamera,
  DOORBELL_AUTO_CLOSE_DEFAULT,
} from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { useDoorbellUi } from '../src/doorbell/doorbellStore';

const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, last_changed = ''): HassEntity => ({
  entity_id, state, last_changed, last_updated: last_changed,
  context: { id: '', parent_id: null, user_id: null },
  attributes,
});
const T = Date.parse('2026-12-17T08:00:00Z');

describe('sanitizeDoorbells', () => {
  it('keeps usable entries, fills defaults, drops junk and doubled ids', () => {
    const out = sanitizeDoorbells([
      { id: 'a', entityId: 'binary_sensor.klingel_besucher', cameraId: '40' },
      { id: 'a', entityId: 'event.other' },
      { entityId: 'light.kitchen' },
      null,
      'x',
      { entityId: 'event.door', name: ' Haustür ', autoCloseSec: 99999, quickReplyEntity: '' },
    ]);
    expect(out).toEqual([
      { id: 'a', name: '', entityId: 'binary_sensor.klingel_besucher', cameraId: '40', quickReplyEntity: null, autoCloseSec: DOORBELL_AUTO_CLOSE_DEFAULT },
      { id: 'event.door', name: 'Haustür', entityId: 'event.door', cameraId: null, quickReplyEntity: null, autoCloseSec: 3600 },
    ]);
    expect(sanitizeDoorbells(undefined)).toEqual([]);
    expect(sanitizeDoorbells({})).toEqual([]);
  });
});

describe('doorbellRingAt', () => {
  const id = 'binary_sensor.klingel_besucher';
  it('binary sensor rings on off → on, with the time it changed', () => {
    const at = '2026-12-17T07:59:58Z';
    expect(doorbellRingAt(ent(id, 'off'), ent(id, 'on', {}, at), T)).toBe(Date.parse(at));
  });
  it('does not ring on the first state, on → off, or coming back from unavailable', () => {
    expect(doorbellRingAt(undefined, ent(id, 'on'), T)).toBeNull();
    expect(doorbellRingAt(ent(id, 'on'), ent(id, 'off'), T)).toBeNull();
    expect(doorbellRingAt(ent(id, 'unavailable'), ent(id, 'on'), T)).toBeNull();
  });
  it('event entity rings on a new fresh timestamp only', () => {
    const e = 'event.front_door_ding';
    const fresh = new Date(T - 2000).toISOString();
    const stale = new Date(T - 5 * 60_000).toISOString();
    expect(doorbellRingAt(ent(e, 'unknown'), ent(e, fresh), T)).toBe(T - 2000);
    expect(doorbellRingAt(ent(e, fresh), ent(e, fresh), T)).toBeNull();
    expect(doorbellRingAt(ent(e, 'unknown'), ent(e, stale), T)).toBeNull();
    expect(doorbellRingAt(ent(e, fresh), ent(e, 'unavailable'), T)).toBeNull();
  });
});

describe('rings from history', () => {
  it('binary sensor: off → on, merged within 20 s, minimal history (lc or lu)', () => {
    const s = (sec: number) => sec;
    const raw = [
      { s: 'off', lu: s(1000) },
      { s: 'on', lu: s(2000) },
      { s: 'off', lu: s(2015) },
      { s: 'on', lu: s(2030) }, // 30 s after the first: own ring
      { s: 'off', lu: s(2040) },
      { s: 'on', lu: s(2045) }, // 15 s after: same ring
      { s: 'unavailable', lu: s(3000) },
      { s: 'on', lu: s(3100) }, // from unavailable: no ring
    ];
    expect(doorbellRingsFromHistory('binary_sensor.k', raw)).toEqual([2000_000, 2030_000]);
  });
  it('event entity: each new timestamp', () => {
    const a = '2026-12-16T10:00:00.000Z';
    const b = '2026-12-16T12:00:00.000Z';
    expect(doorbellRingsFromHistory('event.k', [{ s: 'unknown', lu: 1 }, { s: a, lu: 2 }, { s: b, lu: 3 }])).toEqual([Date.parse(a), Date.parse(b)]);
  });
  it('missed = after seenAt, newest first', () => {
    expect(missedRings([1, 5, 9], 4)).toEqual([9, 5]);
    expect(missedRings([1, 5, 9], 9)).toEqual([]);
  });
});

describe('setup helpers', () => {
  it('candidates: Reolink "Besucher" without device class comes first', () => {
    const list = doorbellCandidates([
      ent('binary_sensor.window', 'off', { friendly_name: 'Fenster' }),
      ent('binary_sensor.aussen_klingel_jajo_besucher', 'off', { friendly_name: 'Klingel JaJo Besucher' }),
      ent('sensor.temp', '20'),
    ]);
    expect(list.map((c) => c.entityId)).toEqual(['binary_sensor.aussen_klingel_jajo_besucher', 'binary_sensor.window']);
    expect(list[0]?.likely).toBe(true);
    expect(list[1]?.likely).toBe(false);
  });
  it('quick reply options without off/empty', () => {
    expect(quickReplyOptions(ent('select.k', 'off', { options: ['off', 'Komme gleich', '', 'Bitte abstellen'] }))).toEqual(['Komme gleich', 'Bitte abstellen']);
    expect(quickReplyOptions(undefined)).toEqual([]);
  });
  it('camera suggested by shared words', () => {
    const cams = [{ id: '33', name: 'Einfahrt' }, { id: '40', name: 'Klingel JaJo' }];
    expect(suggestDoorbellCamera('Klingel JaJo Besucher', cams)).toBe('40');
    // a camera named like a doorbell is the fallback; nothing else matches → none
    expect(suggestDoorbellCamera('Besucher', cams)).toBe('40');
    expect(suggestDoorbellCamera('Garten', [{ id: '33', name: 'Einfahrt' }])).toBeNull();
  });
});

describe('hint', () => {
  it('missed rings make one info hint with count and the last time', () => {
    const r = collectHints([], { now: T, doorbellMissed: { rings: [T - 5000, T - 90_000], entityIds: ['binary_sensor.k'] } });
    const h = r.hints.find((x) => x.kind === 'doorbell-missed');
    expect(h).toMatchObject({ severity: 'info', count: 2, lastAt: T - 5000, entityIds: ['binary_sensor.k'] });
    expect(collectHints([], { now: T, doorbellMissed: { rings: [], entityIds: [] } }).hints).toEqual([]);
  });
});

describe('ring window store', () => {
  beforeEach(() => useDoorbellUi.setState({ ring: null, rings: {}, historyOpen: false }));
  it('a second ring of the same door counts up, another door replaces', () => {
    const ui = useDoorbellUi.getState();
    ui.openRing('a', 1000);
    useDoorbellUi.getState().openRing('a', 5000);
    expect(useDoorbellUi.getState().ring).toEqual({ doorbellId: 'a', at: 1000, lastAt: 5000, count: 2, test: false });
    useDoorbellUi.getState().openRing('b', 6000);
    expect(useDoorbellUi.getState().ring).toMatchObject({ doorbellId: 'b', count: 1 });
  });
  it('a real ring during a test ring makes the window real', () => {
    useDoorbellUi.getState().openRing('a', 1000, true);
    useDoorbellUi.getState().openRing('a', 2000);
    expect(useDoorbellUi.getState().ring?.test).toBe(false);
  });
  it('history and live rings merge', () => {
    useDoorbellUi.getState().recordRing('a', 100_000);
    useDoorbellUi.getState().setRings('a', [10_000, 100_005]);
    expect(useDoorbellUi.getState().rings['a']).toEqual([10_000, 100_000]);
  });
});
