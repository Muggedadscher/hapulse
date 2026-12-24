/**
 * [fork] The system page's rules, as in the native app (HAPulseKit `SystemPage`, `BatteryTrend`, `RecentActivity`,
 * `DeviceLook`): the server's health with its three figures, the System Monitor's values, the batteries with their
 * names and half year, what does not answer, and the last changes. DOM-free; the words come from the caller.
 */

import { domainOf } from './domain.js';
import { buildDeviceModels } from './devices.js';
import type { DeviceModel } from './devices.js';
import { isGarageDoor } from './garage.js';
import { indexSystemMonitor, pickSystemMetrics } from './systemMonitor.js';
import type { SystemMetricFamily } from './systemMonitor.js';
import { dataSizeBytes, systemMetricNamer } from './systemMetricDisplay.js';
import type { HassEntity, HassEntityMap, Registries } from './types.js';

const NO_REGISTRIES: Registries = { areas: [], devices: [], entities: [] };
const byText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
const spaced = (s: string) => s.replace(/_/g, ' ');
const tail = (id: string) => id.slice(id.indexOf('.') + 1);

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/** The cards' order while the user has set none: as many columns as the grid has, filled so that the short ones pair up. */
export function systemCardOrder(columns: number): string[] {
  if (columns <= 1) return ['system_hero', 'activity', 'system_monitor', 'batteries'];
  if (columns === 2) return ['system_hero', 'batteries', 'system_monitor', 'activity'];
  return ['system_hero', 'activity', 'batteries', 'system_monitor'];
}

// ---------------------------------------------------------------------------
// Tafel
// ---------------------------------------------------------------------------

/** How full or busy something is. */
export type SystemLoad = 'ok' | 'warning' | 'critical';
export type SystemLevel = 'healthy' | 'warning' | 'critical' | 'unknown';

export interface SystemGauge {
  kind: 'cpu' | 'ram' | 'disk';
  entityId: string;
  /** percent as Home Assistant reports it */
  value: number;
  load: SystemLoad;
}

export interface SystemTafelFacts {
  /** the server's own health: only its three figures count, not devices or batteries */
  level: SystemLevel;
  gauges: SystemGauge[];
}

export function systemTafel(entities: HassEntityMap, registries: Registries | null | undefined): SystemTafelFacts {
  const index = indexSystemMonitor(registries);
  const own = Object.values(entities)
    .filter((e) => index.ids.has(e.entity_id))
    .sort((a, b) => byText(a.entity_id, b.entity_id));
  const { cpu, memory, disk } = pickSystemMetrics(own, index);
  const gauges: SystemGauge[] = [];
  const add = (kind: SystemGauge['kind'], e: HassEntity | undefined, warnAbove: number) => {
    const value = e ? parseFloat(e.state) : NaN;
    if (!e || Number.isNaN(value)) return;
    gauges.push({ kind, entityId: e.entity_id, value, load: value > 90 ? 'critical' : value > warnAbove ? 'warning' : 'ok' });
  };
  add('cpu', cpu, 75);
  add('ram', memory, 80);
  add('disk', disk, 80);
  const has = (load: SystemLoad) => gauges.some((g) => g.load === load);
  return { level: gauges.length === 0 ? 'unknown' : has('critical') ? 'critical' : has('warning') ? 'warning' : 'healthy', gauges };
}

// ---------------------------------------------------------------------------
// System monitor
// ---------------------------------------------------------------------------

export type SystemMetricValue =
  /** it does not answer */
  | { kind: 'missing' }
  | { kind: 'text'; text: string }
  | { kind: 'number'; value: number; unit: string | undefined }
  | { kind: 'size'; bytes: number }
  /** how long ago the machine started */
  | { kind: 'started'; days: number; hours: number };

export interface SystemMetric {
  id: string;
  family: SystemMetricFamily;
  name: string;
  value: SystemMetricValue;
  /** for the bar, 0…100; null for everything that is no percentage */
  percent: number | null;
}

const FAMILIES: SystemMetricFamily[] = ['processor', 'memory', 'disk', 'network', 'system', 'other'];

function metricValue(e: HassEntity, key: string, now: number): SystemMetricValue {
  if (e.state === 'unavailable' || e.state === 'unknown') return { kind: 'missing' };
  if (key.includes('last_boot')) {
    const start = Date.parse(e.state);
    if (Number.isNaN(start)) return { kind: 'missing' };
    const hours = Math.max(0, Math.floor((now - start) / 3_600_000));
    return { kind: 'started', days: Math.floor(hours / 24), hours: hours % 24 };
  }
  const unit = (e.attributes.unit_of_measurement as string | undefined) || undefined;
  // only a whole number is one: an address like 192.0.2.7 stays as it is
  const value = e.state.trim() === '' ? NaN : Number(e.state);
  if (!Number.isFinite(value)) return { kind: 'text', text: unit ? `${e.state} ${unit}` : e.state };
  const bytes = dataSizeBytes(e);
  return bytes === null ? { kind: 'number', value, unit } : { kind: 'size', bytes };
}

/** Every value of Home Assistant's System Monitor, by group, then id. */
export function systemMetrics(entities: HassEntityMap, registries: Registries | null | undefined, now: number): SystemMetric[] {
  const index = indexSystemMonitor(registries);
  const nameOf = systemMetricNamer(registries);
  return [...index.ids]
    .flatMap((id): SystemMetric[] => {
      const e = entities[id];
      if (!e) return [];
      const percent = e.attributes.unit_of_measurement === '%' ? parseFloat(e.state) : NaN;
      return [
        {
          id,
          family: index.familyOf(id),
          name: nameOf(e),
          value: metricValue(e, index.keyOf(id), now),
          percent: Number.isNaN(percent) ? null : Math.min(100, Math.max(0, percent)),
        },
      ];
    })
    .sort((a, b) => FAMILIES.indexOf(a.family) - FAMILIES.indexOf(b.family) || byText(a.id, b.id));
}

/** A bar's colour. */
export function metricLoad(percent: number): SystemLoad {
  return percent > 90 ? 'critical' : percent > 75 ? 'warning' : 'ok';
}

/**
 * The monitor card's rows: what the tafel's rings already say is left out while the tafel is on the page. Empty = no
 * card, also when nothing answers; while editing the card is there whenever Home Assistant has its values.
 */
export function monitorRows(metrics: SystemMetric[], gauges: SystemGauge[], tafelShown: boolean, editing = false): SystemMetric[] {
  const inRings = new Set(tafelShown ? gauges.map((g) => g.entityId) : []);
  const rows = metrics.filter((m) => !inRings.has(m.id));
  if (rows.some((m) => m.value.kind !== 'missing')) return rows;
  return editing ? metrics : [];
}

// ---------------------------------------------------------------------------
// Batteries
// ---------------------------------------------------------------------------

export type BatteryLevel = 'ok' | 'medium' | 'low' | 'critical';

export interface DeviceBattery {
  /** the sensor */
  id: string;
  deviceId: string | null;
  name: string;
  /** only when the name does not say it already */
  room: string | null;
  /** what the sensor reports; null = nothing */
  charge: number | null;
  /** whole percent, 0…100 */
  percent: number | null;
  level: BatteryLevel | null;
  /** counts as weak in the tafel */
  low: boolean;
}

/** The device's name for a sensor that carries it in front; one named by hand keeps its name, without "battery". */
function sensorBatteryName(e: HassEntity, device: string | null): string {
  const full = spaced((e.attributes.friendly_name as string | undefined) ?? tail(e.entity_id));
  if (device) {
    const own = spaced(device);
    if (full === own || full.startsWith(`${own} `)) return own;
  }
  const bare = full.replace(/\bbattery\b/gi, '').replace(/ {2}/g, ' ').trim();
  return bare || tail(e.entity_id);
}

/**
 * Every battery sensor that is not hidden: the lowest first, those without a value last, by name.
 * `ownName`: the name the user gave an entity in HAPulse.
 */
export function deviceBatteries(
  entities: HassEntityMap,
  registries: Registries | null | undefined,
  { hidden = [], locale, ownName }: { hidden?: readonly string[]; locale?: string; ownName?: (id: string) => string | undefined } = {},
): DeviceBattery[] {
  const { areas, devices, entities: entries } = registries ?? NO_REGISTRIES;
  const sensors = Object.values(entities).filter(
    (e) => domainOf(e.entity_id) === 'sensor' && e.attributes.device_class === 'battery' && !hidden.includes(e.entity_id),
  );
  const ids = new Set(sensors.map((e) => e.entity_id));
  const entryOf = new Map(entries.filter((r) => ids.has(r.entity_id)).map((r) => [r.entity_id, r]));
  const deviceOf = new Map(devices.map((d) => [d.id, d]));
  const areaName = new Map(areas.map((a) => [a.area_id, a.name]));
  const perDevice = new Map<string, number>();
  for (const { device_id: id } of entryOf.values()) if (id) perDevice.set(id, (perDevice.get(id) ?? 0) + 1);

  return sensors
    .map((e): DeviceBattery => {
      const entry = entryOf.get(e.entity_id);
      const device = entry?.device_id ? deviceOf.get(entry.device_id) : undefined;
      // several batteries on one device keep their own names
      const deviceName = device && perDevice.get(device.id) === 1 ? device.name_by_user || device.name || null : null;
      const name = ownName?.(e.entity_id) || sensorBatteryName(e, deviceName);
      const room = areaName.get(entry?.area_id || device?.area_id || '') ?? null;
      const value = parseFloat(e.state);
      const charge = Number.isFinite(value) ? value : null;
      const percent = charge === null ? null : Math.min(100, Math.max(0, Math.round(charge)));
      return {
        id: e.entity_id,
        deviceId: device?.id ?? null,
        name,
        room: room && !name.toLowerCase().includes(room.toLowerCase()) ? room : null,
        charge,
        percent,
        level: percent === null ? null : percent <= 10 ? 'critical' : percent <= 25 ? 'low' : percent <= 50 ? 'medium' : 'ok',
        low: charge !== null && charge <= 20,
      };
    })
    .sort((a, b) => {
      if (a.charge !== b.charge) return a.charge === null ? 1 : b.charge === null ? -1 : a.charge - b.charge;
      return a.name.localeCompare(b.name, locale) || byText(a.id, b.id);
    });
}

// ---------------------------------------------------------------------------
// A battery's half year
// ---------------------------------------------------------------------------

/** One week of a battery from Home Assistant's long-term statistics (times in ms). */
export interface BatteryWeek {
  start: number;
  end: number;
  mean: number;
  min: number;
  max: number;
}

export const BATTERY_WEEKS = 26;
const WEEK_MS = 7 * 86_400_000;
/** a week can end an hour later where the clocks change */
const GAP_MS = 3_600_000;

/** Where the shown half year starts. */
export function batteryTrendStart(now: number): number {
  return now - BATTERY_WEEKS * WEEK_MS;
}

/** The answer of `recorder/statistics_during_period` by sensor, oldest first; a week without a value has none. */
export function parseBatteryWeeks(answer: Record<string, unknown>): Record<string, BatteryWeek[]> {
  const num = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : null);
  return Object.fromEntries(
    Object.entries(answer).map(([id, rows]) => [
      id,
      (Array.isArray(rows) ? (rows as Record<string, unknown>[]) : [])
        .flatMap((r): BatteryWeek[] => {
          const [start, end, mean] = [num(r.start), num(r.end), num(r.mean)];
          if (start === null || end === null || mean === null) return [];
          return [{ start, end, mean, min: num(r.min) ?? mean, max: num(r.max) ?? mean }];
        })
        .sort((a, b) => a.start - b.start),
    ]),
  );
}

export interface BatteryDrop {
  /** percentage points */
  points: number;
  weeks: number;
}

/**
 * A battery that empties unusually fast: at least 15 points in at most eight weeks. `weeks` oldest first, the running
 * one last. Counted since it was last changed or charged, or since a week without a value. One that moves more than 15
 * points within a week gets charged (a phone, the house battery), which says nothing.
 */
export function fastBatteryDrop(weeks: readonly BatteryWeek[]): BatteryDrop | null {
  const run: BatteryWeek[] = [];
  for (const w of weeks.slice(-9).reverse()) {
    if (w.max - w.min > 15) break;
    const next = run[run.length - 1];
    if (next && (w.mean < next.mean - 5 || next.start - w.end > GAP_MS)) break;
    run.push(w);
  }
  const [now, then] = [run[0], run[run.length - 1]];
  if (run.length <= 4 || !now || !then) return null;
  const points = Math.round(then.mean - now.mean);
  return points >= 15 ? { points, weeks: run.length - 1 } : null;
}

export interface BatteryTrendPoint {
  t: number;
  v: number;
}

/**
 * The chart's lines, one per stretch without a gap: a week's mean stands in its middle, the running week is the charge
 * now. A battery that reports again after a gap gets a dot of its own.
 */
export function batteryTrendLines(weeks: readonly BatteryWeek[], charge: number | null, now: number): BatteryTrendPoint[][] {
  const lines: BatteryTrendPoint[][] = [];
  let line: BatteryTrendPoint[] = [];
  let last: BatteryWeek | undefined;
  const cut = () => {
    if (line.length > 0) lines.push(line);
    line = [];
  };
  for (const w of weeks) {
    if (last && w.start - last.end > GAP_MS) cut();
    last = w;
    if (w.end <= now || charge === null) line.push({ t: Math.min((w.start + w.end) / 2, now), v: w.mean });
  }
  if (charge !== null && last) {
    if (now - last.end > GAP_MS) cut();
    line.push({ t: now, v: Math.min(100, Math.max(0, charge)) });
  }
  cut();
  return lines;
}

/** The demo's half year: slowly down to what the batteries hold now; the one in the hallway empties fast. */
export function demoBatteryWeeks(ids: readonly string[], now: number, chargeOf: (id: string) => number | null): Record<string, BatteryWeek[]> {
  const first = new Date(batteryTrendStart(now));
  // Home Assistant's weeks start on Monday
  const monday = (week: number) =>
    new Date(first.getFullYear(), first.getMonth(), first.getDate() - ((first.getDay() + 6) % 7) + week * 7).getTime();
  const starts: number[] = [];
  for (let i = 0; monday(i) < now; i++) starts.push(monday(i));
  const out: Record<string, BatteryWeek[]> = {};
  for (const id of ids) {
    const v = chargeOf(id);
    if (v === null) continue;
    out[id] = starts.map((start, i) => {
      const ago = starts.length - 1 - i;
      const mean = Math.min(100, v + (id === 'sensor.hallway_motion_battery' ? Math.min(ago, 11) * 3 : ago * 0.6));
      return { start, end: monday(i + 1), mean, min: Math.max(0, mean - 1), max: Math.min(100, mean + 1) };
    });
  }
  return out;
}

// ---------------------------------------------------------------------------
// What does not answer
// ---------------------------------------------------------------------------

export interface UnavailableDevice {
  device: DeviceModel;
  down: number;
  total: number;
}

/** Everything that does not answer, sorted by what one can do about it. */
export interface UnavailableReport {
  /** devices of a room of which nothing answers */
  rooms: { id: string; name: string; devices: UnavailableDevice[] }[];
  /** devices of a room of which a part does not answer */
  partly: UnavailableDevice[];
  /** everything without a room by integration, the most first; `platform` null: Home Assistant does not say which */
  elsewhere: { platform: string | null; entityIds: string[] }[];
  devicesOut: number;
  /** every entity, the number the tafel shows */
  count: number;
}

export function unavailableReport(
  entities: HassEntityMap,
  registries: Registries | null | undefined,
  hidden: readonly string[] = [],
  /** the home's devices where the caller has them already */
  devices?: DeviceModel[],
): UnavailableReport {
  const report: UnavailableReport = { rooms: [], partly: [], elsewhere: [], devicesOut: 0, count: 0 };
  const hiddenSet = new Set(hidden);
  const left = new Set(
    Object.values(entities)
      .filter((e) => e.state === 'unavailable' && !hiddenSet.has(e.entity_id))
      .map((e) => e.entity_id),
  );
  report.count = left.size;
  if (left.size === 0) return report;

  const known = registries ?? NO_REGISTRIES;
  for (const device of devices ?? buildDeviceModels(known, entities, [...hidden])) {
    if (!device.areaId || !device.areaName) continue;
    const down = device.entities.filter((r) => left.has(r.entity_id));
    if (down.length === 0) continue;
    down.forEach((r) => left.delete(r.entity_id));
    const item = { device, down: down.length, total: device.entities.length };
    if (item.down < item.total) {
      report.partly.push(item);
      continue;
    }
    report.devicesOut += 1;
    const room = report.rooms.find((r) => r.id === device.areaId);
    if (room) room.devices.push(item);
    else report.rooms.push({ id: device.areaId, name: device.areaName, devices: [item] });
  }

  const platformOf = new Map(known.entities.map((r) => [r.entity_id, r.platform || null]));
  const groups = new Map<string | null, string[]>();
  for (const id of left) {
    const platform = platformOf.get(id) ?? null;
    groups.set(platform, [...(groups.get(platform) ?? []), id]);
  }
  report.elsewhere = [...groups]
    .map(([platform, ids]) => ({ platform, entityIds: ids.sort(byText) }))
    .sort((a, b) => b.entityIds.length - a.entityIds.length || byText(a.platform ?? '', b.platform ?? ''));
  return report;
}

// ---------------------------------------------------------------------------
// The last changes
// ---------------------------------------------------------------------------

const ACTIVITY_DOMAINS = new Set([
  'light', 'switch', 'fan', 'media_player', 'lock', 'climate', 'cover', 'alarm_control_panel', 'vacuum', 'binary_sensor',
]);
const ON_OFF_DOMAINS = new Set(['light', 'switch', 'fan']);

/**
 * The entities that changed last, the newest first. A switch in a state of its own (a schedule's "triggered") is left
 * out: it is neither on nor off.
 */
export function recentChanges(entities: HassEntityMap, hidden: readonly string[] = [], limit = 5): HassEntity[] {
  const hiddenSet = new Set(hidden);
  return Object.values(entities)
    .filter((e) => {
      const domain = domainOf(e.entity_id);
      if (!ACTIVITY_DOMAINS.has(domain) || hiddenSet.has(e.entity_id)) return false;
      if (e.state === 'unavailable' || e.state === 'unknown' || e.attributes.entity_category != null) return false;
      return !ON_OFF_DOMAINS.has(domain) || e.state === 'on' || e.state === 'off';
    })
    .map((e) => ({ e, at: Date.parse(e.last_changed) || 0 }))
    .sort((a, b) => b.at - a.at || byText(a.e.entity_id, b.e.entity_id))
    .slice(0, limit)
    .map(({ e }) => e);
}

/** Changes by local day, the newest first, as they come. */
export function changeDays(changes: readonly HassEntity[]): { day: number; items: HassEntity[] }[] {
  const days: { day: number; items: HassEntity[] }[] = [];
  for (const e of changes) {
    const day = new Date(e.last_changed).setHours(0, 0, 0, 0);
    const last = days[days.length - 1];
    if (last?.day === day) last.items.push(e);
    else days.push({ day, items: [e] });
  }
  return days;
}

// ---------------------------------------------------------------------------
// Symbols (Lucide names)
// ---------------------------------------------------------------------------

/** What a binary sensor watches; null = nothing of its own. */
function sensorSymbol(deviceClass: unknown): string | null {
  switch (deviceClass) {
    case 'motion':
    case 'occupancy':
    case 'presence':
      return 'person-standing';
    case 'garage_door':
      return 'warehouse';
    case 'door':
      return 'door-closed';
    case 'window':
    case 'opening':
      return 'grid-2x2';
    case 'moisture':
      return 'droplets';
    default:
      return null;
  }
}

/** A change's symbol; `hasCamera`: the entity belongs to a camera, whose motion gets the camera's symbol. */
export function changeSymbol(e: HassEntity, hasCamera = false): string {
  switch (domainOf(e.entity_id)) {
    case 'binary_sensor': {
      const own = sensorSymbol(e.attributes.device_class);
      return own === 'person-standing' && hasCamera ? 'video' : (own ?? 'activity');
    }
    case 'media_player':
      return e.attributes.device_class === 'tv' ? 'tv' : 'speaker';
    case 'cover':
      return isGarageDoor(e) ? 'warehouse' : 'blinds';
    case 'light':
      return 'lightbulb';
    case 'switch':
      return 'plug';
    case 'fan':
      return 'fan';
    case 'lock':
      return 'lock';
    case 'climate':
      return 'thermometer';
    case 'alarm_control_panel':
      return 'shield-alert';
    default:
      return 'activity';
  }
}

/** What a device is, the most telling part first. A switch, a number or a button says little about it. */
const MAIN_PARTS = [
  'alarm_control_panel', 'lock', 'climate', 'humidifier', 'vacuum', 'cover', 'media_player', 'fan', 'light', 'camera', 'weather', 'person',
];
const PART_SYMBOL: Record<string, string> = {
  light: 'lightbulb', switch: 'plug', fan: 'fan', climate: 'thermometer', humidifier: 'droplets', cover: 'blinds', lock: 'lock',
  media_player: 'speaker', camera: 'video', sensor: 'gauge', binary_sensor: 'gauge', alarm_control_panel: 'shield-check',
  scene: 'sparkles', person: 'user', weather: 'cloud-sun', sun: 'sun', button: 'circle-dot',
};

/**
 * A device's symbol where many small ones stand under each other (batteries, what does not answer): its main part
 * decides, and a sensor says what it watches instead of all being a gauge.
 */
export function deviceSymbol(device: DeviceModel, entities: HassEntityMap): string {
  // its settings and diagnoses do not make a device (the status light of a loudspeaker)
  const own = device.entities.filter((r) => r.category === 'controls' || r.category === 'sensors');
  const live = device.entities.flatMap((r) => entities[r.entity_id] ?? []);
  const has = (domain: string, deviceClass: string) =>
    live.some((e) => domainOf(e.entity_id) === domain && e.attributes.device_class === deviceClass);
  const part = MAIN_PARTS.find((p) => own.some((r) => r.domain === p));

  if (part === 'cover' && own.some((r) => r.domain === 'cover' && isGarageDoor(entities[r.entity_id]))) return 'warehouse';
  if (part === 'media_player' && has('media_player', 'tv')) return 'tv';
  if (!part && device.integrations.includes('mobile_app')) {
    return /ipad|tablet/i.test(`${device.model ?? ''} ${device.name}`) ? 'tablet' : 'smartphone';
  }
  const symbol = PART_SYMBOL[part ?? device.primaryDomain ?? ''] ?? 'cpu';
  if (symbol !== 'gauge' && symbol !== 'cpu' && symbol !== 'plug') return symbol;
  for (const kind of ['motion', 'occupancy', 'garage_door', 'door', 'window', 'opening', 'moisture']) {
    if (has('binary_sensor', kind)) return sensorSymbol(kind) ?? symbol;
  }
  if (symbol === 'plug') return symbol;
  if (has('sensor', 'battery') && has('sensor', 'power')) return 'battery-charging';
  return has('sensor', 'humidity') ? 'droplets' : has('sensor', 'temperature') ? 'thermometer' : symbol;
}
