/**
 * [fork] Doorbell ("Klingel") — pure rules, no React/DOM, shared with the iOS app.
 *
 * A doorbell is configured by an admin (GLOBAL `customization.doorbells`): the Home Assistant entity that reports a
 * press, the Sentinel camera that shows the door, optionally an entity that plays a quick reply. Any doorbell that
 * reaches HA works, nothing is tied to one brand: a `binary_sensor` that turns on while it rings (Reolink "Besucher"),
 * an `event` entity (state = time of the last event; Ring, Doorbird, ESPHome) or an `input_button`/`button` (state =
 * time of the last press; a stand-in to try the window without a doorbell).
 */

import type { HassEntity } from './types.js';
import type { RawHistoryState } from './sensorHistory.js';

export interface DoorbellConfig {
  /** Stable id of this door (generated when it is added; survives renaming). */
  id: string;
  /** Display name ("Haustür"); empty = the sensor's name. */
  name: string;
  /** The entity that reports a press. */
  entityId: string;
  /** Sentinel camera id that shows the door, or null (window without a picture). */
  cameraId: string | null;
  /** `select.*` entity whose options are quick-reply messages (Reolink), or null. */
  quickReplyEntity: string | null;
  /** `lock.*` entity of this door ("Tür öffnen" in the ring window, always with a confirmation), or null. */
  lockEntity: string | null;
  /** The ring window closes itself after this many seconds (0 = stays open). */
  autoCloseSec: number;
}

export const DOORBELL_AUTO_CLOSE_DEFAULT = 120;
/** How far back a ring of an `event`/`button` entity may lie to count as "now" (state arriving late, reconnect). */
export const DOORBELL_FRESH_MS = 60_000;
/** Rings closer together than this are one ring (a binary sensor that flickers, a double press). */
export const DOORBELL_MERGE_MS = 20_000;
/** How long back "missed" looks (HA keeps 10 days of history by default). */
export const DOORBELL_HISTORY_DAYS = 10;

const DOORBELL_DOMAINS = ['binary_sensor', 'event', 'input_button', 'button'] as const;
export type DoorbellDomain = (typeof DOORBELL_DOMAINS)[number];

export function doorbellDomain(entityId: string): DoorbellDomain | null {
  const d = entityId.split('.')[0] ?? '';
  return (DOORBELL_DOMAINS as readonly string[]).includes(d) ? (d as DoorbellDomain) : null;
}

const str = (v: unknown): string => (typeof v === 'string' ? v : '');
const strOrNull = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null);
const lockOrNull = (v: unknown): string | null => (typeof v === 'string' && v.startsWith('lock.') ? v : null);

/**
 * The stored list, type-checked: a synced or imported document can carry anything. Entries without a usable entity
 * are dropped, a missing id gets one from the entity (stable), doubled ids keep the first.
 */
export function sanitizeDoorbells(raw: unknown): DoorbellConfig[] {
  if (!Array.isArray(raw)) return [];
  const out: DoorbellConfig[] = [];
  const ids = new Set<string>();
  for (const item of raw) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
    const r = item as Record<string, unknown>;
    const entityId = str(r['entityId']);
    if (!doorbellDomain(entityId)) continue;
    const id = str(r['id']) || entityId;
    if (ids.has(id)) continue;
    ids.add(id);
    const sec = r['autoCloseSec'];
    out.push({
      id,
      name: str(r['name']).trim(),
      entityId,
      cameraId: strOrNull(r['cameraId']),
      quickReplyEntity: strOrNull(r['quickReplyEntity']),
      lockEntity: lockOrNull(r['lockEntity']),
      autoCloseSec: typeof sec === 'number' && Number.isFinite(sec) && sec >= 0 ? Math.min(Math.round(sec), 3600) : DOORBELL_AUTO_CLOSE_DEFAULT,
    });
  }
  return out;
}

const NOT_A_STATE = new Set(['unavailable', 'unknown', '']);

/** Time (epoch ms) of the press an `event`/`button` state names, or null. */
function stampOf(state: string | undefined): number | null {
  if (state === undefined || NOT_A_STATE.has(state)) return null;
  const t = Date.parse(state);
  return Number.isFinite(t) ? t : null;
}

/**
 * Did this state change start a ring? Returns the ring's time (epoch ms) or null.
 *
 *  - `binary_sensor`: off → on. Not from `unavailable`/`unknown` (a reconnect) and not on the first state seen
 *    (`prev` undefined: page load while it happens to be on).
 *  - `event`, `input_button`, `button`: a new timestamp that is fresh (≤ DOORBELL_FRESH_MS before `now`), so a
 *    restored state after a restart does not ring again. The first state seen does not ring either.
 */
export function doorbellRingAt(
  prev: Pick<HassEntity, 'state'> | undefined,
  next: Pick<HassEntity, 'entity_id' | 'state' | 'last_changed'> | undefined,
  now: number,
): number | null {
  if (!prev || !next) return null;
  const domain = doorbellDomain(next.entity_id);
  if (!domain) return null;
  if (domain === 'binary_sensor') {
    if (prev.state !== 'off' || next.state !== 'on') return null;
    const t = Date.parse(next.last_changed);
    return Number.isFinite(t) ? t : now;
  }
  if (next.state === prev.state) return null;
  const t = stampOf(next.state);
  if (t === null || now - t > DOORBELL_FRESH_MS) return null;
  return t;
}

/**
 * Ring times (epoch ms, ascending) from an entity's recorded history (`history/history_during_period`, minimal).
 * Same rules as live: a binary sensor rings on off → on, an event/button on each new timestamp. Rings closer than
 * DOORBELL_MERGE_MS are one.
 */
export function doorbellRingsFromHistory(entityId: string, raw: readonly RawHistoryState[]): number[] {
  const domain = doorbellDomain(entityId);
  if (!domain) return [];
  const rings: number[] = [];
  let prev: string | undefined;
  for (const item of raw) {
    const s = item?.s;
    if (s === undefined) continue;
    const sec = item.lc ?? item.lu;
    if (domain === 'binary_sensor') {
      if (prev === 'off' && s === 'on' && sec !== undefined) rings.push(Math.round(sec * 1000));
    } else if (s !== prev) {
      const t = stampOf(s);
      if (t !== null) rings.push(t);
    }
    prev = s;
  }
  rings.sort((a, b) => a - b);
  return mergeRings(rings);
}

/** Drops rings that follow the previous one within DOORBELL_MERGE_MS. Input ascending. */
export function mergeRings(rings: readonly number[]): number[] {
  const out: number[] = [];
  for (const t of rings) {
    const last = out[out.length - 1];
    if (last !== undefined && t - last < DOORBELL_MERGE_MS) continue;
    out.push(t);
  }
  return out;
}

/** Rings after `seenAt` (epoch ms; 0 = never looked), newest first. */
export function missedRings(rings: readonly number[], seenAt: number): number[] {
  return rings.filter((t) => t > seenAt).sort((a, b) => b - a);
}

const NAME_HINT = /klingel|doorbell|besucher|visitor|türklingel|turklingel|sonnette|timbre|campanello|campainha|dörrklocka|ringklocka/i;

function displayName(e: HassEntity): string {
  return str(e.attributes['friendly_name']) || e.entity_id;
}

/**
 * Entities that can serve as a doorbell, likely ones first: an `event` with device class `doorbell`, then names or ids
 * that say doorbell in one of the UI languages (Reolink's "Besucher"/"Visitor" sensor has no device class), then every
 * other binary sensor, event and button, by name. Unavailable entities stay in the list (a doorbell can be offline).
 */
export function doorbellCandidates(entities: readonly HassEntity[]): { entityId: string; name: string; likely: boolean }[] {
  const out: { entityId: string; name: string; likely: boolean }[] = [];
  for (const e of entities) {
    if (!doorbellDomain(e.entity_id)) continue;
    const name = displayName(e);
    const likely = e.attributes['device_class'] === 'doorbell' || NAME_HINT.test(name) || NAME_HINT.test(e.entity_id);
    out.push({ entityId: e.entity_id, name, likely });
  }
  return out.sort((a, b) => Number(b.likely) - Number(a.likely) || a.name.localeCompare(b.name));
}

/** A `select` that plays quick-reply messages, likely ones first (Reolink: "…Schnellantwort-Nachricht abspielen"). */
export function quickReplyCandidates(entities: readonly HassEntity[]): { entityId: string; name: string; likely: boolean }[] {
  const hint = /quick_reply|schnellantwort|quick reply|réponse rapide|risposta rapida|respuesta rápida|resposta rápida|snabbsvar/i;
  return entities
    .filter((e) => e.entity_id.startsWith('select.'))
    .map((e) => {
      const name = displayName(e);
      return { entityId: e.entity_id, name, likely: hint.test(name) || hint.test(e.entity_id) };
    })
    .sort((a, b) => Number(b.likely) - Number(a.likely) || a.name.localeCompare(b.name));
}

/** Locks that can open a door, likely ones first (names that say front door / door in one of the UI languages). */
export function lockCandidates(entities: readonly HassEntity[]): { entityId: string; name: string; likely: boolean }[] {
  const hint = /haust[üu]r|t[üu]r|door|porte|puerta|porta|dörr|entr/i;
  return entities
    .filter((e) => e.entity_id.startsWith('lock.'))
    .map((e) => {
      const name = displayName(e);
      return { entityId: e.entity_id, name, likely: hint.test(name) || hint.test(e.entity_id) };
    })
    .sort((a, b) => Number(b.likely) - Number(a.likely) || a.name.localeCompare(b.name));
}

/** The quick-reply messages a select offers (without the "off"/empty entries Reolink lists). */
export function quickReplyOptions(e: HassEntity | undefined): string[] {
  const opts = e?.attributes['options'];
  if (!Array.isArray(opts)) return [];
  return opts.filter((o): o is string => typeof o === 'string' && o !== '' && o.toLowerCase() !== 'off');
}

/** The camera whose name shares the most words with the doorbell's name (Sentinel "Klingel JaJo" ↔ HA "Klingel JaJo Besucher"). */
export function suggestDoorbellCamera(doorbellName: string, cameras: readonly { id: string; name: string }[]): string | null {
  const words = (s: string) => new Set(s.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => w.length > 1));
  const want = words(doorbellName);
  let best: { id: string; score: number } | null = null;
  for (const c of cameras) {
    const have = words(c.name);
    let score = 0;
    for (const w of have) if (want.has(w)) score++;
    if (NAME_HINT.test(c.name)) score += 0.5;
    if (score > 0 && (!best || score > best.score)) best = { id: c.id, score };
  }
  return best?.id ?? null;
}

/** Name shown for a door: its own name, else the entity's name. */
export function doorbellName(cfg: DoorbellConfig, entity: HassEntity | undefined): string {
  return cfg.name || (entity ? displayName(entity) : cfg.entityId);
}
