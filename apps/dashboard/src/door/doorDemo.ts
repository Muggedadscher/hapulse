/**
 * [fork] A door controller in the demo house ("Garden Gate"): its registry entries, entities and activity, and what
 * its actions do there. Kept out of core's demo house (`DEMO_REGISTRIES`, `DEMO_ENTITIES`), which the native app copies.
 */

import { DOOR_ENTITY_NAMES, DOOR_LOG_TEXT, doorLogAutomationId } from '@hapulse/core';
import type { EntityRegistryEntry, HassEntity, HassEntityMap, RawLogbookRow, Registries } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';

export const DOOR_DEMO_STEM = 'garden_gate';
const DEVICE = 'dev_gate_controller';

const E = {
  lock: 'lock.garden_gate',
  enroll: 'sensor.garden_gate_anlernen',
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

const LOG_AUTOMATION = 'automation.garden_gate_verlauf_fur_hapulse';

function reg(entity_id: string, original_name: string | null, entity_category: EntityRegistryEntry['entity_category'] = null): EntityRegistryEntry {
  return {
    entity_id, area_id: null, device_id: DEVICE, entity_category, hidden_by: null, disabled_by: null,
    original_name, icon: null, platform: 'esphome',
  };
}

/** The demo registries with the controller. */
export function withDoorDemoRegistries(base: Registries): Registries {
  return {
    ...base,
    devices: [...base.devices, { id: DEVICE, area_id: null, name: 'Garden Gate', manufacturer: 'Espressif', model: 'esp32-s3', sw_version: '2026.12.1 (Dec 19 2026, 21:04:10)' }],
    entities: [
      ...base.entities,
      reg(E.lock, null),
      reg(E.enroll, DOOR_ENTITY_NAMES.enroll),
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
    ],
  };
}

function ent(entity_id: string, state: string, attributes: Record<string, unknown>, changedAgoMs = 3_600_000): HassEntity {
  const at = new Date(Date.now() - changedAgoMs).toISOString();
  return { entity_id, state, attributes, last_changed: at, last_updated: at, context: { id: 'demo', parent_id: null, user_id: null } };
}

/** The demo entities with the controller (and its activity automation, so the demo shows names and wrong fingers). */
export function withDoorDemoEntities(base: HassEntityMap): HassEntityMap {
  return {
    ...base,
    [E.lock]: ent(E.lock, 'locked', { friendly_name: 'Garden Gate', supported_features: 0 }, 42 * 60_000),
    [E.enroll]: ent(E.enroll, 'bereit', { friendly_name: 'Garden Gate Anlernen' }),
    [E.lastOpened]: ent(E.lastOpened, 'Bob', { friendly_name: 'Garden Gate Zuletzt geöffnet' }, 42 * 60_000),
    [E.lockout]: ent(E.lockout, 'off', { friendly_name: 'Garden Gate Fingersperre' }),
    [E.lockoutUntil]: ent(E.lockoutUntil, 'unknown', { friendly_name: 'Garden Gate Fingersperre bis' }),
    [E.brightness]: ent(E.brightness, '40', { friendly_name: 'Garden Gate Helligkeit', min: 10, max: 100, step: 5, mode: 'slider', unit_of_measurement: '%' }),
    [E.fingerCount]: ent(E.fingerCount, '7', { friendly_name: 'Garden Gate Anzahl Finger', state_class: 'measurement' }),
    [E.button]: ent(E.button, new Date(Date.now() - 54 * 60_000).toISOString(), { friendly_name: 'Garden Gate Klingeltaster', device_class: 'button', event_types: ['gedrueckt'], event_type: 'gedrueckt' }),
    [E.uptime]: ent(E.uptime, String(3 * 86_400 + 4 * 3600), { friendly_name: 'Garden Gate Laufzeit', unit_of_measurement: 's', device_class: 'duration', state_class: 'total_increasing' }),
    [E.ip]: ent(E.ip, '192.0.2.40', { friendly_name: 'Garden Gate IP-Adresse' }),
    [E.restart]: ent(E.restart, 'unknown', { friendly_name: 'Garden Gate Neustart', device_class: 'restart' }),
    [E.health]: ent(E.health, 'in_ordnung', { friendly_name: 'Garden Gate Zustand' }),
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

/** The demo's activity: logbook lines of the last days (seconds, like Home Assistant) and rings (ms). */
export function doorDemoActivity(now = Date.now()): { lockRows: RawLogbookRow[]; rings: number[] } {
  const ago = (min: number) => (now - min * 60_000) / 1000;
  const lockRows: RawLogbookRow[] = [
    ...demoOpenings,
    { when: ago(42), message: line('erkannt', 'Bob', 'Right index') },
    { when: ago(52), message: line('geoeffnet', 'Alice (HAPulse)') },
    { when: ago(180), message: line('erkannt', 'Alice', 'Right thumb') },
    { when: ago(60 * 20), message: line('unbekannt') },
    { when: ago(60 * 20 + 1), message: line('unbekannt') },
    { when: ago(60 * 22), message: line('erkannt', 'Grandma Ruth', '') },
    { when: ago(60 * 30), message: line('angelernt', 'Grandma Ruth', 'Finger 1') },
    { when: ago(60 * 44), message: line('erkannt', 'Bob', 'Right thumb') },
    { when: ago(60 * 50), message: line('geoeffnet', 'Home Assistant') },
  ];
  const rings = [now - 54 * 60_000, now - 140 * 60_000, now - 60 * 50 * 60_000 - 60_000];
  return { lockRows, rings };
}

/** The demo's answer to the controller's actions (the entities change as on the real controller). */
export function applyDoorDemo(action: string, data: Record<string, unknown>): void {
  const store = useEntityStore.getState();
  const patch = (id: string, state: string, attrs?: Record<string, unknown>) => {
    const cur = store.entities[id];
    if (!cur) return;
    const at = new Date().toISOString();
    useEntityStore.getState().setEntities({
      ...useEntityStore.getState().entities,
      [id]: { ...cur, state, attributes: { ...cur.attributes, ...attrs }, last_changed: cur.state === state ? cur.last_changed : at, last_updated: at },
    });
  };
  if (action === 'tuer_oeffnen') {
    demoOpenings.unshift({ when: Date.now() / 1000, message: line('geoeffnet', String(data['quelle'] ?? 'Home Assistant')) });
    patch(E.lastOpened, String(data['quelle'] ?? 'Home Assistant'));
    patch(E.lock, 'unlocked');
    setTimeout(() => patch(E.lock, 'locked'), 4_000);
  } else if (action === 'sperre_aufheben') {
    patch(E.lockout, 'off');
    patch(E.lockoutUntil, 'unknown');
  }
}

/** Number and button calls of the demo controller (core's demo knows neither). */
export function applyDoorDemoEntity(entityId: string, value?: number): void {
  if (entityId !== E.brightness || value === undefined) return;
  const cur = useEntityStore.getState().entities[entityId];
  if (!cur) return;
  useEntityStore.getState().setEntities({ ...useEntityStore.getState().entities, [entityId]: { ...cur, state: String(value) } });
}
