/**
 * [fork] Doorbell ("Klingel") — pure rules, no React/DOM, shared with the iOS app.
 *
 * HAPulse finds the doorbells itself (`findDoorbells`): the Home Assistant entity that reports a press, the quick-reply
 * select of the same device and the Sentinel camera with the device's name. Nothing is tied to one brand: Reolink's
 * "Besucher" sensor (`binary_sensor`, translation key `visitor`), an `event` entity with device class `doorbell` (Ring,
 * Doorbird, ESPHome) or, as a fallback, a binary sensor or event whose name says doorbell. An admin only switches a found
 * doorbell off or gives it a door lock (GLOBAL `customization.doorbells`, `sanitizeDoorbellSettings`).
 *
 * Sound has one place too (Jannick 19.12.2026, "eine Klingel-Seite für alles"): per doorbell the admin sets where it
 * sounds — the doorbell's own chime in Home Assistant (Reolink Chime: a device "via" the doorbell, its volume and
 * visitor tone are Home Assistant entities, `DoorbellChime`), the HAPulse gong on wall displays (on/off and a volume)
 * and the gong on the other open devices (on/off; their own volume). A device itself only says whether it is a wall
 * display.
 */

import type { HassEntity, Registries } from './types.js';
import type { RawHistoryState } from './sensorHistory.js';

/** A doorbell as the app uses it: what was found plus the admin's choice. */
export interface DoorbellConfig {
  /** Stable id: the entity that reports a press. */
  id: string;
  /** Display name: the device's name ("Klingel JaJo"), else the entity's. */
  name: string;
  /** Area of the device, or null. */
  area: string | null;
  /** The entity that reports a press. */
  entityId: string;
  /** Sentinel camera id that shows the door, or null (window without a picture). */
  cameraId: string | null;
  /** `select.*` entity that plays a quick-reply message at the door (Reolink), or null. */
  quickReplyEntity: string | null;
  /** `lock.*` entity of this door ("Öffnen" in the ring window, always with a confirmation), or null. */
  lockEntity: string | null;
  /** The ring window closes itself after this many seconds. */
  autoCloseSec: number;
  /** The doorbell's own chime in Home Assistant, or null. */
  chime: DoorbellChime | null;
  /** HAPulse plays its gong on wall displays. */
  wallSound: boolean;
  /** Volume of that gong on wall displays, 0–100 (100 = as loud as the device plays it). */
  wallVolume: number;
  /** HAPulse plays its gong on the other open devices (phones, computers), at their own volume. */
  otherSound: boolean;
}

/** A chime that rings with the doorbell (Reolink Chime), as Home Assistant shows it. */
export interface DoorbellChime {
  deviceId: string;
  name: string;
  /** `number.*` volume of the chime (Reolink 0–4), or null. */
  volumeEntity: string | null;
  /** `select.*` tone for the visitor (doorbell press); option `off` = silent. */
  toneEntity: string;
}

/** What the admin stores per found doorbell (GLOBAL). A doorbell without an entry is on, without a lock. */
export interface DoorbellSetting {
  entityId: string;
  enabled: boolean;
  lockEntity: string | null;
  wallSound: boolean;
  wallVolume: number;
  otherSound: boolean;
  /** The chime's tone before the admin switched it off, to give it back when it is switched on again. */
  chimeTone: string | null;
  /** `media_player`s that play the gong when it rings (a Home Assistant automation, doorbellSpeakers.ts). */
  speakers: string[];
  /** Their volume for the gong, 0–100. */
  speakerVolume: number;
}

/** A doorbell without an entry: on, without a lock, the gong everywhere at full volume. */
export const DOORBELL_SETTING_DEFAULTS: Omit<DoorbellSetting, 'entityId'> = {
  enabled: true,
  lockEntity: null,
  wallSound: true,
  wallVolume: 100,
  otherSound: true,
  chimeTone: null,
  speakers: [],
  speakerVolume: 30,
};

/** The chime's tone when it is switched on and no earlier tone is known (Reolink's own default). */
export const DOORBELL_CHIME_DEFAULT_TONE = 'originaltune';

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
const lockOrNull = (v: unknown): string | null => (typeof v === 'string' && v.startsWith('lock.') ? v : null);
const volume = (v: unknown): number => {
  const n = typeof v === 'number' ? v : Number.NaN;
  return Number.isFinite(n) ? Math.round(Math.min(100, Math.max(0, n))) : DOORBELL_SETTING_DEFAULTS.wallVolume;
};
const players = (v: unknown): string[] =>
  Array.isArray(v) ? [...new Set(v.filter((x): x is string => typeof x === 'string' && x.startsWith('media_player.')))] : [];
const speakerVolume = (v: unknown): number => {
  const n = typeof v === 'number' ? v : Number.NaN;
  return Number.isFinite(n) ? Math.round(Math.min(100, Math.max(0, n))) : DOORBELL_SETTING_DEFAULTS.speakerVolume;
};
const tone = (v: unknown): string | null => (typeof v === 'string' && v !== '' && v !== 'off' ? v : null);

/**
 * The stored admin choices, type-checked: a synced or imported document can carry anything. Entries without a usable
 * entity are dropped, doubled entities keep the first.
 */
export function sanitizeDoorbellSettings(raw: unknown): DoorbellSetting[] {
  if (!Array.isArray(raw)) return [];
  const out: DoorbellSetting[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
    const r = item as Record<string, unknown>;
    const entityId = str(r['entityId']);
    if (!doorbellDomain(entityId) || seen.has(entityId)) continue;
    seen.add(entityId);
    out.push({
      entityId,
      enabled: r['enabled'] !== false,
      lockEntity: lockOrNull(r['lockEntity']),
      wallSound: r['wallSound'] !== false,
      wallVolume: volume(r['wallVolume']),
      otherSound: r['otherSound'] !== false,
      chimeTone: tone(r['chimeTone']),
      speakers: players(r['speakers']),
      speakerVolume: speakerVolume(r['speakerVolume']),
    });
  }
  return out;
}

/** The admin's list with one doorbell changed (added when it had no entry yet). */
export function setDoorbellSetting(raw: unknown, entityId: string, patch: Partial<Omit<DoorbellSetting, 'entityId'>>): DoorbellSetting[] {
  const list = sanitizeDoorbellSettings(raw);
  const i = list.findIndex((d) => d.entityId === entityId);
  const cur = i >= 0 ? list[i]! : { entityId, ...DOORBELL_SETTING_DEFAULTS };
  const next = sanitizeDoorbellSettings([{ ...cur, ...patch }])[0] ?? cur;
  return i >= 0 ? list.map((d, j) => (j === i ? next : d)) : [...list, next];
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
/** Reolink's select that plays a message now (not "auto_quick_reply_message", which sets the automatic answer). */
const QUICK_REPLY_KEYS = new Set(['play_quick_reply_message']);
const QUICK_REPLY_HINT = /quick_reply|schnellantwort|quick reply|réponse rapide|risposta rapida|respuesta rápida|resposta rápida|snabbsvar/i;
const QUICK_REPLY_AUTO = /auto/i;

function displayName(e: HassEntity): string {
  return str(e.attributes['friendly_name']) || e.entity_id;
}

/** A doorbell HAPulse found, before the admin's choice. */
export interface FoundDoorbell {
  entityId: string;
  name: string;
  area: string | null;
  cameraId: string | null;
  quickReplyEntity: string | null;
  chime: DoorbellChime | null;
}

/** How sure the entity reports a doorbell press: 2 = by its kind, 1 = by its name, 0 = not a doorbell. */
function doorbellScore(e: HassEntity, reg: { translation_key?: string | null; entity_category?: string | null; disabled_by?: string | null } | undefined): number {
  const domain = doorbellDomain(e.entity_id);
  if (domain !== 'binary_sensor' && domain !== 'event') return 0;
  if (reg?.disabled_by || reg?.entity_category) return 0;
  if (reg?.translation_key === 'visitor' || e.attributes['device_class'] === 'doorbell') return 2;
  // the name counts only without a device class: a door controller's "Klingeltaster" (event, device_class button) is
  // the press of the same door, not a second doorbell
  if (e.attributes['device_class']) return 0;
  return NAME_HINT.test(displayName(e)) || NAME_HINT.test(e.entity_id) ? 1 : 0;
}

/**
 * The doorbells in this Home Assistant, one per device (the surest entity wins), by name. Each gets the quick-reply
 * select of its device (Reolink `play_quick_reply_message`, else a select whose name says quick reply and not "auto")
 * and the Sentinel camera whose name matches the device's (`suggestDoorbellCamera`). Without registries (demo, old
 * connection) every entity stands alone.
 */
export function findDoorbells(
  entities: readonly HassEntity[],
  registries: Registries | null,
  cameras: readonly { id: string; name: string }[],
): FoundDoorbell[] {
  const regOf = new Map((registries?.entities ?? []).map((r) => [r.entity_id, r]));
  const devOf = new Map((registries?.devices ?? []).map((d) => [d.id, d]));
  const areaOf = new Map((registries?.areas ?? []).map((a) => [a.area_id, a.name]));
  const best = new Map<string, { e: HassEntity; score: number }>();
  for (const e of entities) {
    const reg = regOf.get(e.entity_id);
    const score = doorbellScore(e, reg);
    if (score === 0) continue;
    const key = reg?.device_id ?? e.entity_id;
    const cur = best.get(key);
    if (!cur || score > cur.score || (score === cur.score && e.entity_id < cur.e.entity_id)) best.set(key, { e, score });
  }
  const out: FoundDoorbell[] = [];
  for (const [key, { e }] of best) {
    const reg = regOf.get(e.entity_id);
    const dev = reg?.device_id ? devOf.get(reg.device_id) : undefined;
    const name = (dev?.name_by_user || dev?.name || '').trim() || displayName(e);
    const areaId = reg?.area_id ?? dev?.area_id ?? null;
    let quickReplyEntity: string | null = null;
    if (dev) {
      const selects = entities.filter((x) => x.entity_id.startsWith('select.') && regOf.get(x.entity_id)?.device_id === key);
      const byKey = selects.find((x) => QUICK_REPLY_KEYS.has(regOf.get(x.entity_id)?.translation_key ?? ''));
      const byName = selects.find((x) => QUICK_REPLY_HINT.test(x.entity_id) && !QUICK_REPLY_AUTO.test(x.entity_id));
      quickReplyEntity = (byKey ?? byName)?.entity_id ?? null;
    }
    const chime = dev && registries ? findChime(dev.id, entities, registries) : null;
    out.push({
      entityId: e.entity_id,
      name,
      area: areaId ? (areaOf.get(areaId) ?? null) : null,
      cameraId: suggestDoorbellCamera(name, cameras),
      quickReplyEntity,
      chime,
    });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name));
}

/**
 * The chime of a doorbell: a device that Home Assistant lists "via" the doorbell's device and that has a visitor tone
 * (Reolink Chime: `select` with translation key `visitor_tone`, `number` `volume` 0–4). The first one by name; a
 * second chime of the same doorbell is left to Home Assistant.
 */
function findChime(
  doorbellDevice: string,
  entities: readonly HassEntity[],
  registries: Registries,
): DoorbellChime | null {
  const byDevice = new Map<string, Registries['entities'][number][]>();
  for (const r of registries.entities) {
    if (!r.device_id || r.disabled_by) continue;
    const list = byDevice.get(r.device_id) ?? [];
    list.push(r);
    byDevice.set(r.device_id, list);
  }
  const has = new Set(entities.map((e) => e.entity_id));
  const found: DoorbellChime[] = [];
  for (const d of registries.devices) {
    if (d.via_device_id !== doorbellDevice) continue;
    const own = (byDevice.get(d.id) ?? []).filter((r) => has.has(r.entity_id));
    const toneReg = own.find((r) => r.entity_id.startsWith('select.') && r.translation_key === 'visitor_tone');
    if (!toneReg) continue;
    const vol = own.find((r) => r.entity_id.startsWith('number.') && r.translation_key === 'volume');
    found.push({
      deviceId: d.id,
      name: (d.name_by_user || d.name || '').trim() || toneReg.entity_id,
      volumeEntity: vol?.entity_id ?? null,
      toneEntity: toneReg.entity_id,
    });
  }
  return found.sort((a, b) => a.name.localeCompare(b.name))[0] ?? null;
}

/** The doorbells the app uses: the found ones the admin did not switch off, with their lock. */
export function resolveDoorbells(found: readonly FoundDoorbell[], rawSettings: unknown): DoorbellConfig[] {
  const settings = new Map(sanitizeDoorbellSettings(rawSettings).map((s) => [s.entityId, s]));
  const out: DoorbellConfig[] = [];
  for (const f of found) {
    const s = settings.get(f.entityId);
    if (s && !s.enabled) continue;
    const d = s ?? { entityId: f.entityId, ...DOORBELL_SETTING_DEFAULTS };
    out.push({
      id: f.entityId,
      ...f,
      lockEntity: d.lockEntity,
      autoCloseSec: DOORBELL_AUTO_CLOSE_DEFAULT,
      wallSound: d.wallSound,
      wallVolume: d.wallVolume,
      otherSound: d.otherSound,
    });
  }
  return out;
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

/** `LockEntityFeature.OPEN` of Home Assistant. */
const LOCK_FEATURE_OPEN = 1;

/**
 * The service behind the doorbell's "Öffnen": `lock.open` where the lock can open the door itself (a Nuki pulls the
 * latch only on `open`, `unlock` just withdraws the bolt; a door buzzer offers both), else `lock.unlock`.
 */
export function doorbellOpenService(lock: Pick<HassEntity, 'attributes'> | undefined): 'open' | 'unlock' {
  const f = Number(lock?.attributes['supported_features'] ?? 0);
  return Number.isFinite(f) && (f & LOCK_FEATURE_OPEN) !== 0 ? 'open' : 'unlock';
}

/** The chime's visitor tone and whether it rings at all (`off`, unavailable or unknown = not ringing). */
export function chimeTone(tone: Pick<HassEntity, 'state'> | undefined): { on: boolean; tone: string | null } {
  const st = tone?.state ?? '';
  if (st === '' || NOT_A_STATE.has(st) || st === 'off') return { on: false, tone: null };
  return { on: true, tone: st };
}

/** The chime's volume entity as steps: value, lowest, highest (Reolink 0–4), or null when it has none. */
export function chimeVolume(e: Pick<HassEntity, 'state' | 'attributes'> | undefined): { value: number; min: number; max: number } | null {
  if (!e) return null;
  const value = Number(e.state);
  const min = Number(e.attributes['min'] ?? 0);
  const max = Number(e.attributes['max'] ?? 100);
  if (!Number.isFinite(value) || !Number.isFinite(min) || !Number.isFinite(max) || max <= min) return null;
  return { value: Math.min(max, Math.max(min, value)), min, max };
}

/**
 * Gain of the HAPulse gong for a volume 0–100. Squared, so the slider's middle sounds like half as loud (a linear
 * gain is loud almost to the end); 100 = the gong as before, 0 = silent.
 */
export function doorbellGongGain(volume: number): number {
  const v = Number.isFinite(volume) ? Math.min(100, Math.max(0, volume)) / 100 : 1;
  return v * v;
}
