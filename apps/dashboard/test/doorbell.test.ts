// [fork] Doorbell: the pure rules in core (doorbell.ts, the hint) and the store of the ring window.
import { beforeEach, describe, expect, it } from 'vitest';
import {
  collectHints,
  doorbellOpenService,
  doorbellRingAt,
  doorbellRingsFromHistory,
  findDoorbells,
  lockCandidates,
  missedRings,
  quickReplyOptions,
  resolveDoorbells,
  sanitizeDoorbellSettings,
  setDoorbellSetting,
  suggestDoorbellCamera,
  DOORBELL_AUTO_CLOSE_DEFAULT,
  chimeTone,
  chimeVolume,
  doorbellGongGain,
  findDoorbellSpeakers,
  doorbellSpeakerAutomation,
  doorbellSpeakerAutomationId,
  readDoorbellSpeakerAutomation,
  DOORBELL_GONG_MEDIA_ID,
} from '@hapulse/core';
import type { EntityRegistryEntry, HassEntity, Registries } from '@hapulse/core';
import { useDoorbellUi } from '../src/doorbell/doorbellStore';
import { missedList } from '../src/doorbell/useDoorbells';
import { doorbellGain } from '../src/doorbell/chime';

const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, last_changed = ''): HassEntity => ({
  entity_id, state, last_changed, last_updated: last_changed,
  context: { id: '', parent_id: null, user_id: null },
  attributes,
});
const T = Date.parse('2026-12-17T08:00:00Z');

describe('admin settings', () => {
  it('keeps usable entries, drops junk and doubled entities', () => {
    const out = sanitizeDoorbellSettings([
      { entityId: 'binary_sensor.klingel_besucher', enabled: false, lockEntity: 'lock.haustuer' },
      { entityId: 'binary_sensor.klingel_besucher', enabled: true },
      { entityId: 'light.kitchen' },
      null,
      'x',
      { entityId: 'event.door', lockEntity: 'switch.door' },
    ]);
    expect(out).toEqual([
      { entityId: 'binary_sensor.klingel_besucher', enabled: false, lockEntity: 'lock.haustuer', wallSound: true, wallVolume: 100, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 },
      { entityId: 'event.door', enabled: true, lockEntity: null, wallSound: true, wallVolume: 100, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 },
    ]);
    expect(sanitizeDoorbellSettings(undefined)).toEqual([]);
    expect(sanitizeDoorbellSettings({})).toEqual([]);
  });
  it('one doorbell changed, added when new', () => {
    const one = setDoorbellSetting(undefined, 'event.door', { enabled: false });
    expect(one).toEqual([{ entityId: 'event.door', enabled: false, lockEntity: null, wallSound: true, wallVolume: 100, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 }]);
    expect(setDoorbellSetting(one, 'event.door', { lockEntity: 'lock.a' })).toEqual([{ entityId: 'event.door', enabled: false, lockEntity: 'lock.a', wallSound: true, wallVolume: 100, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 }]);
  });
  it('sound: volume clamped to 0–100, junk falls back, the chime tone is never "off"', () => {
    const [a] = sanitizeDoorbellSettings([{ entityId: 'event.door', wallSound: false, wallVolume: 140, otherSound: false, chimeTone: 'hophop' }]);
    expect(a).toMatchObject({ wallSound: false, wallVolume: 100, otherSound: false, chimeTone: 'hophop' });
    const [b] = sanitizeDoorbellSettings([{ entityId: 'event.door', wallVolume: -3, chimeTone: 'off' }]);
    expect(b).toMatchObject({ wallSound: true, wallVolume: 0, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 });
    const [c] = sanitizeDoorbellSettings([{ entityId: 'event.door', wallVolume: '50', chimeTone: 7 }]);
    expect(c).toMatchObject({ wallVolume: 100, chimeTone: null });
    expect(setDoorbellSetting(undefined, 'event.door', { wallVolume: 42.6 })[0]!.wallVolume).toBe(43);
  });
  it('speakers: only media players, no doubles, volume clamped', () => {
    const [a] = sanitizeDoorbellSettings([{ entityId: 'event.door', speakers: ['media_player.a', 'light.x', 'media_player.a', 3, 'media_player.b'], speakerVolume: 130 }]);
    expect(a).toMatchObject({ speakers: ['media_player.a', 'media_player.b'], speakerVolume: 100 });
    const [b] = sanitizeDoorbellSettings([{ entityId: 'event.door', speakers: 'media_player.a', speakerVolume: 'x' }]);
    expect(b).toMatchObject({ speakers: [], speakerVolume: 30 });
  });
});

describe('doorbell speakers', () => {
  const ANNOUNCE = 512 | 1048576;
  const reg = (entity_id: string, platform: string, unique_id: string, extra: Partial<EntityRegistryEntry> = {}): EntityRegistryEntry => ({
    entity_id, platform, unique_id, device_id: null, area_id: null, disabled_by: null, hidden_by: null, name: null, original_name: null, icon: null,
    ...extra,
  } as EntityRegistryEntry);
  const registries: Registries = {
    areas: [{ area_id: 'kueche', name: 'Küche' } as Registries['areas'][number]],
    devices: [],
    entities: [
      reg('media_player.sonos_kuche', 'sonos', 'RINCON_1', { area_id: 'kueche' }),
      reg('media_player.sonos_kuche_2', 'music_assistant', 'RINCON_1'),
      reg('media_player.homepod', 'music_assistant', 'ap:1'),
      reg('media_player.versteckt', 'sonos', 'RINCON_2', { hidden_by: 'user' }),
    ],
  };
  const entities = [
    ent('media_player.sonos_kuche', 'idle', { friendly_name: 'Sonos Küche', supported_features: ANNOUNCE }),
    ent('media_player.sonos_kuche_2', 'idle', { friendly_name: 'Sonos Küche', supported_features: ANNOUNCE }),
    ent('media_player.homepod', 'unavailable', { friendly_name: 'HomePod', supported_features: ANNOUNCE }),
    ent('media_player.versteckt', 'idle', { supported_features: ANNOUNCE }),
    ent('media_player.apple_tv', 'idle', { friendly_name: 'Apple TV', supported_features: 512 }),
    ent('light.kitchen', 'on', { supported_features: ANNOUNCE }),
  ];

  it('finds speakers that can announce, the own integration before Music Assistant', () => {
    expect(findDoorbellSpeakers(entities, registries)).toEqual([
      { entityId: 'media_player.sonos_kuche', name: 'Sonos Küche', area: 'Küche', exactVolume: true, available: true },
      { entityId: 'media_player.homepod', name: 'HomePod', area: null, exactVolume: true, available: false },
    ]);
    expect(findDoorbellSpeakers([], null)).toEqual([]);
  });

  it('writes an automation that plays the gong on all speakers at once and reads it back', () => {
    const cfg = doorbellSpeakerAutomation({
      doorbellEntityId: 'binary_sensor.klingel_besucher', alias: 'A', description: 'D',
      speakers: ['media_player.sonos_kuche', 'media_player.homepod'], volume: 35,
    });
    expect(cfg).toMatchObject({ alias: 'A', mode: 'single', max_exceeded: 'silent', conditions: [] });
    expect(cfg['triggers']).toEqual([{ trigger: 'state', entity_id: 'binary_sensor.klingel_besucher', from: 'off', to: 'on' }]);
    const steps = (cfg['actions'] as { parallel: { action: string; data: Record<string, unknown>; continue_on_error: boolean }[] }[])[0]!.parallel;
    expect(steps).toHaveLength(2);
    expect(steps[0]).toMatchObject({
      action: 'media_player.play_media',
      target: { entity_id: 'media_player.sonos_kuche' },
      data: { media_content_id: DOORBELL_GONG_MEDIA_ID, announce: true, extra: { volume: 35, announce_volume: 35 } },
      continue_on_error: true,
    });
    expect(readDoorbellSpeakerAutomation(cfg)).toEqual({ speakers: ['media_player.sonos_kuche', 'media_player.homepod'], volume: 35 });
    expect(readDoorbellSpeakerAutomation({ actions: [{ action: 'light.turn_on' }] })).toBeNull();
    expect(readDoorbellSpeakerAutomation(null)).toBeNull();
  });

  it('an event rings on every new state, never coming back from unavailable', () => {
    const cfg = doorbellSpeakerAutomation({ doorbellEntityId: 'event.klingeltaster', alias: '', description: '', speakers: ['media_player.a'], volume: 30 });
    expect(cfg['triggers']).toEqual([{ trigger: 'state', entity_id: 'event.klingeltaster', not_from: ['unavailable', 'unknown'], not_to: ['unavailable', 'unknown'] }]);
    expect(doorbellSpeakerAutomationId('event.Klingel-Taster')).toBe('hapulse_klingel_event_klingel_taster');
  });
});

describe('findDoorbells', () => {
  // the Reolink doorbell of HA Riegel: visitor sensor without device class, motion sensors and two quick-reply selects
  const reg = (entity_id: string, extra: Partial<EntityRegistryEntry> = {}): EntityRegistryEntry => ({
    entity_id, area_id: null, device_id: 'dev1', entity_category: null, hidden_by: null, disabled_by: null, original_name: null, icon: null, ...extra,
  });
  const registries: Registries = {
    areas: [{ area_id: 'aussen', name: 'Außen' }],
    devices: [{ id: 'dev1', area_id: 'aussen', name: 'Klingel JaJo' }],
    entities: [
      reg('binary_sensor.aussen_klingel_jajo_besucher', { translation_key: 'visitor' }),
      reg('binary_sensor.aussen_klingel_jajo_bewegung', { translation_key: 'motion' }),
      reg('select.aussen_klingel_jajo_automatische_schnellantwort', { translation_key: 'auto_quick_reply_message', entity_category: 'config' }),
      reg('select.aussen_klingel_jajo_schnellantwort_nachricht_abspielen', { translation_key: 'play_quick_reply_message' }),
    ],
  };
  const entities = [
    ent('binary_sensor.aussen_klingel_jajo_bewegung', 'off', { friendly_name: 'Klingel JaJo Bewegung', device_class: 'motion' }),
    ent('binary_sensor.aussen_klingel_jajo_besucher', 'off', { friendly_name: 'Klingel JaJo Besucher' }),
    ent('select.aussen_klingel_jajo_automatische_schnellantwort', 'off', { friendly_name: 'Klingel JaJo Automatische Schnellantwort' }),
    ent('select.aussen_klingel_jajo_schnellantwort_nachricht_abspielen', 'unknown', { options: ['Hi, we will be right there.'] }),
    ent('binary_sensor.window', 'off', { friendly_name: 'Fenster' }),
  ];
  const cams = [{ id: '33', name: 'Einfahrt' }, { id: '40', name: 'Klingel JaJo' }];
  it('one doorbell per device: the visitor sensor, its quick reply (not the automatic one), area and camera', () => {
    expect(findDoorbells(entities, registries, cams)).toEqual([{
      entityId: 'binary_sensor.aussen_klingel_jajo_besucher',
      name: 'Klingel JaJo',
      area: 'Außen',
      cameraId: '40',
      quickReplyEntity: 'select.aussen_klingel_jajo_schnellantwort_nachricht_abspielen',
      chime: null,
    }]);
  });
  it('the Reolink chime: a device via the doorbell with a visitor tone, its volume; other devices are not', () => {
    const r: Registries = {
      areas: registries.areas,
      devices: [
        ...registries.devices,
        { id: 'chime1', area_id: null, name: 'Klinge JaJo Chime1', via_device_id: 'dev1' },
        { id: 'other', area_id: null, name: 'Andere', via_device_id: 'dev9' },
      ],
      entities: [
        ...registries.entities,
        reg('select.kuche_klinge_jajo_chime1_besucher_klingelton', { device_id: 'chime1', translation_key: 'visitor_tone' }),
        reg('number.kuche_klinge_jajo_chime1_lautstarke', { device_id: 'chime1', translation_key: 'volume' }),
        reg('select.andere_besucher_klingelton', { device_id: 'other', translation_key: 'visitor_tone' }),
      ],
    };
    const e = [
      ...entities,
      ent('select.kuche_klinge_jajo_chime1_besucher_klingelton', 'hophop'),
      ent('number.kuche_klinge_jajo_chime1_lautstarke', '4', { min: 0, max: 4 }),
      ent('select.andere_besucher_klingelton', 'hophop'),
    ];
    expect(findDoorbells(e, r, cams)[0]!.chime).toEqual({
      deviceId: 'chime1', name: 'Klinge JaJo Chime1',
      volumeEntity: 'number.kuche_klinge_jajo_chime1_lautstarke',
      toneEntity: 'select.kuche_klinge_jajo_chime1_besucher_klingelton',
    });
    // without the tone entity in the states there is no chime to show
    expect(findDoorbells(entities, r, cams)[0]!.chime).toBeNull();
  });
  it('without registries: by name, each entity alone, no quick reply', () => {
    const out = findDoorbells([entities[1]!, entities[4]!], null, cams);
    expect(out).toEqual([{ entityId: 'binary_sensor.aussen_klingel_jajo_besucher', name: 'Klingel JaJo Besucher', area: null, cameraId: '40', quickReplyEntity: null, chime: null }]);
  });
  it('a device-class doorbell counts, disabled entities do not', () => {
    const r: Registries = { areas: [], devices: [], entities: [reg('binary_sensor.b', { device_id: null, disabled_by: 'user' })] };
    expect(findDoorbells([ent('binary_sensor.a', 'off', { device_class: 'doorbell', friendly_name: 'Haustür' }), ent('binary_sensor.b', 'off', { device_class: 'doorbell' })], r, []).map((d) => d.entityId)).toEqual(['binary_sensor.a']);
  });
  it('a name counts only without a device class: a door controller\'s button is not a second doorbell', () => {
    const r: Registries = { areas: [], devices: [], entities: [] };
    const taster = ent('event.tuercontroller_klingeltaster', 'unknown', { friendly_name: 'Türcontroller Klingeltaster', device_class: 'button' });
    const plain = ent('event.klingel', 'unknown', { friendly_name: 'Klingel' });
    expect(findDoorbells([taster, plain], r, []).map((d) => d.entityId)).toEqual(['event.klingel']);
    expect(findDoorbells([ent('event.k', 'unknown', { friendly_name: 'Haustür', device_class: 'doorbell' })], r, [])).toHaveLength(1);
  });
  it('the admin switches one off and gives one a lock', () => {
    const found = findDoorbells(entities, registries, cams);
    expect(resolveDoorbells(found, [{ entityId: 'binary_sensor.aussen_klingel_jajo_besucher', enabled: false }])).toEqual([]);
    expect(resolveDoorbells(found, [{ entityId: 'binary_sensor.aussen_klingel_jajo_besucher', lockEntity: 'lock.haustuer' }])[0]).toMatchObject({
      id: 'binary_sensor.aussen_klingel_jajo_besucher', lockEntity: 'lock.haustuer', autoCloseSec: DOORBELL_AUTO_CLOSE_DEFAULT,
    });
    expect(resolveDoorbells(found, undefined)).toHaveLength(1);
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

describe('helpers', () => {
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

describe('missed while the window is open', () => {
  const doors = resolveDoorbells([
    { entityId: 'a', name: 'A', area: null, cameraId: null, quickReplyEntity: null },
    { entityId: 'b', name: 'B', area: null, cameraId: null, quickReplyEntity: null },
  ], undefined);
  const rings = { a: [1000, 5000, 9000], b: [7000] };
  it('the open window\'s rings are not missed, earlier ones and other doors are', () => {
    const open = { doorbellId: 'a', at: 5000, lastAt: 9000, count: 2, test: false };
    expect(missedList(doors, rings, 0, open).map((m) => `${m.doorbell.id}${m.at}`)).toEqual(['b7000', 'a1000']);
  });
  it('a test window hides nothing, no window hides nothing', () => {
    const test = { doorbellId: 'a', at: 5000, lastAt: 5000, count: 1, test: true };
    expect(missedList(doors, rings, 0, test)).toHaveLength(4);
    expect(missedList(doors, rings, 4000, null).map((m) => m.at)).toEqual([9000, 7000, 5000]);
  });
});

describe('lockCandidates', () => {
  it('lists locks only, door locks first', () => {
    const out = lockCandidates([
      ent('lock.garage', 'locked', { friendly_name: 'Garage' }),
      ent('lock.homekeytest_hausture_lock', 'locked', { friendly_name: 'HomeKeyTest Haustüre Haustürschloss' }),
      ent('switch.door', 'off'),
    ]);
    expect(out.map((c) => [c.entityId, c.likely])).toEqual([
      ['lock.homekeytest_hausture_lock', true],
      ['lock.garage', false],
    ]);
  });
});

describe('doorbellOpenService', () => {
  it('lock.open where the lock can open (LockEntityFeature.OPEN), else lock.unlock', () => {
    expect(doorbellOpenService(ent('lock.nuki', 'locked', { supported_features: 1 }))).toBe('open');
    expect(doorbellOpenService(ent('lock.a', 'locked', { supported_features: 0 }))).toBe('unlock');
    expect(doorbellOpenService(ent('lock.b', 'locked'))).toBe('unlock');
    expect(doorbellOpenService(undefined)).toBe('unlock');
  });
});

describe('sound', () => {
  it('chime on = a real tone; off, unavailable and unknown are silent', () => {
    expect(chimeTone({ state: 'hophop' })).toEqual({ on: true, tone: 'hophop' });
    for (const st of ['off', 'unavailable', 'unknown', '']) expect(chimeTone({ state: st }).on).toBe(false);
    expect(chimeTone(undefined)).toEqual({ on: false, tone: null });
  });
  it('chime volume in the entity\'s own steps, clamped; none without numbers', () => {
    expect(chimeVolume(ent('number.v', '4', { min: 0, max: 4 }))).toEqual({ value: 4, min: 0, max: 4 });
    expect(chimeVolume(ent('number.v', '9', { min: 0, max: 4 }))!.value).toBe(4);
    expect(chimeVolume(ent('number.v', 'unavailable', { min: 0, max: 4 }))).toBeNull();
    expect(chimeVolume(undefined)).toBeNull();
  });
  it('gong gain: squared, 100 = as before, 0 = silent', () => {
    expect(doorbellGongGain(100)).toBe(1);
    expect(doorbellGongGain(50)).toBe(0.25);
    expect(doorbellGongGain(0)).toBe(0);
    expect(doorbellGongGain(Number.NaN)).toBe(1);
  });
  it('a wall display plays at the admin\'s wall volume, others at full or not at all', () => {
    const d = { wallSound: true, wallVolume: 50, otherSound: true };
    expect(doorbellGain(d, true)).toBe(0.25);
    expect(doorbellGain(d, false)).toBe(1);
    expect(doorbellGain({ ...d, wallSound: false }, true)).toBe(0);
    expect(doorbellGain({ ...d, otherSound: false }, false)).toBe(0);
  });
});
