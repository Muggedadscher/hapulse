/**
 * [fork] A door controller in the demo house ("Garden Gate"): its registry entries, entities and activity, and what
 * its actions do there: open, fingers and guests, an enrolment with its steps. With a door contact beside it. Kept out of
 * core's demo house (`DEMO_REGISTRIES`, `DEMO_ENTITIES`), which the native app copies (the app's own demo door:
 * `DemoDoor.swift`).
 */

import {
  DOOR_ENTITY_NAMES, DOOR_LOG_TEXT, doorBuzzTime, doorFingerStored, doorGuestUntil, doorLogAutomationId, sameDoorName,
} from '@hapulse/core';
import type { EntityRegistryEntry, HassEntity, HassEntityMap, RawLogbookRow, Registries } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';

export const DOOR_DEMO_STEM = 'garden_gate';
const DEVICE = 'dev_gate_controller';
const CONTACT_DEVICE = 'dev_gate_contact';

const E = {
  lock: 'lock.garden_gate',
  enroll: 'sensor.garden_gate_anlernen',
  enrollProgress: 'sensor.garden_gate_anlernen_fortschritt',
  lastOpened: 'sensor.garden_gate_zuletzt_geoeffnet',
  lockout: 'binary_sensor.garden_gate_fingersperre',
  lockoutUntil: 'sensor.garden_gate_fingersperre_bis',
  brightness: 'number.garden_gate_helligkeit',
  fingerCount: 'sensor.garden_gate_anzahl_finger',
  button: 'event.garden_gate_klingeltaster',
  uptime: 'sensor.garden_gate_laufzeit',
  ip: 'sensor.garden_gate_ip_adresse',
  restart: 'button.garden_gate_neustart',
  health: 'sensor.garden_gate_zustand',
} as const;

const CONTACT = 'binary_sensor.garden_gate_contact';
const CONTACT_BATTERY = 'sensor.garden_gate_contact_battery';
/** The demo's door contact, chosen from the start (`useDoorContact`). */
export const DOOR_DEMO_CONTACTS: Readonly<Record<string, string>> = { [DEVICE]: CONTACT };

const LOG_AUTOMATION = 'automation.garden_gate_verlauf_fur_hapulse';

function reg(entity_id: string, original_name: string | null, entity_category: EntityRegistryEntry['entity_category'] = null): EntityRegistryEntry {
  return {
    entity_id, area_id: null, device_id: DEVICE, entity_category, hidden_by: null, disabled_by: null,
    original_name, icon: null, platform: 'esphome',
  };
}

function contactReg(entity_id: string, entity_category: EntityRegistryEntry['entity_category'] = null): EntityRegistryEntry {
  return { ...reg(entity_id, null, entity_category), device_id: CONTACT_DEVICE, platform: 'mqtt' };
}

/** The demo registries with the controller. */
export function withDoorDemoRegistries(base: Registries): Registries {
  return {
    ...base,
    devices: [
      ...base.devices,
      { id: DEVICE, area_id: null, name: 'Garden Gate', manufacturer: 'Espressif', model: 'esp32-s3', sw_version: '2026.12.1 (Dec 19 2026, 21:04:10)' },
      { id: CONTACT_DEVICE, area_id: null, name: 'Garden Gate Contact', manufacturer: 'Demo', model: 'Contact' },
    ],
    entities: [
      ...base.entities,
      reg(E.lock, null),
      reg(E.enroll, DOOR_ENTITY_NAMES.enroll),
      reg(E.enrollProgress, DOOR_ENTITY_NAMES.enrollProgress),
      reg(E.lastOpened, DOOR_ENTITY_NAMES.lastOpened),
      reg(E.lockout, DOOR_ENTITY_NAMES.lockout),
      reg(E.lockoutUntil, DOOR_ENTITY_NAMES.lockoutUntil),
      reg(E.brightness, DOOR_ENTITY_NAMES.brightness, 'config'),
      reg(E.fingerCount, DOOR_ENTITY_NAMES.fingerCount),
      reg(E.button, DOOR_ENTITY_NAMES.button),
      reg(E.uptime, DOOR_ENTITY_NAMES.uptime, 'diagnostic'),
      reg(E.ip, DOOR_ENTITY_NAMES.ip, 'diagnostic'),
      reg(E.restart, DOOR_ENTITY_NAMES.restart, 'diagnostic'),
      reg(E.health, DOOR_ENTITY_NAMES.health, 'diagnostic'),
      contactReg(CONTACT),
      contactReg(CONTACT_BATTERY, 'diagnostic'),
    ],
  };
}

function ent(entity_id: string, state: string, attributes: Record<string, unknown>, changedAgoMs = 3_600_000): HassEntity {
  const at = new Date(Date.now() - changedAgoMs).toISOString();
  return { entity_id, state, attributes, last_changed: at, last_updated: at, context: { id: 'demo', parent_id: null, user_id: null } };
}

/** The demo entities with the controller (and its activity automation, so the demo shows names and wrong fingers). */
export function withDoorDemoEntities(base: HassEntityMap): HassEntityMap {
  resetDoorDemo();
  return {
    ...base,
    [E.lock]: ent(E.lock, 'locked', { friendly_name: 'Garden Gate', supported_features: 0 }, 42 * 60_000),
    [E.enroll]: ent(E.enroll, 'bereit', { friendly_name: 'Garden Gate Anlernen' }),
    [E.enrollProgress]: ent(E.enrollProgress, '0', { friendly_name: 'Garden Gate Anlernen Fortschritt', unit_of_measurement: '%' }),
    [E.lastOpened]: ent(E.lastOpened, 'Bob', { friendly_name: 'Garden Gate Zuletzt geöffnet' }, 42 * 60_000),
    [E.lockout]: ent(E.lockout, 'off', { friendly_name: 'Garden Gate Fingersperre' }),
    [E.lockoutUntil]: ent(E.lockoutUntil, 'unknown', { friendly_name: 'Garden Gate Fingersperre bis' }),
    [E.brightness]: ent(E.brightness, '40', { friendly_name: 'Garden Gate Helligkeit', min: 10, max: 100, step: 5, mode: 'slider', unit_of_measurement: '%' }),
    [E.fingerCount]: ent(E.fingerCount, String(fingerCount()), { friendly_name: 'Garden Gate Anzahl Finger', state_class: 'measurement' }),
    [E.button]: ent(E.button, new Date(Date.now() - 54 * 60_000).toISOString(), { friendly_name: 'Garden Gate Klingeltaster', device_class: 'button', event_types: ['gedrueckt'], event_type: 'gedrueckt' }),
    [E.uptime]: ent(E.uptime, String(3 * 86_400 + 4 * 3600), { friendly_name: 'Garden Gate Laufzeit', unit_of_measurement: 's', device_class: 'duration', state_class: 'total_increasing' }),
    [E.ip]: ent(E.ip, '192.0.2.40', { friendly_name: 'Garden Gate IP-Adresse' }),
    [E.restart]: ent(E.restart, 'unknown', { friendly_name: 'Garden Gate Neustart', device_class: 'restart' }),
    [E.health]: ent(E.health, 'in_ordnung', { friendly_name: 'Garden Gate Zustand' }),
    [CONTACT]: ent(CONTACT, 'off', { friendly_name: 'Garden Gate Contact', device_class: 'door' }, 42 * 60_000),
    [CONTACT_BATTERY]: ent(CONTACT_BATTERY, '82', { friendly_name: 'Garden Gate Contact Battery', device_class: 'battery', unit_of_measurement: '%' }),
    [LOG_AUTOMATION]: ent(LOG_AUTOMATION, 'on', { friendly_name: 'Garden Gate: Verlauf für HAPulse', id: doorLogAutomationId(DOOR_DEMO_STEM) }),
  };
}

function line(kind: keyof typeof DOOR_LOG_TEXT, p = '', f = '', s = ''): string {
  return DOOR_LOG_TEXT[kind]
    .replace(' · {f}', f ? ` · ${f}` : '')
    .replace('{p}', p)
    .replace('{f}', f)
    .replace('{n}', '3')
    .replace('{s}', s);
}

/** Openings from this session's demo page, newest first. */
const demoOpenings: RawLogbookRow[] = [];

/** The demo's activity: logbook lines of the last days (seconds, like Home Assistant), the contact's changes, rings (ms). */
export function doorDemoActivity(now = Date.now()): { lockRows: RawLogbookRow[]; contactRows: RawLogbookRow[]; rings: number[] } {
  const index = doorFingerStored('index', 'right');
  const thumb = doorFingerStored('thumb', 'right');
  const ago = (min: number) => (now - min * 60_000) / 1000;
  const lockRows: RawLogbookRow[] = [
    ...demoOpenings,
    { when: ago(42), message: line('erkannt', 'Bob', index) },
    { when: ago(52), message: line('geoeffnet', 'Alice (HAPulse)') },
    { when: ago(180), message: line('erkannt', 'Alice', thumb) },
    { when: ago(60 * 20), message: line('unbekannt') },
    { when: ago(60 * 20 + 1), message: line('unbekannt') },
    { when: ago(60 * 22), message: line('erkannt', 'Grandma Ruth', index) },
    { when: ago(60 * 30), message: line('angelernt', 'Grandma Ruth', index) },
    { when: ago(60 * 44), message: line('erkannt', 'Bob', thumb) },
    { when: ago(60 * 50), message: line('geoeffnet', 'Home Assistant') },
    // as far back as Home Assistant keeps them: only then a finger can be "Seit 10 Tagen nicht"
    { when: ago(60 * 24 * 9.5), message: line('geoeffnet', 'Home Assistant') },
  ];
  const rings = [now - 54 * 60_000, now - 140 * 60_000, now - 60 * 50 * 60_000 - 60_000];
  const contactRows: RawLogbookRow[] = [{ when: ago(1506), state: 'on' }, { when: ago(1500), state: 'off' }];
  return { lockRows, contactRows, rings };
}

// ---------------------------------------------------------------------------
// Fingers and guests
// ---------------------------------------------------------------------------

interface DemoFinger { name: string; fach: number; angelernt: number }
interface DemoPerson { name: string; bis: number; finger: DemoFinger[] }

const SLOTS = 200;
const DAY_MS = 86_400_000;
let persons: DemoPerson[] = [];
let enrollTimers: ReturnType<typeof setTimeout>[] = [];

function resetDoorDemo(now = Date.now()): void {
  enrollTimers.forEach(clearTimeout);
  enrollTimers = [];
  demoOpenings.length = 0;
  const f = (finger: Parameters<typeof doorFingerStored>[0], hand: Parameters<typeof doorFingerStored>[1], fach: number, days: number): DemoFinger => ({
    name: doorFingerStored(finger, hand), fach, angelernt: Math.round((now - days * DAY_MS) / 1000),
  });
  persons = [
    { name: 'person.alice', bis: 0, finger: [f('thumb', 'right', 0, 9), f('index', 'right', 1, 9)] },
    { name: 'person.bob', bis: 0, finger: [f('index', 'right', 2, 8), f('thumb', 'right', 3, 8), f('index', 'left', 4, 3)] },
    { name: 'Grandma Ruth', bis: doorGuestUntil('date', now, now + 14 * DAY_MS), finger: [f('index', 'right', 5, 1.25)] },
    { name: 'Painter Weber', bis: doorGuestUntil('date', now, now - 3 * DAY_MS), finger: [f('thumb', 'right', 6, 12)] },
  ];
}

function contactInUse(): HassEntity | undefined {
  return useSettingsStore.getState().customization.doorContacts[DEVICE] === null ? undefined : useEntityStore.getState().entities[CONTACT];
}

function fingerCount(): number {
  return persons.reduce((n, p) => n + p.finger.length, 0);
}

/** The demo's answer of `finger_liste`. */
export function doorDemoFingers(): unknown {
  return {
    faecher: SLOTS,
    frei: SLOTS - fingerCount(),
    finger_gesamt: fingerCount(),
    teil: 1,
    teile: 1,
    personen: persons.map((p) => ({ name: p.name, bis: p.bis, finger: p.finger.map((f) => ({ ...f, abdruck: true })) })),
    ohne_name: [],
  };
}

function patch(id: string, state: string): void {
  const { entities, setEntities } = useEntityStore.getState();
  const cur = entities[id];
  if (!cur) return;
  const at = new Date().toISOString();
  setEntities({ ...entities, [id]: { ...cur, state, last_changed: cur.state === state ? cur.last_changed : at, last_updated: at } });
}

/** The result of an enrolment stands for 10 s; by then the sensor is free again. */
function enrolling(): boolean {
  return enrollTimers.length > 0 && useEntityStore.getState().entities[E.enroll]?.state !== 'fertig';
}

/** A change to the fingers; the controller's own words when it refuses one, else null. */
function changeFingers(action: string, data: Record<string, unknown>): string | null {
  const text = (key: string) => String(data[key] ?? '');
  if (enrolling()) return 'Es wird gerade ein Finger angelernt';
  const p = persons.find((x) => sameDoorName(x.name, text('person')));
  if (!p) return 'Diese Person gibt es nicht';
  if (action === 'person_loeschen') persons = persons.filter((x) => x !== p);
  else if (action === 'person_ablauf') p.bis = Number(data['bis'] ?? 0);
  else if (action === 'person_umbenennen') {
    if (persons.some((x) => x !== p && sameDoorName(x.name, text('neu')))) return 'Den Namen gibt es schon';
    p.name = text('neu');
  } else {
    const f = p.finger.find((x) => sameDoorName(x.name, text('finger')));
    if (!f) return 'Diesen Finger gibt es nicht';
    if (action === 'finger_loeschen') {
      p.finger = p.finger.filter((x) => x !== f);
      if (p.finger.length === 0) persons = persons.filter((x) => x !== p);
    } else {
      if (p.finger.some((x) => x !== f && sameDoorName(x.name, text('neu')))) return 'Den Namen gibt es schon';
      f.name = text('neu');
    }
  }
  patch(E.fingerCount, String(fingerCount()));
  return null;
}

/** What the sensor says while a finger is enrolled: seconds before the step, "Anlernen", its progress. */
const ENROLL_STEPS: readonly (readonly [number, string, number])[] = [
  [0.3, 'auflegen', 0], [2.5, 'abheben', 50], [1.5, 'nochmal_auflegen', 50], [2, 'abheben', 100], [0.4, 'fertig', 100], [10, 'bereit', 0],
];

function endEnroll(): void {
  enrollTimers.forEach(clearTimeout);
  enrollTimers = [];
}

function enroll(data: Record<string, unknown>): string | null {
  if (enrolling()) return 'Es wird gerade ein Finger angelernt';
  endEnroll();
  let wait = 0;
  enrollTimers = ENROLL_STEPS.map(([seconds, state, percent]) => {
    wait += seconds * 1000;
    return setTimeout(() => {
      if (state === 'fertig') {
        const name = String(data['person'] ?? '');
        let p = persons.find((x) => sameDoorName(x.name, name));
        if (!p) persons.push((p = { name, bis: 0, finger: [] }));
        p.bis = Number(data['bis'] ?? 0);
        const used = new Set(persons.flatMap((x) => x.finger.map((f) => f.fach)));
        let fach = 0;
        while (used.has(fach)) fach++;
        p.finger.push({ name: String(data['finger'] ?? ''), fach, angelernt: Math.round(Date.now() / 1000) });
        patch(E.fingerCount, String(fingerCount()));
      }
      patch(E.enrollProgress, String(percent));
      patch(E.enroll, state);
      if (state === 'bereit') enrollTimers = [];
    }, wait);
  });
  return null;
}

/** The demo's answer to the controller's actions (the entities change as on the real controller); its words when it refuses. */
export function applyDoorDemo(action: string, data: Record<string, unknown>): string | null {
  switch (action) {
    case 'tuer_oeffnen':
      demoOpenings.unshift({ when: Date.now() / 1000, message: line('geoeffnet', String(data['quelle'] ?? 'Home Assistant')) });
      patch(E.lastOpened, String(data['quelle'] ?? 'Home Assistant'));
      patch(E.lock, 'unlocked');
      // with the door contact until the door opens, which nobody does here
      setTimeout(() => patch(E.lock, 'locked'), doorBuzzTime(contactInUse()) * 1000);
      return null;
    case 'sperre_aufheben':
      patch(E.lockout, 'off');
      patch(E.lockoutUntil, 'unknown');
      return null;
    case 'finger_anlernen':
      return enroll(data);
    case 'anlernen_abbrechen':
      if (enrollTimers.length > 0) {
        endEnroll();
        patch(E.enroll, 'bereit');
        patch(E.enrollProgress, '0');
      }
      return null;
    default:
      return changeFingers(action, data);
  }
}

/** Number and button calls of the demo controller (core's demo knows neither). */
export function applyDoorDemoEntity(entityId: string, value?: number): void {
  if (entityId !== E.brightness || value === undefined) return;
  const cur = useEntityStore.getState().entities[entityId];
  if (!cur) return;
  useEntityStore.getState().setEntities({ ...useEntityStore.getState().entities, [entityId]: { ...cur, state: String(value) } });
}
