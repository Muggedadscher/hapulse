// [fork] Front-door controller (page "Haustür"): core's rules (doorController.ts, the two hints) and the demo controller.
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  DEMO_ENTITIES,
  DEMO_REGISTRIES,
  DOOR_EVENT_KINDS,
  DOOR_LOG_TEXT,
  DOOR_SOURCE_MAX_BYTES,
  buildDoorActivity,
  doorFingerLog,
  doorFingerUse,
  collectHints,
  doorBuzzLeft,
  doorHealth,
  doorLockState,
  doorLockout,
  doorLogAutomation,
  doorLogAutomationId,
  doorNewestOpening,
  doorOpenSource,
  doorRights,
  doorServiceStem,
  findDoorControllers,
  groupDoorActivity,
  parseDoorLogMessage,
  splitDoorSource,
} from '@hapulse/core';
import type { EntityRegistryEntry, HassEntity } from '@hapulse/core';
import { openDoorLock } from '../src/door/doorActions';
import { callService } from '../src/ha/service';
import { useConnectionStore } from '../src/stores/connectionStore';
import { useEntityStore } from '../src/stores/entityStore';
import { DOOR_DEMO_STEM, doorDemoActivity, withDoorDemoEntities, withDoorDemoRegistries } from '../src/door/doorDemo';

vi.mock('../src/ha/service', () => ({ callService: vi.fn(async () => {}) }));

const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, last_changed = ''): HassEntity => ({
  entity_id, state, last_changed, last_updated: last_changed,
  context: { id: '', parent_id: null, user_id: null },
  attributes,
});

describe('findDoorControllers', () => {
  it('finds none in a house without a controller (no row on "Sicherheit")', () => {
    expect(findDoorControllers(DEMO_REGISTRIES)).toEqual([]);
    expect(findDoorControllers(null)).toEqual([]);
  });

  it('finds the demo controller with all its entities', () => {
    const [c, ...rest] = findDoorControllers(withDoorDemoRegistries(DEMO_REGISTRIES));
    expect(rest).toEqual([]);
    expect(c).toMatchObject({
      name: 'Garden Gate',
      lock: 'lock.garden_gate',
      enroll: 'sensor.garden_gate_anlernen',
      lastOpened: 'sensor.garden_gate_zuletzt_geoeffnet',
      lockout: 'binary_sensor.garden_gate_fingersperre',
      brightness: 'number.garden_gate_helligkeit',
      button: 'event.garden_gate_klingeltaster',
      restart: 'button.garden_gate_neustart',
      health: 'sensor.garden_gate_zustand',
    });
    const entities = withDoorDemoEntities(DEMO_ENTITIES);
    for (const id of [c!.lock, c!.enroll, c!.lastOpened, c!.lockout, c!.brightness]) expect(entities[id!]).toBeDefined();
  });

  it('needs the lock and the firmware\'s "Anlernen" and "Zuletzt geöffnet", and ignores other integrations', () => {
    const reg = withDoorDemoRegistries(DEMO_REGISTRIES);
    const without = { ...reg, entities: reg.entities.filter((e) => e.entity_id !== 'sensor.garden_gate_anlernen') };
    expect(findDoorControllers(without)).toEqual([]);
    const other = { ...reg, entities: reg.entities.map((e) => (e.device_id === 'dev_gate_controller' ? { ...e, platform: 'mqtt' } : e)) };
    expect(findDoorControllers(other)).toEqual([]);
  });
});

describe('doorServiceStem', () => {
  const services = ['haustuer_tuer_oeffnen', 'haustuer_finger_liste', 'haustuer_sperre_aufheben', 'other_thing'];
  it('takes the one stem with both actions', () => {
    expect(doorServiceStem({ name: 'Haustür' }, services)).toBe('haustuer');
    expect(doorServiceStem({ name: 'Egal' }, services)).toBe('haustuer');
  });
  it('picks by the device name among several, else none', () => {
    const two = [...services, 'garten_tuer_oeffnen', 'garten_finger_liste'];
    expect(doorServiceStem({ name: 'Haustür' }, two)).toBe('haustuer');
    expect(doorServiceStem({ name: 'Keller' }, two)).toBeNull();
    expect(doorServiceStem({ name: 'Haustür' }, ['haustuer_tuer_oeffnen'])).toBeNull();
  });
  it('never takes the other door\'s actions while one door\'s are missing', () => {
    expect(doorServiceStem({ name: 'Nebentür' }, services, 2)).toBeNull();
    expect(doorServiceStem({ name: 'Haustür' }, services, 2)).toBe('haustuer');
  });
});

describe('doorOpenSource', () => {
  it('names the person and the app, within the firmware\'s 64 bytes', () => {
    expect(doorOpenSource('Georg')).toBe('Georg (HAPulse)');
    const long = doorOpenSource('Großmutter Müller-Lüdenscheidt '.repeat(3));
    expect(new TextEncoder().encode(long).length).toBeLessThanOrEqual(DOOR_SOURCE_MAX_BYTES);
    expect(long.endsWith(' (HAPulse)')).toBe(true);
    expect(doorOpenSource('Großmutter Müller-Lüdenscheidt')).toBe('Großmutter Müller-Lüdenscheidt (HAPulse)');
    expect(doorOpenSource('  ')).toBe('HAPulse');
  });
  it('splits back into name and app', () => {
    expect(splitDoorSource('Georg (HAPulse)')).toEqual({ name: 'Georg', via: 'HAPulse' });
    expect(splitDoorSource('Home Assistant')).toEqual({ name: null, via: 'Home Assistant' });
    expect(splitDoorSource('Georg')).toEqual({ name: 'Georg', via: null });
  });
});

describe('state', () => {
  it('reads the lock: locked, buzzing, offline', () => {
    expect(doorLockState(ent('lock.x', 'locked'))).toBe('locked');
    expect(doorLockState(ent('lock.x', 'unlocked'))).toBe('buzzing');
    expect(doorLockState(ent('lock.x', 'unavailable'))).toBe('offline');
    expect(doorLockState(undefined)).toBe('offline');
    expect(doorLockState(ent('lock.x', 'jammed'))).toBe('unknown');
  });
  it('counts the buzzer down from its last change, 4 s (longer with a door contact: 0)', () => {
    const at = Date.parse('2026-12-22T10:00:00Z');
    const lock = ent('lock.x', 'unlocked', {}, new Date(at).toISOString());
    expect(doorBuzzLeft(lock, at + 3_000)).toBe(1);
    expect(doorBuzzLeft(lock, at + 60_000)).toBe(0);
  });
  it('reads what the controller found wrong with itself', () => {
    expect(doorHealth(ent('sensor.z', 'in_ordnung')).ok).toBe(true);
    expect(doorHealth(undefined).ok).toBe(true); // firmware without "Zustand"
    expect(doorHealth(ent('sensor.z', 'sensor_antwortet_nicht, taster_haengt'))).toEqual({ ok: false, sensor: true, button: true, buzzer: false });
  });
  it('reads the lockout with its end', () => {
    const until = '2026-12-22T10:05:00Z';
    expect(doorLockout(ent('binary_sensor.l', 'on'), ent('sensor.u', until))).toEqual({ locked: true, until: Date.parse(until) });
    expect(doorLockout(ent('binary_sensor.l', 'off'), ent('sensor.u', until)).locked).toBe(false);
  });
});

describe('activity', () => {
  const fill = (kind: (typeof DOOR_EVENT_KINDS)[number], v: Record<string, string>) =>
    DOOR_LOG_TEXT[kind].replace('{p}', v['p'] ?? '').replace('{f}', v['f'] ?? '').replace('{n}', v['n'] ?? '').replace('{s}', v['s'] ?? '');

  it('parses every line the automation writes', () => {
    expect(parseDoorLogMessage(fill('erkannt', { p: 'Georg', f: 'Zeigefinger rechts' }))).toEqual({ kind: 'erkannt', person: 'Georg', finger: 'Zeigefinger rechts' });
    expect(parseDoorLogMessage('mit Finger geöffnet: Georg')).toEqual({ kind: 'erkannt', person: 'Georg' });
    expect(parseDoorLogMessage(fill('ohne_name', { n: '12' }))).toEqual({ kind: 'ohne_name', slot: 12 });
    expect(parseDoorLogMessage(fill('sperre', { s: '60' }))).toEqual({ kind: 'sperre', seconds: 60 });
    expect(parseDoorLogMessage(fill('geoeffnet', { p: 'Alice (HAPulse)' }))).toEqual({ kind: 'geoeffnet', person: 'Alice (HAPulse)' });
    expect(parseDoorLogMessage(fill('gesperrt', { p: 'Alex' }))).toEqual({ kind: 'gesperrt', person: 'Alex' });
    // an unknown finger in the lockout has no person; Home Assistant trims the template's result
    expect(parseDoorLogMessage(fill('gesperrt', {}).trim())).toEqual({ kind: 'gesperrt' });
    expect(parseDoorLogMessage('changed to locked')).toBeNull();
  });

  it('merges wrong fingers and tells who answered a ring', () => {
    const now = Date.parse('2026-12-22T10:00:00Z');
    const s = (ms: number) => (now - ms) / 1000;
    const { items, fromAutomation } = buildDoorActivity({
      lockRows: [
        { when: s(60_000), message: 'geöffnet von Georg (HAPulse)' },
        { when: s(10 * 60_000), message: 'unbekannter Finger' },
        { when: s(10.5 * 60_000), message: 'unbekannter Finger' },
        { when: s(11 * 60_000), message: 'Finger während der Sperre: Alex' },
        { when: s(60_500), state: 'unlocked' },
        { when: s(30 * 60_000), message: 'Sperre aufgehoben' },
      ],
      rings: [now - 2 * 60_000, now - 40 * 60_000],
    });
    expect(fromAutomation).toBe(true);
    const rows = groupDoorActivity(items);
    expect(rows.map((r) => r.kind)).toEqual(['geoeffnet', 'ring', 'unbekannt', 'ring']);
    expect(rows[1]!.openedBy).toBe('Georg');
    expect(rows[2]!.count).toBe(3);
    expect(rows[3]!.openedBy).toBeNull();
  });

  it('without the automation: openings from "Zuletzt geöffnet" and the lock', () => {
    const now = Date.parse('2026-12-22T10:00:00Z');
    const { items, fromAutomation } = buildDoorActivity({
      lockRows: [{ when: now / 1000 - 1, state: 'unlocked' }, { when: now / 1000 - 600, state: 'unlocked' }],
      lastOpenedRows: [{ when: now / 1000, state: 'Georg (HAPulse)' }],
      rings: [],
    });
    expect(fromAutomation).toBe(false);
    expect(items.map((i) => i.kind)).toEqual(['geoeffnet', 'opened-unknown']);
  });

  it('no opening when "Zuletzt geöffnet" only comes back with its old name (Home Assistant restarted)', () => {
    const { items } = buildDoorActivity({
      lockRows: [{ when: 900, state: 'unlocked' }, { when: 904, state: 'locked' }, { when: 5000, state: 'unavailable' }, { when: 5010, state: 'locked' }],
      lastOpenedRows: [{ when: 900, state: 'Georg' }, { when: 5000, state: 'unavailable' }, { when: 5010, state: 'Georg' }],
      rings: [],
    });
    expect(items).toEqual([{ at: 900_000, kind: 'geoeffnet', person: 'Georg' }]);
  });

  it('names a second opening by the same person, which changes nothing in "Zuletzt geöffnet"', () => {
    const { items } = buildDoorActivity({
      lockRows: [{ when: 900, state: 'unlocked' }, { when: 2000, state: 'unlocked' }, { when: 4000, state: 'unlocked' }],
      lastOpenedRows: [{ when: 900, state: 'Georg' }, { when: 3000, state: 'unknown' }],
      rings: [],
    });
    expect(items.map((i) => i.person ?? i.kind)).toEqual(['opened-unknown', 'Georg', 'Georg']);
  });

  it('keeps openings from before the automation and while it is switched off', () => {
    const { items } = buildDoorActivity({
      lockRows: [{ when: 50, state: 'unlocked' }, { when: 100, state: 'unlocked' }, { when: 101, message: 'geöffnet von Georg' }, { when: 9000, state: 'unlocked' }],
      lastOpenedRows: [{ when: 50, state: 'Ruth' }, { when: 100, state: 'Georg' }, { when: 9000, state: 'Anna' }],
      rings: [],
    });
    expect(items.map((i) => i.person)).toEqual(['Anna', 'Georg', 'Ruth']);
  });

  it('the demo has a page full of rows', () => {
    const { lockRows, rings } = doorDemoActivity();
    const rows = groupDoorActivity(buildDoorActivity({ lockRows, rings }).items);
    expect(rows.length).toBeGreaterThan(4);
  });
});

describe('when a finger opened last (the app: `whenAFingerOpenedLast`)', () => {
  const now = Date.parse('2026-12-22T10:00:00Z');
  const day = 86_400_000;
  const use = (name: string, enrolled: number | null, lines: [days: number, text: string][], fingers = ['Daumen rechts', 'Zeigefinger rechts']) =>
    doorFingerUse(
      { name, slot: 1, enrolledAt: enrolled === null ? null : now - enrolled * day, print: true }, 'Alice', fingers,
      doorFingerLog(lines.map(([d, message]) => ({ when: (now - d * day) / 1000, message }))), now,
    );
  const old: [number, string] = [9.5, 'Sperre aufgehoben'];
  const thumb: [number, string] = [2, 'mit Finger geöffnet: Alice · Daumen rechts'];

  it('tells the newest opening, "not yet" and "not lately"', () => {
    expect(use('Daumen rechts', 30, [old, [3, thumb[1]], thumb])).toEqual({ at: now - 2 * day });
    expect(use('Zeigefinger rechts', 30, [old, thumb])).toBe('not-lately');
    expect(use('Zeigefinger rechts', null, [old, thumb])).toBe('not-lately');
    expect(use('Zeigefinger rechts', 3, [old, thumb])).toBe('not-yet');
    // the line of its own enrolment is far enough
    expect(use('Zeigefinger rechts', 3, [[3, 'Finger angelernt: Alice · Zeigefinger rechts'], thumb])).toBe('not-yet');
  });

  it('leaves out openings of others, before it was enrolled again, and during the lockout', () => {
    expect(use('Daumen rechts', 1, [old, thumb])).toBe('not-yet');
    expect(use('Daumen rechts', 30, [old, [2, 'mit Finger geöffnet: Bob · Daumen rechts']])).toBe('not-lately');
    expect(use('Daumen rechts', 30, [old, [2, 'Finger während der Sperre: Alice']])).toBe('not-lately');
  });

  it('says nothing when the lines cannot tell', () => {
    expect(use('Zeigefinger rechts', 30, [thumb])).toBeNull();
    expect(use('Zeigefinger rechts', 30, [])).toBeNull();
    // one of the fingers was renamed since: which one cannot be told
    expect(use('Zeigefinger rechts', 30, [old, thumb], ['Rechter Daumen', 'Zeigefinger rechts'])).toBeNull();
  });
});

describe('newest opening', () => {
  it('skips rings and wrong fingers', () => {
    const at = Date.parse('2026-12-22T10:00:00Z');
    expect(doorNewestOpening([{ at, kind: 'ring' }, { at: at - 1, kind: 'unbekannt' }, { at: at - 2, kind: 'erkannt', person: 'Georg' }])?.person).toBe('Georg');
    expect(doorNewestOpening([{ at, kind: 'ring' }])).toBeNull();
  });
});

describe('openDoorLock', () => {
  const before = { connection: useConnectionStore.getState(), entity: useEntityStore.getState() };
  afterEach(() => {
    useConnectionStore.setState(before.connection, true);
    useEntityStore.setState(before.entity, true);
    vi.mocked(callService).mockClear();
  });

  it('leaves every other lock alone: a HomeKey lock, also one over ESPHome', () => {
    const homekey = (platform: string): EntityRegistryEntry => ({
      entity_id: 'lock.homekey_front_door', area_id: null, device_id: 'dev_homekey', entity_category: null, hidden_by: null, disabled_by: null,
      original_name: 'Lock', icon: null, platform,
    });
    for (const platform of ['mqtt', 'esphome']) {
      const registries = { ...DEMO_REGISTRIES, entities: [...DEMO_REGISTRIES.entities, homekey(platform)] };
      expect(findDoorControllers(registries)).toEqual([]);
      useEntityStore.setState({ registries });
      expect(openDoorLock('lock.homekey_front_door')).toBeNull();
    }
    // beside a door controller too
    useEntityStore.setState({ registries: withDoorDemoRegistries({ ...DEMO_REGISTRIES, entities: [...DEMO_REGISTRIES.entities, homekey('mqtt')] }) });
    expect(openDoorLock('lock.homekey_front_door')).toBeNull();
    expect(callService).not.toHaveBeenCalled();
  });

  it('opens the controller with its own action and the opener\'s name', async () => {
    useConnectionStore.setState({ demo: true, currentUser: { id: 'u', name: 'Georg', is_admin: false, is_owner: false } as never });
    useEntityStore.setState({ registries: withDoorDemoRegistries(DEMO_REGISTRIES), entities: withDoorDemoEntities({}) });
    await openDoorLock('lock.garden_gate');
    expect(callService).toHaveBeenCalledWith('esphome', `${DOOR_DEMO_STEM}_tuer_oeffnen`, { quelle: 'Georg (HAPulse)' });
  });
});

describe('doorLogAutomation', () => {
  it('logs the controller\'s finger events on the lock', () => {
    const a = doorLogAutomation({ name: 'Haustür', lock: 'lock.haustuer' }, 'haustuer') as {
      triggers: { event_type: string }[];
      actions: { action: string; data: { entity_id: string; message: string } }[];
    };
    expect(doorLogAutomationId('haustuer')).toBe('hapulse_haustuer_verlauf_haustuer');
    expect(a.triggers[0]!.event_type).toBe('esphome.haustuer_finger');
    expect(a.actions[0]!.action).toBe('logbook.log');
    expect(a.actions[0]!.data.entity_id).toBe('lock.haustuer');
    for (const kind of DOOR_EVENT_KINDS) expect(a.actions[0]!.data.message).toContain(`a == '${kind}'`);
  });
  it('the demo automation carries the id the page looks for', () => {
    const e = withDoorDemoEntities(DEMO_ENTITIES);
    expect(Object.values(e).some((x) => x.entity_id.startsWith('automation.') && x.attributes['id'] === doorLogAutomationId(DOOR_DEMO_STEM))).toBe(true);
  });
});

describe('hints', () => {
  const doorControllers = [{ lock: 'lock.haustuer', lockout: 'binary_sensor.haustuer_fingersperre' }];
  const base = { now: Date.parse('2026-12-22T10:00:00Z'), hidden: [] as string[], doorControllers };

  it('the buzzer is no unlocked lock', () => {
    const r = collectHints([ent('lock.haustuer', 'unlocked'), ent('binary_sensor.haustuer_fingersperre', 'off')], base);
    expect(r.hints).toEqual([]);
    // without the option it still is (other houses, the native app)
    expect(collectHints([ent('lock.haustuer', 'unlocked')], { now: base.now, hidden: [] }).hints.map((h) => h.kind)).toEqual(['lock-open']);
  });
  it('offline and the finger lockout are warnings', () => {
    const r = collectHints([ent('lock.haustuer', 'unavailable'), ent('binary_sensor.haustuer_fingersperre', 'on')], base);
    expect(r.hints.map((h) => [h.kind, h.severity])).toEqual([
      ['door-controller-offline', 'warning'],
      ['door-finger-lockout', 'warning'],
    ]);
  });
});

describe('rights', () => {
  it('everyone signed in opens and sees the activity, admins the technology', () => {
    expect(doorRights({ is_admin: false })).toEqual({ open: true, activity: true, resetLockout: true, light: true, admin: false });
    expect(doorRights({ is_admin: true }).admin).toBe(true);
    expect(doorRights(null).open).toBe(false);
  });
});
