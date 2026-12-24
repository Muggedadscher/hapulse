/**
 * [fork] The devices page's and a device window's rules, as in the native app (HAPulseKit `Home/Devices.swift`,
 * `DeviceLook`): symbol and colour of a device, rooms, search, hiding and what a row of the window offers. DOM-free; the
 * words come from the caller.
 */

import { buildDeviceModels } from './devices.js';
import type { DeviceEntityCategory, DeviceEntityRef, DeviceModel } from './devices.js';
import { domainOf } from './domain.js';
import { garageCanAct, garageCanStop, garageStatus, isGarageDoor } from './garage.js';
import { humidifierTone } from './humidifier.js';
import { climateTone } from './roomGlance.js';
import type { HassEntity, HassEntityMap, Registries } from './types.js';

type EntityOf = (id: string) => HassEntity | undefined;

// ---------------------------------------------------------------------------
// Symbol and state
// ---------------------------------------------------------------------------

/** What a device is, the most telling part first. A switch, a number or a button says little about it. */
const MAIN_PARTS = [
  'alarm_control_panel', 'lock', 'climate', 'humidifier', 'vacuum', 'cover', 'media_player', 'fan', 'light', 'camera', 'weather', 'person',
];
const PART_SYMBOL: Record<string, string> = {
  light: 'lightbulb', switch: 'plug', fan: 'fan', climate: 'thermometer', humidifier: 'droplets', cover: 'blinds', lock: 'lock',
  media_player: 'speaker', camera: 'video', sensor: 'gauge', binary_sensor: 'gauge', alarm_control_panel: 'shield-check',
  scene: 'sparkles', person: 'user', weather: 'cloud-sun', sun: 'sun', button: 'circle-dot',
};

export type DeviceTone = 'yellow' | 'orange' | 'blue' | 'teal' | 'green' | 'red';

export interface DeviceLook {
  /** the symbol's Lucide name */
  icon: string;
  /** the colour of what it does now; null: off, nothing to say, or not reachable */
  tone: DeviceTone | null;
}

function toneOf(e: HassEntity): DeviceTone | null {
  const on = e.state === 'on';
  switch (domainOf(e.entity_id)) {
    case 'light':
      return on ? 'yellow' : null;
    case 'switch':
      return on ? 'green' : null;
    case 'fan':
      return on ? 'teal' : null;
    case 'media_player':
      return e.state === 'playing' ? 'blue' : null;
    case 'vacuum':
      return e.state === 'cleaning' ? 'green' : null;
    case 'lock':
      return e.state === 'unlocked' || e.state === 'open' ? 'red' : null;
    case 'cover':
      return isGarageDoor(e) && ['open', 'moving'].includes(garageStatus(e.state)) ? 'red' : null;
    case 'humidifier':
      return humidifierTone(e) === 'active' ? 'blue' : null;
    case 'climate': {
      const tone = climateTone(e);
      return tone === 'heat' ? 'orange' : tone === 'cool' ? 'blue' : null;
    }
    default:
      return null;
  }
}

/** The main part decides: a thermostat with three number fields is a thermometer. */
export function deviceLook(device: DeviceModel, entityOf: EntityOf): DeviceLook {
  // its settings and diagnoses do not make a device (the status light of a loudspeaker)
  const own = device.entities.filter((r) => r.category === 'controls' || r.category === 'sensors');
  const part = MAIN_PARTS.find((p) => own.some((r) => r.domain === p));
  const main = part ?? device.primaryDomain ?? '';
  const live = own.filter((r) => r.domain === main).flatMap((r) => entityOf(r.entity_id) ?? []);
  const icon =
    main === 'cover' && live.some((e) => isGarageDoor(e)) ? 'warehouse'
      : !part && device.integrations.includes('mobile_app') ? 'smartphone'
        : (PART_SYMBOL[main] ?? 'cpu');
  let tone: DeviceTone | null = null;
  for (const e of live) tone ??= toneOf(e);
  return { icon, tone };
}

/** Nothing of the device answers. */
export function deviceUnavailable(device: DeviceModel, entityOf: EntityOf): boolean {
  return device.entities.length > 0 && device.entities.every((r) => (entityOf(r.entity_id)?.state ?? 'unavailable') === 'unavailable');
}

// ---------------------------------------------------------------------------
// Hiding
// ---------------------------------------------------------------------------

/** Every entity of the device is hidden: then the page leaves it out. */
export function deviceHidden(device: DeviceModel, hidden: ReadonlySet<string>): boolean {
  return device.entities.length > 0 && device.entities.every((r) => hidden.has(r.entity_id));
}

/** The stored list of hidden entities after hiding or showing `ids`: the others keep their place, new ones go to the end. */
export function hideEntities(ids: readonly string[], hide: boolean, stored: readonly string[]): string[] {
  return hide ? [...new Set([...stored, ...ids])] : stored.filter((id) => !ids.includes(id));
}

/** One device as it is in the registries now; null when it is gone or nothing of it has a state. */
export function deviceModel(id: string, registries: Registries, entities: HassEntityMap, hidden: string[] = []): DeviceModel | null {
  const own = {
    areas: registries.areas,
    devices: registries.devices.filter((d) => d.id === id),
    entities: registries.entities.filter((e) => e.device_id === id),
  };
  return buildDeviceModels(own, entities, hidden)[0] ?? null;
}

// ---------------------------------------------------------------------------
// The page: rooms, search
// ---------------------------------------------------------------------------

/** One room of the list; `id` null = the devices without a room, always last. */
export interface DeviceSection {
  id: string | null;
  name: string | null;
  devices: DeviceModel[];
}

/** The devices by room, in the order they come. A room that Home Assistant no longer knows counts as none. */
export function deviceSections(devices: readonly DeviceModel[]): DeviceSection[] {
  const byRoom = new Map<string | null, DeviceSection>();
  for (const d of devices) {
    const id = d.areaName === null ? null : d.areaId;
    const section = byRoom.get(id);
    if (section) section.devices.push(d);
    else byRoom.set(id, { id, name: d.areaName, devices: [d] });
  }
  return [...byRoom.values()];
}

/** The rooms in columns, each below the shortest one so far, so they read from left to right. */
export function deviceColumns(sections: readonly DeviceSection[], count: number): DeviceSection[][] {
  const columns = Array.from({ length: Math.max(1, count) }, () => ({ sections: [] as DeviceSection[], rows: 0 }));
  for (const s of sections) {
    const shortest = columns.reduce((a, b) => (b.rows < a.rows ? b : a));
    shortest.sections.push(s);
    // the head with its gap counts about as much as a row
    shortest.rows += s.devices.length + 1;
  }
  return columns.map((c) => c.sections);
}

/** What the person set; '' = all. */
export interface DeviceFilter {
  text: string;
  room: string;
  integration: string;
}

export interface DeviceOption {
  id: string;
  label: string;
}

/**
 * Search and filters over a list of devices. Built once per list: the text of 1,300 entities is not put together again for
 * every letter typed. `label`: an integration's readable name.
 */
export function deviceSearch(devices: readonly DeviceModel[], label: (integration: string) => string, locale: string) {
  const texts = devices.map((d) =>
    [
      d.name, d.areaName ?? '', d.manufacturer ?? '', d.model ?? '', ...d.integrations.map(label),
      ...d.entities.map((e) => e.name), ...d.entities.map((e) => e.entity_id),
    ].join(' ').toLowerCase(),
  );
  const rooms = new Map<string, string>();
  for (const d of devices) if (d.areaId && d.areaName) rooms.set(d.areaId, d.areaName);
  const sorted = (options: DeviceOption[], by?: string) => options.sort((a, b) => a.label.localeCompare(b.label, by));
  return {
    /** the rooms and integrations that have a device, by name */
    rooms: sorted([...rooms].map(([id, name]) => ({ id, label: name }))),
    integrations: sorted([...new Set(devices.flatMap((d) => d.integrations))].map((id) => ({ id, label: label(id) })), locale),
    matches({ text, room, integration }: DeviceFilter): DeviceModel[] {
      const q = text.trim().toLowerCase();
      return devices.filter(
        (d, i) => (!room || d.areaId === room) && (!integration || d.integrations.includes(integration)) && (!q || texts[i]!.includes(q)),
      );
    },
  };
}

// ---------------------------------------------------------------------------
// The window
// ---------------------------------------------------------------------------

const CATEGORIES: DeviceEntityCategory[] = ['controls', 'sensors', 'config', 'diagnostic'];

/** The window's groups that have an entity. */
export function deviceGroups(entities: readonly DeviceEntityRef[]): { category: DeviceEntityCategory; entities: DeviceEntityRef[] }[] {
  return CATEGORIES.map((category) => ({ category, entities: entities.filter((e) => e.category === category) })).filter(
    (g) => g.entities.length > 0,
  );
}

const WORD = /[\p{L}\p{N}]/u;

/**
 * An entity's name in its device's window: without the device's name in front, which the window's head already says ("Air
 * Filter Child lock" → "Child lock"). The entity that carries the device's own name keeps it.
 */
export function deviceRowName(name: string, device: string): string {
  if (!device || name.slice(0, device.length).toLowerCase() !== device.toLowerCase()) return name;
  const rest = name.slice(device.length);
  // "Lamp" is not the front of "Lampshade"
  if (!rest || WORD.test(rest[0]!)) return name;
  const start = rest.search(WORD);
  return start < 0 ? name : rest[start]!.toUpperCase() + rest.slice(start + 1);
}

/** What a row of the window offers. */
export type DeviceRowControl =
  | { kind: 'toggle'; on: boolean }
  | { kind: 'lock'; locked: boolean }
  | { kind: 'climate'; target: number }
  | { kind: 'number'; number: NumberStep }
  | { kind: 'garage'; canOpen: boolean; canStop: boolean; canClose: boolean }
  | { kind: 'cover' }
  | { kind: 'media'; playing: boolean }
  | { kind: 'vacuum'; cleaning: boolean }
  | { kind: 'choice'; current: string; options: string[] }
  | { kind: 'press' }
  | { kind: 'activate' }
  | { kind: 'run' }
  /** only the state, as text */
  | { kind: 'state' };

const TOGGLES = new Set(['light', 'switch', 'fan', 'input_boolean', 'humidifier', 'siren']);

export function deviceRowControl(e: HassEntity): DeviceRowControl {
  const domain = domainOf(e.entity_id);
  if (TOGGLES.has(domain)) return { kind: 'toggle', on: e.state === 'on' };
  switch (domain) {
    case 'lock':
      return { kind: 'lock', locked: e.state === 'locked' };
    case 'climate': {
      const target = e.attributes.temperature;
      return typeof target === 'number' ? { kind: 'climate', target } : { kind: 'state' };
    }
    case 'number':
    case 'input_number': {
      const number = numberStep(e);
      return number ? { kind: 'number', number } : { kind: 'state' };
    }
    case 'cover':
      return isGarageDoor(e)
        ? { kind: 'garage', canOpen: garageCanAct(e, 'open'), canStop: garageCanStop(e), canClose: garageCanAct(e, 'close') }
        : { kind: 'cover' };
    case 'media_player':
      return { kind: 'media', playing: e.state === 'playing' };
    case 'vacuum':
      return { kind: 'vacuum', cleaning: e.state === 'cleaning' };
    case 'select':
    case 'input_select': {
      const options = Array.isArray(e.attributes.options) ? (e.attributes.options as string[]) : [];
      // a state that is no option (unknown) stays readable as the current choice
      return { kind: 'choice', current: e.state, options: options.includes(e.state) ? options : [e.state, ...options] };
    }
    case 'button':
    case 'input_button':
      return { kind: 'press' };
    case 'scene':
      return { kind: 'activate' };
    case 'script':
      return { kind: 'run' };
    default:
      return { kind: 'state' };
  }
}

/** A `number` or `input_number` with its grid. */
export interface NumberStep {
  value: number;
  step: number;
  min: number;
  max: number;
  unit: string | null;
}

export function numberStep(e: HassEntity): NumberStep | null {
  const num = (v: unknown, fallback: number) => {
    const n = typeof v === 'number' ? v : parseFloat(String(v));
    return Number.isFinite(n) ? n : fallback;
  };
  const value = num(e.state, NaN);
  if (Number.isNaN(value)) return null;
  const { step, min, max, unit_of_measurement: unit } = e.attributes;
  return {
    value, step: num(step, 1), min: num(min, -Infinity), max: num(max, Infinity),
    unit: typeof unit === 'string' && unit ? unit : null,
  };
}

/** The value to send for one step, within min and max, three decimals. */
export function stepNumber(from: number, dir: 1 | -1, { step, min, max }: NumberStep): number {
  return Math.round(Math.min(max, Math.max(min, from + dir * step)) * 1000) / 1000;
}
