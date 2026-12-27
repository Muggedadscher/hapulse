/**
 * [fork] The front-door controller (ESPHome, repo Muggedadscher/tuercontroller, docs/02-firmware.md there): finding it
 * among Home Assistant's devices, its state, its activity and the rules of the "Haustür" page (plan
 * docs/hapulse-seite/plan.md in that repo). Pure rules, no React/DOM.
 *
 * The controller is an ESPHome device whose entities carry the firmware's fixed German names (`original_name`):
 * a lock (the opener), "Anlernen" and "Zuletzt geöffnet". Its actions are `esphome.<node>_<action>`; the node name
 * is not in the registries, so it comes from the action names Home Assistant lists (`doorServiceStem`).
 */

import { sameDoorName } from './doorFingers.js';
import type { DoorFinger } from './doorFingers.js';
import type { EntityRegistryEntry, HassEntity, Registries } from './types.js';

/** The firmware's entity names (`original_name`, docs/02-firmware.md "Entitäten in Home Assistant"). */
export const DOOR_ENTITY_NAMES = {
  enroll: 'Anlernen',
  enrollProgress: 'Anlernen Fortschritt',
  lastOpened: 'Zuletzt geöffnet',
  lockout: 'Fingersperre',
  lockoutUntil: 'Fingersperre bis',
  brightness: 'Helligkeit',
  fingerCount: 'Anzahl Finger',
  button: 'Klingeltaster',
  uptime: 'Laufzeit',
  ip: 'IP-Adresse',
  restart: 'Neustart',
  health: 'Zustand',
} as const;

export type DoorEntityRole = keyof typeof DOOR_ENTITY_NAMES;

export interface DoorController {
  deviceId: string;
  /** The device's name ("Haustür"). */
  name: string;
  /** The opener (ESPHome lock: unlocked while the buzzer runs). */
  lock: string;
  enroll: string;
  enrollProgress?: string | undefined;
  lastOpened: string;
  lockout?: string | undefined;
  lockoutUntil?: string | undefined;
  brightness?: string | undefined;
  fingerCount?: string | undefined;
  button?: string | undefined;
  uptime?: string | undefined;
  ip?: string | undefined;
  restart?: string | undefined;
  /** "Zustand": what the controller found wrong with itself (`doorHealth`). */
  health?: string | undefined;
  /** The device's firmware version as Home Assistant reports it, or undefined. */
  firmware?: string | undefined;
}

const ROLE_DOMAIN: Record<DoorEntityRole, string> = {
  enroll: 'sensor',
  enrollProgress: 'sensor',
  lastOpened: 'sensor',
  lockout: 'binary_sensor',
  lockoutUntil: 'sensor',
  brightness: 'number',
  fingerCount: 'sensor',
  button: 'event',
  uptime: 'sensor',
  ip: 'sensor',
  restart: 'button',
  health: 'sensor',
};

function domainOf(entityId: string): string {
  return entityId.slice(0, entityId.indexOf('.'));
}

/**
 * The door controllers among Home Assistant's devices, by name. A device counts with an ESPHome lock and the
 * entities "Anlernen" and "Zuletzt geöffnet"; disabled entities are left out.
 */
export function findDoorControllers(registries: Registries | null): DoorController[] {
  if (!registries) return [];
  const byDevice = new Map<string, EntityRegistryEntry[]>();
  for (const r of registries.entities) {
    if (!r.device_id || r.disabled_by || r.platform !== 'esphome') continue;
    const list = byDevice.get(r.device_id) ?? [];
    list.push(r);
    byDevice.set(r.device_id, list);
  }
  const out: DoorController[] = [];
  for (const [deviceId, list] of byDevice) {
    const lock = list.find((r) => domainOf(r.entity_id) === 'lock');
    if (!lock) continue;
    const role = (k: DoorEntityRole): string | undefined =>
      list.find((r) => domainOf(r.entity_id) === ROLE_DOMAIN[k] && r.original_name === DOOR_ENTITY_NAMES[k])?.entity_id;
    const enroll = role('enroll');
    const lastOpened = role('lastOpened');
    if (!enroll || !lastOpened) continue;
    const dev = registries.devices.find((d) => d.id === deviceId);
    out.push({
      deviceId,
      name: (dev?.name_by_user || dev?.name || '').trim() || lock.entity_id,
      lock: lock.entity_id,
      enroll,
      enrollProgress: role('enrollProgress'),
      lastOpened,
      lockout: role('lockout'),
      lockoutUntil: role('lockoutUntil'),
      brightness: role('brightness'),
      fingerCount: role('fingerCount'),
      button: role('button'),
      uptime: role('uptime'),
      ip: role('ip'),
      restart: role('restart'),
      health: role('health'),
      firmware: dev?.sw_version?.trim() || undefined,
    });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name));
}

/** ESPHome's node name from a device name, as people write it ("Haustür" → "haustuer"). */
export function nodeNameGuess(name: string): string {
  return name
    .toLowerCase()
    .replace(/ä/g, 'ae').replace(/ö/g, 'oe').replace(/ü/g, 'ue').replace(/ß/g, 'ss')
    .normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');
}

/**
 * The node name in the controller's action names (`esphome.<stem>_tuer_oeffnen`): from the ESPHome actions Home
 * Assistant lists, the stems that have both `tuer_oeffnen` and `finger_liste`. One stem and one controller → that one;
 * else the one that matches the device's name (the actions of a second door may be missing for a moment, and its button
 * must never open the first); none → null (the page then opens with the lock and has no controller actions).
 */
export function doorServiceStem(
  controller: Pick<DoorController, 'name'>,
  esphomeServices: readonly string[],
  /** how many door controllers this Home Assistant has */
  controllers = 1,
): string | null {
  const names = new Set(esphomeServices);
  const stems = esphomeServices
    .filter((s) => s.endsWith('_tuer_oeffnen'))
    .map((s) => s.slice(0, -'_tuer_oeffnen'.length))
    .filter((stem) => stem && names.has(`${stem}_finger_liste`))
    .sort();
  if (stems.length === 0) return null;
  if (stems.length === 1 && controllers <= 1) return stems[0]!;
  const guess = nodeNameGuess(controller.name);
  return stems.find((s) => s === guess) ?? null;
}

/** The firmware takes at most 64 bytes for `quelle` (UTF-8, an umlaut counts twice). */
export const DOOR_SOURCE_MAX_BYTES = 64;

/** "Georg (HAPulse)" for "Zuletzt geöffnet" and the activity; a long name is shortened to fit. */
export function doorOpenSource(name: string, app = 'HAPulse'): string {
  const tail = ` (${app})`;
  const room = DOOR_SOURCE_MAX_BYTES - new TextEncoder().encode(tail).length;
  let head = name.trim().replace(/\s+/g, ' ');
  while (head && new TextEncoder().encode(head).length > room) head = Array.from(head).slice(0, -1).join('').trimEnd();
  return head ? `${head}${tail}` : app;
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

export type DoorLockState = 'locked' | 'buzzing' | 'offline' | 'unknown';

export function doorLockState(lock: HassEntity | undefined): DoorLockState {
  if (!lock || lock.state === 'unavailable') return 'offline';
  if (lock.state === 'locked' || lock.state === 'locking') return 'locked';
  if (lock.state === 'unlocked' || lock.state === 'unlocking' || lock.state === 'open' || lock.state === 'opening') return 'buzzing';
  return 'unknown';
}

/**
 * How long the firmware buzzes without a door contact (docs/02-firmware.md "Summer"). With a contact that reports a
 * closed door it buzzes until the door opens, `DOOR_BUZZ_CONTACT_S` at most.
 */
export const DOOR_BUZZ_S = 4;
export const DOOR_BUZZ_CONTACT_S = 10;

/** The door contact beside the controller (`customization.doorContacts`): null = none chosen or it is gone. */
export type DoorContactState = 'open' | 'closed' | 'offline';

export function doorContactState(contact: HassEntity | undefined): DoorContactState | null {
  if (!contact) return null;
  if (contact.state === 'on') return 'open';
  return contact.state === 'off' ? 'closed' : 'offline';
}

/** The longest time an opening buzzes now: the firmware waits for the door only while the contact reports it closed. */
export function doorBuzzTime(contact: HassEntity | undefined): number {
  return doorContactState(contact) === 'closed' ? DOOR_BUZZ_CONTACT_S : DOOR_BUZZ_S;
}

/** Seconds the buzzer still runs (from the lock's last change), 0 when it is not buzzing or longer than `total`. */
export function doorBuzzLeft(lock: HassEntity | undefined, now: number, total = DOOR_BUZZ_S): number {
  if (doorLockState(lock) !== 'buzzing' || !lock) return 0;
  const since = Date.parse(lock.last_changed);
  if (!Number.isFinite(since)) return 0;
  // a browser clock behind Home Assistant's never shows more than the whole time
  return Math.min(total, Math.max(0, Math.ceil(total - (now - since) / 1000)));
}

/** What the page and its row show: the door standing open matters more than the bolt, the buzzer more than both. */
export type DoorView = DoorLockState | 'open';

export function doorView(lock: HassEntity | undefined, contact: HassEntity | undefined): DoorView {
  const state = doorLockState(lock);
  return doorContactState(contact) === 'open' && (state === 'locked' || state === 'unknown') ? 'open' : state;
}

const CONTACT_CLASSES: ReadonlySet<string> = new Set(['door', 'opening']);

/** Is this a sensor an admin can choose as the door contact? */
export function isDoorContact(e: HassEntity): boolean {
  return e.entity_id.startsWith('binary_sensor.') && CONTACT_CLASSES.has(String(e.attributes['device_class'] ?? ''));
}

/** The contact chosen for this controller, if Home Assistant still has it. */
export function doorContactOf(
  controller: Pick<DoorController, 'deviceId'>,
  chosen: Readonly<Record<string, unknown>> | undefined,
): string | null {
  const id = chosen?.[controller.deviceId];
  return typeof id === 'string' && id.startsWith('binary_sensor.') ? id : null;
}

/** What the controller can find wrong with itself ("Zustand", docs/02-firmware.md). */
export interface DoorHealth {
  ok: boolean;
  /** the finger sensor does not answer */
  sensor: boolean;
  /** the bell button is pressed for more than 30 s */
  button: boolean;
  /** the guard had to cut the buzzer's relay */
  buzzer: boolean;
}

/** "Zustand" → what is wrong; an older firmware without it, or a state HAPulse does not know, counts as in order. */
export function doorHealth(e: HassEntity | undefined): DoorHealth {
  const found = new Set((e?.state ?? '').split(',').map((x) => x.trim()));
  const sensor = found.has('sensor_antwortet_nicht');
  const button = found.has('taster_haengt');
  const buzzer = found.has('summer_abgeschaltet');
  return { ok: !sensor && !button && !buzzer, sensor, button, buzzer };
}

export interface DoorLockout {
  locked: boolean;
  /** End of the lockout (epoch ms), null when unknown (no clock yet). */
  until: number | null;
}

export function doorLockout(lockout: HassEntity | undefined, until: HassEntity | undefined): DoorLockout {
  const locked = lockout?.state === 'on';
  const at = until ? Date.parse(until.state) : NaN;
  return { locked, until: locked && Number.isFinite(at) ? at : null };
}

/**
 * A person as the controller stores it: a resident as the Home Assistant person's id (`person.alex`, stays right when
 * the person is renamed), a guest or an opener from HAPulse as a plain name. Shown with the person's current name.
 */
export function doorPersonName(value: string, names: Readonly<Record<string, string | undefined>>): string {
  return /^person\.[a-z0-9_]+$/.test(value) ? (names[value] || value) : value;
}

/** "Zuletzt geöffnet": the name, empty after a restart. */
export function doorLastOpened(e: HassEntity | undefined): string | null {
  const s = e?.state?.trim() ?? '';
  return s && s !== 'unknown' && s !== 'unavailable' ? s : null;
}

// ---------------------------------------------------------------------------
// Activity
// ---------------------------------------------------------------------------

/** The firmware's event kinds (`art` of `esphome.<node>_finger`). */
export const DOOR_EVENT_KINDS = [
  'erkannt', 'unbekannt', 'ohne_name', 'gesperrt', 'abgelaufen', 'ohne_uhrzeit',
  'geoeffnet', 'sperre', 'sperre_aufgehoben', 'angelernt', 'geloescht',
] as const;
export type DoorEventKind = (typeof DOOR_EVENT_KINDS)[number];

/**
 * The logbook lines the activity automation writes (German, readable in Home Assistant's own logbook too); `{p}` =
 * person, `{f}` = finger, `{n}` = slot, `{s}` = seconds. Parsed back by `parseDoorLogMessage`. Changing a line here
 * changes the automation (`doorLogAutomation`) — older lines then show only as "Haustür" without a kind.
 */
export const DOOR_LOG_TEXT: Record<DoorEventKind, string> = {
  erkannt: 'mit Finger geöffnet: {p} · {f}',
  unbekannt: 'unbekannter Finger',
  ohne_name: 'Finger ohne Namen in Fach {n}',
  gesperrt: 'Finger während der Sperre: {p}',
  abgelaufen: 'Gast abgelaufen: {p}',
  ohne_uhrzeit: 'Gast ohne Uhrzeit abgewiesen: {p}',
  geoeffnet: 'geöffnet von {p}',
  sperre: 'Fingersensor gesperrt für {s} s',
  sperre_aufgehoben: 'Sperre aufgehoben',
  angelernt: 'Finger angelernt: {p} · {f}',
  geloescht: 'Finger gelöscht: {p} · {f}',
};

export interface DoorLogEvent {
  kind: DoorEventKind;
  person?: string | undefined;
  finger?: string | undefined;
  slot?: number | undefined;
  seconds?: number | undefined;
}

function escapeRe(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

const LOG_PATTERNS: { kind: DoorEventKind; re: RegExp; keys: string[] }[] = DOOR_EVENT_KINDS.map((kind) => {
  const text = DOOR_LOG_TEXT[kind];
  const keys: string[] = [];
  // " · {f}" is optional (a finger without a label), so is the person after a colon (an unknown finger in the lockout)
  const src = text
    .split(/(\s·\s\{f\}|:\s\{p\}|\{[pfns]\})/)
    .map((part) => {
      if (part === ': {p}') { keys.push('p'); return ':(?: (.+?))?'; }
      if (part === ' · {f}') { keys.push('f'); return '(?: · (.+))?'; }
      const m = /^\{([pfns])\}$/.exec(part);
      if (m) { keys.push(m[1]!); return m[1] === 'n' || m[1] === 's' ? '(\\d+)' : '(.+?)'; }
      return escapeRe(part);
    })
    .join('');
  return { kind, re: new RegExp(`^${src}$`), keys };
});

/** The event behind one of the automation's logbook lines, or null for any other line. */
export function parseDoorLogMessage(message: string): DoorLogEvent | null {
  const msg = message.trim();
  for (const { kind, re, keys } of LOG_PATTERNS) {
    const m = re.exec(msg);
    if (!m) continue;
    const ev: DoorLogEvent = { kind };
    keys.forEach((k, i) => {
      const v = m[i + 1];
      if (v === undefined || v === '') return;
      if (k === 'p') ev.person = v;
      else if (k === 'f') ev.finger = v;
      else if (k === 'n') ev.slot = Number(v);
      else if (k === 's') ev.seconds = Number(v);
    });
    return ev;
  }
  return null;
}

/** One row of the page's activity. */
export interface DoorActivityItem {
  /** epoch ms */
  at: number;
  /**
   * `ring` = the button; `opened-unknown` = opened, who is unknown (no activity automation yet); `door-open` = the
   * door stood open for a while (door contact)
   */
  kind: DoorEventKind | 'ring' | 'opened-unknown' | 'door-open';
  /** `door-open`: when the door opened (epoch ms), `at` is when it closed again */
  from?: number | undefined;
  person?: string | undefined;
  finger?: string | undefined;
  slot?: number | undefined;
  seconds?: number | undefined;
}

/** The newest opening among the activity's rows (newest first), for "Zuletzt geöffnet". */
export function doorNewestOpening<T extends DoorActivityItem>(rows: readonly T[]): T | null {
  return rows.find((x) => doorActivityMatches(x, 'opened')) ?? null;
}

/** Which rows the page shows: management (enrolled, deleted) and "lock released" stay in Home Assistant's logbook. */
const SHOWN: ReadonlySet<DoorActivityItem['kind']> = new Set([
  'ring', 'opened-unknown', 'erkannt', 'geoeffnet', 'unbekannt', 'ohne_name', 'gesperrt', 'abgelaufen', 'ohne_uhrzeit', 'sperre',
  'door-open',
]);

const OPENED: ReadonlySet<DoorActivityItem['kind']> = new Set(['erkannt', 'geoeffnet', 'opened-unknown']);

export type DoorActivityFilter = 'all' | 'opened' | 'rings';

export function doorActivityMatches(item: DoorActivityItem, filter: DoorActivityFilter): boolean {
  if (filter === 'rings') return item.kind === 'ring';
  if (filter === 'opened') return OPENED.has(item.kind);
  return true;
}

/** Raw logbook rows (`logbook/get_events`): `when` in seconds, a message for `logbook.log` lines. */
export interface RawLogbookRow {
  when?: unknown;
  message?: unknown;
  state?: unknown;
}

/** The lock, "Zuletzt geöffnet" and the automation's line of one opening are at most this far apart. */
const SAME_OPENING_MS = 5_000;
/** A door open for less than this is somebody walking through, no row of its own. */
export const DOOR_LEFT_OPEN_MS = 5 * 60_000;

/** The times the door stood open for `DOOR_LEFT_OPEN_MS` or longer and was closed again, from the contact's changes. */
export function doorLeftOpen(rows: readonly RawLogbookRow[]): DoorActivityItem[] {
  const changes = rows
    .flatMap((r) => (typeof r.when === 'number' && typeof r.state === 'string' ? [{ at: r.when * 1000, state: r.state }] : []))
    .sort((a, b) => a.at - b.at);
  const out: DoorActivityItem[] = [];
  let from: number | null = null;
  for (const c of changes) {
    if (c.state === 'on') from ??= c.at;
    else if (c.state === 'off') {
      if (from !== null && c.at - from >= DOOR_LEFT_OPEN_MS) {
        out.push({ at: c.at, kind: 'door-open', from, seconds: Math.round((c.at - from) / 1000) });
      }
      from = null;
    }
    // a lost connection in between says nothing: the door may still stand open
  }
  return out;
}

/**
 * The activity, newest first: the automation's logbook lines on the lock, the rings (epoch ms), and every unlock of the
 * lock that has no such line (automation missing, switched off or set up later), named by "Zuletzt geöffnet". A change
 * of "Zuletzt geöffnet" alone is no opening: the sensor also comes back with its old name after a lost connection.
 */
export function buildDoorActivity(input: {
  lockRows: readonly RawLogbookRow[];
  rings: readonly number[];
  lastOpenedRows?: readonly RawLogbookRow[] | undefined;
  /** the door contact's changes */
  contactRows?: readonly RawLogbookRow[] | undefined;
  since?: number | undefined;
}): { items: DoorActivityItem[]; fromAutomation: boolean } {
  const items: DoorActivityItem[] = [];
  let fromAutomation = false;
  for (const r of input.lockRows) {
    if (typeof r.when !== 'number' || typeof r.message !== 'string' || typeof r.state === 'string') continue;
    const ev = parseDoorLogMessage(r.message);
    if (!ev) continue;
    fromAutomation = true;
    items.push({ at: r.when * 1000, ...ev });
  }
  const logged = items.filter((x) => OPENED.has(x.kind)).map((x) => x.at);
  const names = (input.lastOpenedRows ?? [])
    .flatMap((r) => (typeof r.when === 'number' && typeof r.state === 'string' ? [{ at: r.when * 1000, who: r.state.trim() }] : []))
    .sort((x, y) => x.at - y.at);
  for (const r of input.lockRows) {
    if (typeof r.when !== 'number' || r.state !== 'unlocked') continue;
    const at = r.when * 1000;
    if (logged.some((x) => Math.abs(x - at) <= SAME_OPENING_MS)) continue;
    // the change that came with this opening, else the last one before it (the same person twice in a row is no change)
    const who = (names.find((n) => Math.abs(n.at - at) <= SAME_OPENING_MS) ?? names.filter((n) => n.at < at).pop())?.who;
    if (!who || who === 'unknown' || who === 'unavailable') items.push({ at, kind: 'opened-unknown' });
    else items.push({ at, kind: 'geoeffnet', person: who });
  }
  for (const at of input.rings) items.push({ at, kind: 'ring' });
  items.push(...doorLeftOpen(input.contactRows ?? []));
  const since = input.since ?? -Infinity;
  return {
    items: items.filter((x) => SHOWN.has(x.kind) && x.at >= since).sort((a, b) => b.at - a.at),
    fromAutomation,
  };
}

/** "Georg (HAPulse)" → name Georg, via HAPulse; "Home Assistant" (the lock in HA) → via only; "Georg" → name only. */
export function splitDoorSource(source: string): { name: string | null; via: string | null } {
  const s = source.trim();
  if (!s || s === 'Home Assistant') return { name: null, via: s || null };
  const m = /^(.*\S)\s+\(([^()]+)\)$/.exec(s);
  return m ? { name: m[1]!, via: m[2]! } : { name: s, via: null };
}

/** A row of the activity as the page shows it. */
export interface DoorActivityRow extends DoorActivityItem {
  /** wrong fingers in a row (unknown, no name, during the lockout) shown as one row */
  count?: number | undefined;
  /** a ring: who opened within a few minutes after it ("" = opened, who is unknown), null = nobody */
  openedBy?: string | null | undefined;
}

const WRONG: ReadonlySet<DoorActivityItem['kind']> = new Set(['unbekannt', 'ohne_name', 'gesperrt']);
/** Wrong fingers this close together are one row ("Falscher Finger · 3 Versuche"). */
export const DOOR_WRONG_MERGE_MS = 2 * 60_000;
/** An opening this soon after a ring answers it ("Von Georg geöffnet"). */
export const DOOR_RING_ANSWER_MS = 3 * 60_000;

/** The rows of the activity (newest first, from `buildDoorActivity`): wrong fingers merged, rings with who opened. */
export function groupDoorActivity(items: readonly DoorActivityItem[]): DoorActivityRow[] {
  const rows: DoorActivityRow[] = [];
  for (const it of items) {
    const prev = rows[rows.length - 1];
    if (prev && WRONG.has(it.kind) && WRONG.has(prev.kind) && prev.at - it.at <= DOOR_WRONG_MERGE_MS) {
      prev.count = (prev.count ?? 1) + 1;
      continue;
    }
    rows.push({ ...it });
  }
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i]!;
    if (r.kind !== 'ring') continue;
    let openedBy: string | null = null;
    // newer rows come first: look back towards the top for the first opening after the ring
    for (let j = i - 1; j >= 0; j--) {
      const o = rows[j]!;
      if (o.at - r.at > DOOR_RING_ANSWER_MS) break;
      if (o.kind === 'ring') break;
      if (OPENED.has(o.kind)) {
        openedBy = o.kind === 'opened-unknown' ? '' : (splitDoorSource(o.person ?? '').name ?? '');
        break;
      }
    }
    r.openedBy = openedBy;
  }
  return rows;
}

/** Days of activity the page reads (Home Assistant keeps 10 by default; user decision 22.12.2026). */
export const DOOR_ACTIVITY_DAYS = 10;

// ---------------------------------------------------------------------------
// When a finger opened last
// ---------------------------------------------------------------------------

/** `at` = the opening (epoch ms); `not-yet` = not once since it was enrolled; `not-lately` = not in the days Home Assistant keeps. */
export type DoorFingerUse = { at: number } | 'not-yet' | 'not-lately';

/** What the automation's lines say about fingers: the openings, newest first, and how far back the lines reach (epoch ms). */
export interface DoorFingerLog {
  openings: { at: number; person?: string | undefined; finger?: string | undefined }[];
  since: number | null;
}

export function doorFingerLog(lockRows: readonly RawLogbookRow[]): DoorFingerLog {
  const log: DoorFingerLog = { openings: [], since: null };
  for (const r of lockRows) {
    if (typeof r.when !== 'number' || typeof r.message !== 'string' || typeof r.state === 'string') continue;
    const ev = parseDoorLogMessage(r.message);
    if (!ev) continue;
    const at = r.when * 1000;
    log.since = Math.min(log.since ?? at, at);
    if (ev.kind === 'erkannt') log.openings.push({ at, person: ev.person, finger: ev.finger });
  }
  log.openings.sort((a, b) => b.at - a.at);
  return log;
}

/** The controller's clock may be a little off. */
const CLOCK_MS = 60_000;

/**
 * When a finger opened last; null when the lines cannot tell. `person`: as the lines name them, `fingers`: all of that
 * person's fingers, as stored.
 */
export function doorFingerUse(finger: DoorFinger, person: string, fingers: readonly string[], log: DoorFingerLog, now: number): DoorFingerUse | null {
  // a finger enrolled again under the same name starts anew
  const enrolled = finger.enrolledAt === null ? -Infinity : finger.enrolledAt - CLOCK_MS;
  const own = log.openings.filter((o) => o.person === person && o.at >= enrolled);
  const last = own.find((o) => sameDoorName(o.finger ?? '', finger.name));
  if (last) return { at: last.at };
  // an opening under a name none of the fingers has: one of them was renamed, it could be this one
  if (own.some((o) => !fingers.some((f) => sameDoorName(f, o.finger ?? '')))) return null;
  if (log.since === null) return null;
  if (finger.enrolledAt !== null && log.since <= finger.enrolledAt + CLOCK_MS) return 'not-yet';
  return log.since <= now - (DOOR_ACTIVITY_DAYS - 1) * 86_400_000 ? 'not-lately' : null;
}

// ---------------------------------------------------------------------------
// The activity automation
// ---------------------------------------------------------------------------

export const DOOR_LOG_AUTOMATION_PREFIX = 'hapulse_haustuer_verlauf';

/** The automation's id (HA config id) for a controller. */
export function doorLogAutomationId(stem: string): string {
  return `${DOOR_LOG_AUTOMATION_PREFIX}_${stem.replace(/[^a-z0-9_]/g, '_')}`;
}

/** Jinja that writes `DOOR_LOG_TEXT[art]` with the event's fields. */
function messageTemplate(): string {
  const branches = DOOR_EVENT_KINDS.map((kind, i) => {
    const line = DOOR_LOG_TEXT[kind]
      .replace(' · {f}', "{{ (' · ' ~ f) if f else '' }}")
      .replace('{p}', '{{ p }}')
      .replace('{f}', '{{ f }}')
      .replace('{n}', '{{ n }}')
      .replace('{s}', '{{ s }}');
    return `{% ${i === 0 ? 'if' : 'elif'} a == '${kind}' %}${line}`;
  });
  return (
    "{% set d = trigger.event.data %}{% set a = d.art | default('') %}{% set p = d.person | default('') %}" +
    // a resident is stored as `person.<id>`: the logbook gets the person's current name
    "{% if p is string and p.startswith('person.') %}{% set p = state_attr(p, 'friendly_name') or p %}{% endif %}" +
    "{% set f = d.finger | default('') %}{% set n = d.fach | default('') %}{% set s = d.sekunden | default('') %}" +
    `${branches.join('')}{% else %}{{ a }}{% endif %}`
  );
}

/**
 * The automation that writes every finger event of the controller into the lock's logbook (Home Assistant keeps
 * `esphome.*` events neither in the logbook nor in the history). Written by HAPulse on an admin's button.
 */
export function doorLogAutomation(controller: Pick<DoorController, 'name' | 'lock'>, stem: string): Record<string, unknown> {
  return {
    alias: `${controller.name}: Verlauf für HAPulse`,
    description:
      'Schreibt jedes Ereignis des Türcontrollers (Finger, Öffnen, Sperre) ins Logbuch der Tür. Angelegt von HAPulse ' +
      '(Seite Haustür); die Seite liest daraus ihre Aktivität. Löschen beendet nur diesen Verlauf.',
    mode: 'queued',
    max: 20,
    triggers: [{ trigger: 'event', event_type: `esphome.${stem}_finger` }],
    conditions: [],
    actions: [
      {
        action: 'logbook.log',
        data: { name: controller.name, entity_id: controller.lock, message: messageTemplate() },
      },
    ],
  };
}

// ---------------------------------------------------------------------------
// Rights (plan "Wer was darf")
// ---------------------------------------------------------------------------

export interface DoorRights {
  open: boolean;
  activity: boolean;
  resetLockout: boolean;
  light: boolean;
  /** bell sound and technology (restart) */
  admin: boolean;
}

/** Everyone signed in may open, see the activity, lift the lockout and set the light; admins also the rest. */
export function doorRights(user: { is_admin: boolean } | null): DoorRights {
  const admin = !!user?.is_admin;
  return { open: !!user, activity: !!user, resetLockout: !!user, light: !!user, admin };
}
