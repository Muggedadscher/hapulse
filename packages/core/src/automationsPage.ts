/**
 * [fork] The automations page's rules, as in the native app (HAPulseKit `Automations`, `AutomationRuns`): the list with
 * its groups, search and figures, and today's runs from Home Assistant's logbook with what started them. DOM-free; the
 * words come from the caller.
 */

import { domainOf } from './domain.js';
import { changeSymbol } from './systemPage.js';
import type { EntityRegistryEntry, HassEntity, HassEntityMap, Registries } from './types.js';

const byText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

// ---------------------------------------------------------------------------
// The list
// ---------------------------------------------------------------------------

/** The group of an automation without any other; stored in the settings under this word, so translated only when shown. */
export const AUTOMATION_GENERAL = 'General';

export interface AutomationItem {
  id: string;
  name: string;
  /** the group's name, or `AUTOMATION_GENERAL` */
  category: string;
  areaId: string | null;
  /** `unavailable`: Home Assistant could not load it */
  state: 'on' | 'off' | 'unavailable';
  lastRun: number | null;
  /** it is working at this moment */
  running: boolean;
}

/** Home Assistant's category (`names`: id → name), else the `category` attribute, else the first word of the entity id. */
export function automationCategory(
  entity: HassEntity,
  entry: Pick<EntityRegistryEntry, 'categories'> | undefined,
  names: Readonly<Record<string, string>>,
): string {
  const id = entry?.categories?.automation;
  const haName = id ? names[id]?.trim() : undefined;
  if (haName) return haName;
  const own = entity.attributes.category as string | undefined;
  if (own) return own;
  const first = entity.entity_id.slice('automation.'.length).split('_')[0] ?? '';
  return first.length > 1 ? first.charAt(0).toUpperCase() + first.slice(1) : AUTOMATION_GENERAL;
}

export function automationItems(
  automations: readonly HassEntity[],
  registries: Registries | null | undefined,
  categoryNames: Readonly<Record<string, string>>,
): AutomationItem[] {
  const entries = new Map((registries?.entities ?? []).map((e) => [e.entity_id, e]));
  const deviceArea = new Map((registries?.devices ?? []).map((d) => [d.id, d.area_id ?? null]));
  return automations.map((e): AutomationItem => {
    const entry = entries.get(e.entity_id);
    const lastRun = Date.parse(String(e.attributes.last_triggered ?? ''));
    return {
      id: e.entity_id,
      name: (e.attributes.friendly_name as string | undefined) ?? e.entity_id.slice('automation.'.length).replace(/_/g, ' '),
      category: automationCategory(e, entry, categoryNames),
      areaId: entry?.area_id ?? (entry?.device_id ? (deviceArea.get(entry.device_id) ?? null) : null),
      state: e.state === 'on' || e.state === 'off' ? e.state : 'unavailable',
      lastRun: Number.isNaN(lastRun) ? null : lastRun,
      running: Number(e.attributes.current) > 0,
    };
  });
}

/** Latest run first, then those that never ran by name. */
export function sortAutomations(items: readonly AutomationItem[], locale: string): AutomationItem[] {
  return [...items].sort((a, b) => {
    if (a.lastRun !== null && b.lastRun !== null) return b.lastRun - a.lastRun || byText(a.id, b.id);
    if (a.lastRun !== null) return -1;
    if (b.lastRun !== null) return 1;
    return a.name.localeCompare(b.name, locale) || byText(a.id, b.id);
  });
}

/** The automations that ran last, latest first. */
export function recentAutomations(items: readonly AutomationItem[], limit: number, locale: string): AutomationItem[] {
  return sortAutomations(items.filter((a) => a.lastRun !== null), locale).slice(0, limit);
}

/**
 * The name inside its own group: "Pool – Automatik nachführen" is "Automatik nachführen" under "Pool". Only when the
 * group's name stands in front with a separator; "Pool-Licht" and "Poolpumpe" stay.
 */
export function automationShortName(name: string, category: string): string {
  const full = name.trim();
  const group = category.trim();
  if (!group || full.slice(0, group.length).toLowerCase() !== group.toLowerCase()) return name;
  const rest = /^(?:\s+[–—-]|\s*[:|])\s+(\S.*)$/su.exec(full.slice(group.length))?.[1];
  return rest ? rest.charAt(0).toUpperCase() + rest.slice(1) : name;
}

export interface AutomationGroup {
  /** the section id (`cat_pool`): what the order and the hidden cards are stored under */
  id: string;
  category: string;
  items: AutomationItem[];
  active: number;
}

/**
 * The groups by name. Home Assistant's category names are free text, so two of them can share an id ("Heizung alt",
 * "Heizung (alt)", any two emoji-only names): later ones get `_2`, `_3`, …
 */
export function automationGroups(items: readonly AutomationItem[], locale: string): AutomationGroup[] {
  const used = new Set<string>();
  return [...new Set(items.map((a) => a.category))]
    .sort((a, b) => a.localeCompare(b, locale) || byText(a, b))
    .map((category) => {
      const base = `cat_${category.toLowerCase().replace(/\s+/g, '_').replace(/[^a-z0-9_]/g, '')}`;
      let id = base;
      for (let n = 2; used.has(id); n++) id = `${base}_${n}`;
      used.add(id);
      const own = sortAutomations(items.filter((a) => a.category === category), locale);
      return { id, category, items: own, active: own.filter((a) => a.state === 'on').length };
    });
}

export interface AutomationSummary {
  total: number;
  active: number;
  /** switched off; what Home Assistant could not load counts for neither */
  disabled: number;
  categories: number;
  last: AutomationItem | undefined;
}

export function automationSummary(items: readonly AutomationItem[], locale: string): AutomationSummary {
  return {
    total: items.length,
    active: items.filter((a) => a.state === 'on').length,
    disabled: items.filter((a) => a.state === 'off').length,
    categories: new Set(items.map((a) => a.category)).size,
    last: recentAutomations(items, 1, locale)[0],
  };
}

export interface AutomationFilter {
  text: string;
  /** an area's id or a category; '' = all */
  room: string;
  category: string;
}

export function matchAutomations(items: readonly AutomationItem[], { text, room, category }: AutomationFilter): AutomationItem[] {
  const q = text.trim().toLowerCase();
  return items.filter(
    (a) =>
      (!category || a.category === category) &&
      (!room || a.areaId === room) &&
      (!q || `${a.name} ${a.id} ${a.category}`.toLowerCase().includes(q)),
  );
}

/** The rooms that have an automation, by name. */
export function automationRooms(
  items: readonly AutomationItem[],
  registries: Registries | null | undefined,
  locale: string,
): { id: string; name: string }[] {
  const names = new Map((registries?.areas ?? []).map((a) => [a.area_id, a.name]));
  return [...new Set(items.flatMap((a) => a.areaId ?? []))]
    .map((id) => ({ id, name: names.get(id) ?? id }))
    .sort((a, b) => a.name.localeCompare(b.name, locale) || byText(a.id, b.id));
}

// ---------------------------------------------------------------------------
// Today's runs
// ---------------------------------------------------------------------------

/**
 * What started a run: an entity's id, or a word without a dot. `system`: Home Assistant started or stopped; `other`:
 * something else, or Home Assistant did not say (started by hand, by a script).
 */
export type AutomationTrigger = string;

export interface AutomationRun {
  id: string;
  when: number;
  /** null: seen live, Home Assistant's logbook has not told yet */
  trigger: AutomationTrigger | null;
}

/** From the logbook's (always English) words: "state of X", "numeric state of X", "X via template", "time", "sunset". */
export function automationTrigger(source: unknown): AutomationTrigger {
  if (typeof source !== 'string') return 'other';
  const id = source.split(/\s+/).find((word) => /^[a-z][a-z0-9_]*\.[a-z0-9_]+$/.test(word));
  if (id) return id === 'sun.sun' ? 'sun' : id;
  const s = source.toLowerCase();
  if (s === 'time' || s.startsWith('time ')) return 'time';
  if (s.startsWith('sun')) return 'sun';
  return s.startsWith('home assistant') ? 'system' : 'other';
}

const SENSOR_SYMBOL: Record<string, string> = {
  temperature: 'thermometer', humidity: 'droplets', power: 'zap', energy: 'zap', current: 'zap', illuminance: 'sun', battery: 'battery',
  pressure: 'gauge', timestamp: 'clock',
};

/** The Lucide symbol; `entity`: the one that started it, as far as Home Assistant still has it. */
export function triggerSymbol(trigger: AutomationTrigger | null, entity: HassEntity | undefined): string {
  switch (trigger) {
    case 'time':
      return 'clock';
    case 'sun':
      return 'sun';
    case 'system':
      return 'power';
    case 'other':
    case null:
      return 'workflow';
  }
  const deviceClass = String(entity?.attributes.device_class);
  switch (domainOf(trigger)) {
    case 'schedule':
      return 'calendar-clock';
    case 'automation':
      return 'workflow';
    case 'person':
      return 'user';
    case 'sensor':
      return SENSOR_SYMBOL[deviceClass] ?? 'activity';
    case 'binary_sensor':
      if (deviceClass === 'motion' || deviceClass === 'occupancy') return 'footprints';
  }
  return entity ? changeSymbol(entity) : 'activity';
}

const newestFirst = (a: AutomationRun, b: AutomationRun) => b.when - a.when || byText(a.id, b.id);

/** The runs in the answer of `logbook/get_events`. Switching an automation on or off is a row too: it carries a state. */
export function parseAutomationRuns(rows: unknown): AutomationRun[] {
  if (!Array.isArray(rows)) return [];
  return (rows as Record<string, unknown>[])
    .flatMap((r): AutomationRun[] => {
      const { entity_id: id, when } = r;
      if (typeof id !== 'string' || !id.startsWith('automation.') || typeof r.state === 'string' || typeof when !== 'number') return [];
      return [{ id, when: when * 1000, trigger: automationTrigger(r.source) }];
    })
    .sort(newestFirst);
}

/** The logbook's time is that of the event, the entity's a moment later or earlier. */
const same = (a: AutomationRun, b: AutomationRun) => a.id === b.id && Math.abs(a.when - b.when) < 500;

/** A fresh answer of the logbook, with the runs seen live that it does not have yet (it is written every few seconds). */
export function mergeAutomationRuns(known: readonly AutomationRun[], read: readonly AutomationRun[], dayStart: number): AutomationRun[] {
  const own = read.filter((r) => r.when >= dayStart);
  const waiting = known.filter((r) => r.trigger === null && r.when >= dayStart && !own.some((o) => same(o, r)));
  return [...own, ...waiting].sort(newestFirst);
}

/** The runs with those that the entities tell of and `known` lacks; the same array when there is nothing new. */
export function followAutomationRuns(known: AutomationRun[], automations: readonly HassEntity[], dayStart: number): AutomationRun[] {
  const fresh = automations.flatMap((e): AutomationRun[] => {
    const run = { id: e.entity_id, when: Date.parse(String(e.attributes.last_triggered ?? '')), trigger: null };
    return run.when >= dayStart && !known.some((k) => same(k, run) || (k.id === run.id && k.when > run.when)) ? [run] : [];
  });
  return fresh.length ? [...known, ...fresh].sort(newestFirst) : known;
}

/** Runs per hour of the day (24 values, local time). On the day the clock goes back both hours 2 count as one. */
export function automationHours(runs: readonly AutomationRun[]): number[] {
  const out = Array.from({ length: 24 }, () => 0);
  for (const r of runs) out[new Date(r.when).getHours()]! += 1;
  return out;
}

export interface AutomationHourRow {
  id: string;
  count: number;
  last: number;
  /** of the last run */
  trigger: AutomationTrigger | null;
}

export interface AutomationHour {
  hour: number;
  count: number;
  /** latest first */
  rows: AutomationHourRow[];
}

/** The day by hour, latest first, hours without a run left out. `runs`: newest first, of one day. */
export function automationsByHour(runs: readonly AutomationRun[]): AutomationHour[] {
  const out: AutomationHour[] = [];
  for (const r of runs) {
    const hour = new Date(r.when).getHours();
    let at = out.at(-1);
    if (at?.hour !== hour) out.push((at = { hour, count: 0, rows: [] }));
    at.count += 1;
    const row = at.rows.find((x) => x.id === r.id);
    if (row) row.count += 1;
    else at.rows.push({ id: r.id, count: 1, last: r.when, trigger: r.trigger });
  }
  return out;
}

/** The automation that ran most in an hour, of equal ones the latest. */
export function busiestAutomation({ rows }: AutomationHour): AutomationHourRow | undefined {
  return rows.reduce<AutomationHourRow | undefined>((best, r) => (best && best.count >= r.count ? best : r), undefined);
}

/** What started these runs, most often first, equal ones by their latest run. Runs still without a trigger are left out. */
export function automationTriggers(runs: readonly AutomationRun[]): { trigger: AutomationTrigger; count: number }[] {
  const count = new Map<AutomationTrigger, number>();
  for (const { trigger } of runs) if (trigger !== null) count.set(trigger, (count.get(trigger) ?? 0) + 1);
  return [...count].map(([trigger, n]) => ({ trigger, count: n })).sort((a, b) => b.count - a.count);
}

// ---------------------------------------------------------------------------
// Demo
// ---------------------------------------------------------------------------

const DEMO_PLAN: Record<string, { minutes: number; sources: string[] }> = {
  'automation.advanced_heating_living_room': { minutes: 95, sources: ['state of climate.living_room', 'schedule.heating_living_room via template'] },
  'automation.comfort_temperature': { minutes: 70, sources: ['state of sensor.living_room_temperature'] },
  'automation.security_motion': {
    minutes: 23,
    sources: ['state of binary_sensor.hallway_motion', 'state of binary_sensor.hallway_motion', 'state of binary_sensor.living_room_motion'],
  },
  'automation.security_front_door': { minutes: 140, sources: ['state of binary_sensor.front_door'] },
  'automation.arrival_home': { minutes: 600, sources: ['state of person.alice'] },
  'automation.morning_lights': { minutes: 0, sources: ['sun.sun via template'] },
};

/** The demo home's logbook of a day: each automation's last run, earlier ones at a fixed step before it. */
export function demoAutomationLog(entities: HassEntityMap, start: number, end: number): Record<string, unknown>[] {
  return Object.values(entities).flatMap((e) => {
    const last = Date.parse(String(e.attributes.last_triggered ?? ''));
    if (domainOf(e.entity_id) !== 'automation' || Number.isNaN(last)) return [];
    const { minutes, sources } = DEMO_PLAN[e.entity_id] ?? { minutes: 0, sources: ['time'] };
    const rows = [];
    for (let when = last, n = 0; when >= start; when -= minutes * 60_000, n++) {
      if (when <= end) rows.push({ entity_id: e.entity_id, when: when / 1000, source: sources[n % sources.length] });
      if (minutes === 0) break;
    }
    return rows;
  });
}
