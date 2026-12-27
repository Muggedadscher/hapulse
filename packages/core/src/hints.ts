/**
 * [fork] Home hints ("Hinweise") — only what deviates from normal (docs/GLAS-PLAN.md §2.11, user decision E4).
 *
 * Shown in both styles as a normal, hideable Home section (E3). The counting rules are the ones the chips
 * and the security cards use (`garageSummary`, `lockSummary` via `locks.ts`, `pickAlarmPanel`, the doors
 * chip's door/window classes) so a hint never disagrees with them. Pure rules, no React/DOM — tested in
 * scripts/smoke.mjs.
 */

import type { HassEntity } from './types.js';
import type { WasteBin } from './waste.js';
import { pickAlarmPanel } from './alarm.js';
import { garageStatus, isGarageDoor } from './garage.js';
import { lockHasProblem, lockIsOpen } from './locks.js';

export type HintKind =
  | 'alarm-triggered'
  | 'leak'
  | 'smoke'
  | 'garage-open'
  | 'lock-open'
  | 'garage-fault'
  | 'lock-fault'
  | 'window-open'
  | 'door-open'
  | 'alarm-pending'
  | 'camera-not-recording'
  | 'heating-missing'
  | 'waste-soon'
  | 'doorbell-missed'
  | 'door-controller-offline'
  | 'door-finger-lockout'
  | 'door-guest-expired'
  | 'two-factor';

export type HintSeverity = 'critical' | 'warning' | 'info';

export interface Hint {
  /** Stable key: the kind, for waste plus the bin's sensor. */
  id: string;
  kind: HintKind;
  severity: HintSeverity;
  /** How many things deviate (windows open, locks open, cameras not recording, …); 1 for waste. */
  count: number;
  /** The entities behind the hint, sorted (room names, targets). Empty for cameras. */
  entityIds: string[];
  /** Waste: the bin (name, date, days). */
  bin?: WasteBin | undefined;
  /** Heating plan missing: the room (area id and name). */
  room?: { areaId: string; name: string } | undefined;
  /** Doorbell missed: time of the newest missed ring (epoch ms). */
  lastAt?: number | undefined;
  /** Door guests whose time is over: their names. */
  names?: string[] | undefined;
}

export interface HintOptions {
  /** Epoch ms "now" (door minutes). */
  now: number;
  /** Entity ids to ignore — the user's `hiddenEntities`. */
  hidden?: Iterable<string> | undefined;
  /** A door counts once it has been open this many minutes (E4: 10). */
  doorOpenMinutes?: number | undefined;
  /** Detected waste bins (`detectWasteBins`, already hidden-filtered). */
  waste?: readonly WasteBin[] | undefined;
  /** Sentinel cameras that should record but don't: offline or stalled (0 while HA is the camera source). */
  camerasNotRecording?: number | undefined;
  /** Rooms with a thermostat but no heating plan (`findHeatingSetupRooms` without the skipped ones; admins only). */
  heatingMissing?: readonly { areaId: string; name: string; thermostats: readonly string[] }[] | undefined;
  /** Doorbell rings nobody looked at on this device (`missedRings`, newest first) and the doorbell entities. */
  doorbellMissed?: { rings: readonly number[]; entityIds: readonly string[] } | undefined;
  /**
   * Front-door controllers (doorController.ts): their lock buzzes (unlocked a few seconds) on every opening, which is
   * no open lock; unavailable = "Türcontroller nicht erreichbar", the finger lockout = "Fingersensor gesperrt".
   */
  doorControllers?: readonly { lock: string; lockout?: string | undefined }[] | undefined;
  /** Names of door guests whose time is over (`doorGuests`): to be extended or deleted. */
  doorGuestsExpired?: readonly string[] | undefined;
  /** The signed-in user has a password but no two-factor sign-in (`twoFactorState` = off). */
  twoFactorMissing?: boolean | undefined;
}

export interface HintResult {
  hints: Hint[];
  /** Epoch ms at which the list changes without an entity update (a door reaching its minutes), or null. */
  recheckAt: number | null;
}

export const DOOR_OPEN_MINUTES = 10;

/** Same classes as the doors chip; a window counts at once, the others after `doorOpenMinutes`. */
const WINDOW_CLASSES = new Set(['window']);
const DOOR_CLASSES = new Set(['door', 'opening', 'garage_door']);
const LEAK_CLASSES = new Set(['moisture']);
const SMOKE_CLASSES = new Set(['smoke', 'gas', 'carbon_monoxide']);

const SEVERITY_RANK: Record<HintSeverity, number> = { critical: 0, warning: 1, info: 2 };

/** Order inside one severity (the table in GLAS-PLAN §2.11). */
const KIND_ORDER: readonly HintKind[] = [
  'alarm-triggered', 'leak', 'smoke', 'garage-open', 'lock-open',
  'garage-fault', 'lock-fault', 'window-open', 'door-open', 'alarm-pending', 'camera-not-recording',
  'door-controller-offline', 'door-finger-lockout',
  'doorbell-missed', 'two-factor', 'door-guest-expired', 'heating-missing', 'waste-soon',
];

const SEVERITY: Record<HintKind, HintSeverity> = {
  'alarm-triggered': 'critical',
  leak: 'critical',
  smoke: 'critical',
  'garage-open': 'critical',
  'lock-open': 'critical',
  'garage-fault': 'warning',
  'lock-fault': 'warning',
  'window-open': 'warning',
  'door-open': 'warning',
  'alarm-pending': 'warning',
  'camera-not-recording': 'warning',
  'heating-missing': 'info',
  'waste-soon': 'info',
  'doorbell-missed': 'info',
  'door-controller-offline': 'warning',
  'door-finger-lockout': 'warning',
  'door-guest-expired': 'info',
  'two-factor': 'info',
};

function deviceClass(e: HassEntity): string | undefined {
  const dc = e.attributes['device_class'];
  return typeof dc === 'string' ? dc : undefined;
}

function binarySensorOn(e: HassEntity, classes: Set<string>): boolean {
  if (!e.entity_id.startsWith('binary_sensor.') || e.state !== 'on') return false;
  const dc = deviceClass(e);
  return dc !== undefined && classes.has(dc);
}

/**
 * Collect the hints for the current entities. Sorted critical → warning → info, inside one severity in the
 * fixed order of GLAS-PLAN §2.11. An empty list means "nothing deviates" — the dashboard then shows no card.
 */
export function collectHints(entities: readonly HassEntity[], opts: HintOptions): HintResult {
  const hidden = new Set(opts.hidden ?? []);
  const visible = entities.filter((e) => !hidden.has(e.entity_id));
  const doorMs = Math.max(0, opts.doorOpenMinutes ?? DOOR_OPEN_MINUTES) * 60_000;
  const found = new Map<HintKind, string[]>();
  const add = (kind: HintKind, id: string) => {
    const list = found.get(kind);
    if (list) list.push(id);
    else found.set(kind, [id]);
  };
  let recheckAt: number | null = null;
  const doorLocks = new Set((opts.doorControllers ?? []).map((d) => d.lock));
  const doorLockouts = new Set((opts.doorControllers ?? []).flatMap((d) => (d.lockout ? [d.lockout] : [])));

  for (const e of visible) {
    if (doorLocks.has(e.entity_id)) {
      // a door controller: unlocked = the buzzer runs for a few seconds, no open lock
      if (e.state === 'unavailable') add('door-controller-offline', e.entity_id);
      continue;
    }
    if (doorLockouts.has(e.entity_id)) {
      if (e.state === 'on') add('door-finger-lockout', e.entity_id);
      continue;
    }
    if (binarySensorOn(e, LEAK_CLASSES)) add('leak', e.entity_id);
    else if (binarySensorOn(e, SMOKE_CLASSES)) add('smoke', e.entity_id);
    else if (binarySensorOn(e, WINDOW_CLASSES)) add('window-open', e.entity_id);
    else if (binarySensorOn(e, DOOR_CLASSES)) {
      const since = Date.parse(e.last_changed);
      // Unknown opening time: count it (better one hint too many than a door forgotten).
      const due = Number.isFinite(since) ? since + doorMs : opts.now;
      if (due <= opts.now) add('door-open', e.entity_id);
      else if (recheckAt === null || due < recheckAt) recheckAt = due;
    } else if (isGarageDoor(e)) {
      const s = garageStatus(e.state);
      if (s === 'open' || s === 'moving') add('garage-open', e.entity_id);
      else if (s === 'unavailable') add('garage-fault', e.entity_id);
    } else if (e.entity_id.startsWith('lock.')) {
      if (lockIsOpen(e.state)) add('lock-open', e.entity_id);
      else if (lockHasProblem(e.state)) add('lock-fault', e.entity_id);
    }
  }

  // The alarm: the same panel the chip shows (the most severe one).
  const alarm = pickAlarmPanel([...visible]);
  if (alarm?.state === 'triggered') add('alarm-triggered', alarm.entity_id);
  else if (alarm?.state === 'arming' || alarm?.state === 'pending') add('alarm-pending', alarm.entity_id);

  const hints: Hint[] = [];
  for (const [kind, ids] of found) {
    ids.sort();
    hints.push({ id: kind, kind, severity: SEVERITY[kind], count: ids.length, entityIds: ids });
  }
  const cameras = opts.camerasNotRecording ?? 0;
  if (cameras > 0) hints.push({ id: 'camera-not-recording', kind: 'camera-not-recording', severity: 'warning', count: cameras, entityIds: [] });
  const rang = opts.doorbellMissed;
  if (rang && rang.rings.length > 0) {
    hints.push({
      id: 'doorbell-missed', kind: 'doorbell-missed', severity: SEVERITY['doorbell-missed'], count: rang.rings.length,
      entityIds: [...rang.entityIds].sort(), lastAt: Math.max(...rang.rings),
    });
  }
  const guests = opts.doorGuestsExpired ?? [];
  if (guests.length > 0) {
    hints.push({ id: 'door-guest-expired', kind: 'door-guest-expired', severity: 'info', count: guests.length, entityIds: [], names: [...guests] });
  }
  if (opts.twoFactorMissing) hints.push({ id: 'two-factor', kind: 'two-factor', severity: SEVERITY['two-factor'], count: 1, entityIds: [] });
  for (const room of opts.heatingMissing ?? []) {
    const ids = room.thermostats.filter((id) => !hidden.has(id)).sort();
    if (ids.length === 0) continue;
    hints.push({ id: `heating-missing:${room.areaId}`, kind: 'heating-missing', severity: 'info', count: 1, entityIds: ids, room: { areaId: room.areaId, name: room.name } });
  }
  for (const bin of opts.waste ?? []) {
    if (hidden.has(bin.entityId) || bin.daysTo === null || bin.daysTo < 0 || bin.daysTo > 1) continue;
    hints.push({ id: `waste-soon:${bin.entityId}`, kind: 'waste-soon', severity: 'info', count: 1, entityIds: [bin.entityId], bin });
  }

  hints.sort(
    (a, b) =>
      SEVERITY_RANK[a.severity] - SEVERITY_RANK[b.severity] ||
      KIND_ORDER.indexOf(a.kind) - KIND_ORDER.indexOf(b.kind) ||
      (a.bin?.daysTo ?? 0) - (b.bin?.daysTo ?? 0) ||
      (a.room?.name ?? '').localeCompare(b.room?.name ?? '') ||
      a.id.localeCompare(b.id),
  );
  return { hints, recheckAt };
}
