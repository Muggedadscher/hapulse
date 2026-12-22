// [fork] Front-door controller (page "Haustür"): core's rules (doorController.ts, the two hints) and the demo controller.
import { describe, expect, it } from 'vitest';
import {
  DEMO_ENTITIES,
  DEMO_REGISTRIES,
  DOOR_EVENT_KINDS,
  DOOR_LOG_TEXT,
  DOOR_SOURCE_MAX_BYTES,
  buildDoorActivity,
  collectHints,
  doorBuzzLeft,
  doorLockState,
  doorLockout,
  doorLogAutomation,
  doorLogAutomationId,
  doorOpenSource,
  doorRights,
  doorServiceStem,
  findDoorControllers,
  groupDoorActivity,
  parseDoorLogMessage,
  splitDoorSource,
} from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { DOOR_DEMO_STEM, doorDemoActivity, withDoorDemoEntities, withDoorDemoRegistries } from '../src/door/doorDemo';

const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, last_changed = ''): HassEntity => ({
  entity_id, state, last_changed, last_updated: last_changed,
  context: { id: '', parent_id: null, user_id: null },
  attributes,
});

describe('findDoorControllers', () => {
  it('finds none in a house without a controller (the menu entry stays hidden)', () => {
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
});

describe('doorOpenSource', () => {
  it('names the person and the app, within the firmware\'s 32 bytes', () => {
    expect(doorOpenSource('Georg')).toBe('Georg (HAPulse)');
    const long = doorOpenSource('Großmutter Müller-Lüdenscheidt');
    expect(new TextEncoder().encode(long).length).toBeLessThanOrEqual(DOOR_SOURCE_MAX_BYTES);
    expect(long.endsWith(' (HAPulse)')).toBe(true);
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
  it('counts the buzzer down from its last change, at most 10 s', () => {
    const at = Date.parse('2026-12-22T10:00:00Z');
    const lock = ent('lock.x', 'unlocked', {}, new Date(at).toISOString());
    expect(doorBuzzLeft(lock, at + 3_000)).toBe(7);
    expect(doorBuzzLeft(lock, at + 60_000)).toBe(0);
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
        { when: s(20 * 60_000), state: 'unlocked' },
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

  it('the demo has a page full of rows', () => {
    const { lockRows, rings } = doorDemoActivity();
    const rows = groupDoorActivity(buildDoorActivity({ lockRows, rings }).items);
    expect(rows.length).toBeGreaterThan(4);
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
