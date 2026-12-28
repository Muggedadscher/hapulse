// When does who get a notification? Pure rules: Home Assistant's and Sentinel's states go in, notes come out. No network
// and no clock of its own, so every rule is tested (test/rules.test.ts). What has already been reported lives in
// `RulesState`, which the service stores: a restart neither repeats a note nor misses a danger that is still there.

import { createHash } from 'node:crypto';
import {
  DOORBELL_MERGE_MS,
  buildDeviceAreaMap,
  detectWasteBins,
  doorbellRingAt,
  lockIsOpen,
  quickReplyOptions,
  resolveEntityAreaId,
  weatherOutlook,
  type DoorbellConfig,
  type HassEntity,
  type HassEntityMap,
  type Registries,
  type WeatherForecast,
} from '@hapulse/core';
import { sentinelRecordingState, type SentinelCamera, type SentinelRecentEvent } from '@sentinel-nvr/web/api';
import { TTL, type Note, type NoteKind } from './note.js';

/** A doorbell opened by someone this long after the ring still belongs to that ring. */
export const OPENED_WINDOW_MS = 5 * 60_000;
/** A danger counts as over once its sensor has been quiet this long (a flickering sensor stays one danger). */
export const OVER_AFTER_MS = 60_000;
/** A fault or a camera that does not record is reported once it has lasted this long (restarts are no news). */
export const FAULT_AFTER_MS = 10 * 60_000;
/** Rain is announced this long before it starts. */
export const RAIN_AHEAD_MS = 60 * 60_000;
/** One rain warning per this time: the forecast moves back and forth. */
export const RAIN_AGAIN_MS = 6 * 3_600_000;
/** Bins are announced on the evening before, from 18:00; until 22:00 if the service was not running then. */
export const WASTE_HOURS = { from: 18, to: 22 } as const;
/** A person at a camera: older events are no news (Sentinel fills gaps later), one update per camera and minute. */
export const PERSON_FRESH_MS = 5 * 60_000;
export const PERSON_AGAIN_MS = 60_000;

/** What the rules look at. */
export interface House {
  entities: HassEntityMap;
  registries: Registries | null;
  doorbells: readonly DoorbellConfig[];
  /** The admin's hidden entities. Dangers count although their entity is hidden. */
  hidden: ReadonlySet<string>;
  /** Weather entity and its hourly forecast. */
  weather: { entityId: string; hourly: readonly WeatherForecast[] } | null;
}

interface DangerState {
  id: string;
  kind: NoteKind;
  at: number;
  /** Since when the sensor is quiet. */
  quietAt?: number;
  /** Who takes care of it ("Ich kümmere mich"). */
  taken?: string;
}

export interface RulesState {
  danger: Record<string, DangerState>;
  /** Reported faults: entity id or `camera:<id>`. */
  faults: Record<string, { id: string; at: number }>;
  rainAt: number;
  /** Day (YYYY-MM-DD) whose bins were announced. */
  wasteDay: string;
  /** Per camera: today's count of persons, the newest event, the last note. */
  persons: Record<string, { day: string; count: number; ts: number; sentAt: number; open: boolean }>;
}

export const emptyState = (): RulesState => ({ danger: {}, faults: {}, rainAt: 0, wasteDay: '', persons: {} });

const DANGER_CLASS: Readonly<Record<string, NoteKind>> = { smoke: 'smoke', gas: 'gas', carbon_monoxide: 'gas', moisture: 'leak' };

const deviceClass = (e: HassEntity): string => (typeof e.attributes.device_class === 'string' ? e.attributes.device_class : '');
export const nameOf = (e: HassEntity): string => String(e.attributes.friendly_name ?? '').trim() || e.entity_id;
export const changedAt = (e: HassEntity, now: number): number => {
  const t = Date.parse(e.last_changed);
  return Number.isFinite(t) ? Math.min(t, now) : now;
};
/** Short and stable for a notification id; entity ids can be longer than Apple's 64 bytes. */
export const short = (s: string): string => createHash('sha256').update(s).digest('hex').slice(0, 12);
/** Local calendar day; the service runs in the house's time zone. */
export const localDay = (ms: number): string => {
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

function dangerKind(e: HassEntity): NoteKind | null {
  if (e.entity_id.startsWith('alarm_control_panel.')) return 'alarm';
  return e.entity_id.startsWith('binary_sensor.') ? (DANGER_CLASS[deviceClass(e)] ?? null) : null;
}
const isDanger = (e: HassEntity): boolean => (e.entity_id.startsWith('alarm_control_panel.') ? e.state === 'triggered' : e.state === 'on');
/** Certainly not (any more): an unreachable sensor says nothing, its danger stays. */
const isQuiet = (e: HassEntity): boolean => !isDanger(e) && e.state !== 'unavailable' && e.state !== 'unknown';

/** Nobody at home: someone is known to be away and nobody is at home. Persons without a tracker do not count. */
export function nobodyHome(entities: HassEntityMap): boolean {
  const states = Object.values(entities).filter((e) => e.entity_id.startsWith('person.')).map((e) => e.state);
  return !states.includes('home') && states.some((s) => s !== 'unknown' && s !== 'unavailable');
}

/** The name of the person behind a Home Assistant user, or null. */
export function personOf(entities: HassEntityMap, userId: string | null | undefined): string | null {
  if (!userId) return null;
  const e = Object.values(entities).find((x) => x.entity_id.startsWith('person.') && x.attributes.user_id === userId);
  return e ? nameOf(e) : null;
}

export class Rules {
  /** Rings that may still get "… hat geöffnet": not stored, five minutes do not outlive a restart. */
  readonly #rings = new Map<string, { note: Note; at: number; opened: boolean }>();

  constructor(readonly state: RulesState) {}

  #area(house: House, entityId: string): { id: string; name: string } | null {
    const reg = house.registries;
    const entry = reg?.entities.find((r) => r.entity_id === entityId);
    if (!reg || !entry) return null;
    const id = resolveEntityAreaId(entry, buildDeviceAreaMap(reg.devices));
    const area = reg.areas.find((a) => a.area_id === id);
    return area ? { id: area.area_id, name: area.name } : null;
  }

  /** The room, else the entity's own name. */
  #place = (house: House, e: HassEntity): string => this.#area(house, e.entity_id)?.name ?? nameOf(e);

  /** The device's name where there is one: "Batteriespeicher" instead of "Batteriespeicher Fault". */
  #deviceName(house: House, e: HassEntity): string {
    const deviceId = house.registries?.entities.find((r) => r.entity_id === e.entity_id)?.device_id;
    const dev = deviceId ? house.registries?.devices.find((d) => d.id === deviceId) : undefined;
    return (dev?.name_by_user || dev?.name || '').trim() || nameOf(e);
  }

  /** New states from Home Assistant. `prev` is empty on the first call after a start. */
  entities(prev: HassEntityMap, house: House, now: number): Note[] {
    const out: Note[] = [];
    const next = house.entities;
    for (const bell of house.doorbells) {
      const at = doorbellRingAt(prev[bell.entityId], next[bell.entityId], now);
      const last = this.#rings.get(bell.id);
      if (at !== null && !(last && at - last.at < DOORBELL_MERGE_MS)) {
        const note = this.#ring(bell, house, at);
        this.#rings.set(bell.id, { note, at, opened: false });
        out.push(note);
      }
      const opened = this.#opened(bell, prev, next, now);
      if (opened) out.push(opened);
    }
    for (const e of Object.values(next)) {
      if (prev[e.entity_id] === e) continue;
      const kind = dangerKind(e);
      if (!kind) continue;
      const known = this.state.danger[e.entity_id];
      if (isDanger(e)) {
        if (known) delete known.quietAt;
        else out.push(this.#danger(kind, e, house, now));
      } else if (known && isQuiet(e)) known.quietAt ??= changedAt(e, now);
    }
    return out;
  }

  #ring(bell: DoorbellConfig, house: House, at: number): Note {
    const replies = bell.quickReplyEntity ? quickReplyOptions(house.entities[bell.quickReplyEntity]) : [];
    return {
      id: `ring-${short(bell.id)}-${at.toString(36)}`,
      kind: 'ring',
      level: 'time-sensitive',
      title: { key: 'push.plain', vars: { text: bell.name } },
      body: { key: 'push.ring.body' },
      data: {
        at,
        entityId: bell.entityId,
        ...(bell.cameraId ? { cameraId: bell.cameraId } : {}),
        ...(bell.lockEntity ? { lockEntity: bell.lockEntity } : {}),
        ...(replies.length ? { replyEntity: bell.quickReplyEntity!, replies } : {}),
      },
      ...(bell.cameraId ? { picture: { type: 'snapshot', cameraId: bell.cameraId, live: true } } : {}),
      ttlSec: TTL.ring,
    };
  }

  /** The door behind a ring was opened: the same notification says so, silently. */
  #opened(bell: DoorbellConfig, prev: HassEntityMap, next: HassEntityMap, now: number): Note | null {
    const ring = this.#rings.get(bell.id);
    const lock = bell.lockEntity ? next[bell.lockEntity] : undefined;
    const before = bell.lockEntity ? prev[bell.lockEntity] : undefined;
    if (!ring || ring.opened || !lock || !before || before.state === lock.state) return null;
    // from unreachable to open says nothing about when it was opened
    if (now - ring.at > OPENED_WINDOW_MS || !lockIsOpen(lock.state) || before.state !== 'locked') return null;
    ring.opened = true;
    const who = personOf(next, lock.context?.user_id);
    const time = { time: changedAt(lock, now) };
    return {
      ...ring.note,
      level: 'passive',
      body: who ? { key: 'push.ring.openedBy', vars: { name: who, time } } : { key: 'push.ring.opened', vars: { time } },
      data: { ...ring.note.data, done: true },
    };
  }

  #danger(kind: NoteKind, e: HassEntity, house: House, now: number): Note {
    const at = changedAt(e, now);
    const state: DangerState = { id: `${kind}-${short(e.entity_id)}-${at.toString(36)}`, kind, at };
    this.state.danger[e.entity_id] = state;
    return this.#dangerNote(state, e, house);
  }

  #dangerNote(s: DangerState, e: HassEntity, house: House): Note {
    const area = this.#area(house, e.entity_id);
    const over = s.quietAt !== undefined;
    let dry: string[] | undefined;
    if (s.kind === 'leak') {
      const others = Object.values(house.entities).filter((x) => x !== e && dangerKind(x) === 'leak' && x.state === 'off');
      dry = [...new Set(others.map((x) => this.#place(house, x)))].filter((p) => p !== area?.name).sort((a, b) => a.localeCompare(b));
    }
    const body: Note['body'] = over
      ? { key: 'push.danger.over', vars: { time: { time: s.quietAt! } } }
      : s.taken
        ? { key: 'push.danger.taken', vars: { name: s.taken } }
        : { key: `push.${s.kind}.body`, vars: { name: nameOf(e) } };
    return {
      id: s.id,
      kind: s.kind,
      level: over || s.taken ? 'passive' : 'critical',
      title: area ? { key: `push.${s.kind}.room`, vars: { room: area.name } } : { key: `push.${s.kind}.title` },
      body,
      data: {
        at: s.at,
        entityId: e.entity_id,
        ...(area ? { areaId: area.id, room: area.name } : {}),
        ...(dry?.length ? { dry } : {}),
        ...(over || s.taken ? { done: true } : {}),
      },
      ttlSec: TTL.danger,
    };
  }

  /** "Ich kümmere mich": the same notification on every device names who it is. Null when the danger is unknown or over. */
  take(noteId: string, name: string, house: House): Note | null {
    const found = Object.entries(this.state.danger).find(([, d]) => d.id === noteId);
    const e = found && house.entities[found[0]];
    if (!found || !e || found[1].quietAt !== undefined) return null;
    found[1].taken = name;
    return this.#dangerNote(found[1], e, house);
  }

  /** Everything that depends on the time: call it about every 15 seconds, once Home Assistant's states are there. */
  tick(house: House, now: number): Note[] {
    const out: Note[] = [];
    for (const [entityId, d] of Object.entries(this.state.danger)) {
      const e = house.entities[entityId];
      if (!e) delete this.state.danger[entityId];
      else if (d.quietAt !== undefined && now - d.quietAt >= OVER_AFTER_MS) {
        out.push(this.#dangerNote(d, e, house));
        delete this.state.danger[entityId];
      }
    }
    for (const [id, r] of this.#rings) if (now - r.at > OPENED_WINDOW_MS) this.#rings.delete(id);
    out.push(...this.#faults(house, now));
    const rain = this.#rain(house, now);
    if (rain) out.push(rain);
    const waste = this.#waste(house, now);
    if (waste) out.push(waste);
    return out;
  }

  /** Home Assistant's own fault sensors (device class `problem`): battery, garage door, … */
  #faults(house: House, now: number): Note[] {
    const out: Note[] = [];
    for (const e of Object.values(house.entities)) {
      if (!e.entity_id.startsWith('binary_sensor.') || deviceClass(e) !== 'problem') continue;
      const known = this.state.faults[e.entity_id];
      const since = changedAt(e, now);
      const title = { key: 'push.fault.title', vars: { name: this.#deviceName(house, e) } };
      if (e.state === 'on' && !known && !house.hidden.has(e.entity_id) && now - since >= FAULT_AFTER_MS) {
        const id = `fault-${short(e.entity_id)}-${since.toString(36)}`;
        this.state.faults[e.entity_id] = { id, at: since };
        out.push(this.#faultNote('fault', id, title, { key: 'push.fault.since', vars: { time: { time: since } } }, { at: since, entityId: e.entity_id }));
      } else if (e.state === 'off' && known) {
        delete this.state.faults[e.entity_id];
        out.push(this.#faultNote('fault', known.id, title, { key: 'push.fault.over', vars: { time: { time: since } } }, { at: known.at, entityId: e.entity_id, done: true }));
      }
    }
    return out;
  }

  #faultNote(kind: 'fault' | 'camera', id: string, title: Note['title'], body: Note['body'], data: Note['data']): Note {
    return { id, kind, level: data.done ? 'passive' : 'active', title, body, data, ttlSec: TTL.day };
  }

  #rain(house: House, now: number): Note | null {
    const w = house.weather;
    const state = w && house.entities[w.entityId]?.state;
    if (!w || !state || now - this.state.rainAt < RAIN_AGAIN_MS) return null;
    const next = weatherOutlook(state, w.hourly, now, RAIN_AHEAD_MS / 3_600_000);
    if (!next || next.kind === 'dry') return null;
    const open = Object.values(house.entities).filter(
      (e) => e.entity_id.startsWith('binary_sensor.') && deviceClass(e) === 'window' && e.state === 'on' && !house.hidden.has(e.entity_id),
    );
    if (open.length === 0) return null;
    this.state.rainAt = now;
    const rainFrom = Date.parse(next.at.datetime);
    const windows = [...new Set(open.map((e) => this.#place(house, e)))].sort((a, b) => a.localeCompare(b));
    const hours = w.hourly.filter((h) => Date.parse(h.datetime) > now - 3_600_000).slice(0, 12);
    return {
      id: `rain-${rainFrom.toString(36)}`,
      kind: 'rain',
      level: 'active',
      title: { key: `push.rain.${next.kind}`, vars: { count: open.length, time: { hour: rainFrom } } },
      body: { key: 'push.rain.body', vars: { windows: { list: windows } } },
      data: {
        at: now,
        rainFrom: hours[0] ? Date.parse(hours[0].datetime) : rainFrom,
        rain: hours.map((h) => h.precipitation ?? 0),
        windows,
      },
      ttlSec: RAIN_AHEAD_MS / 1000,
    };
  }

  #waste(house: House, now: number): Note | null {
    const hour = new Date(now).getHours();
    const day = localDay(now);
    if (hour < WASTE_HOURS.from || hour >= WASTE_HOURS.to || this.state.wasteDay === day) return null;
    const bins = detectWasteBins(house.entities, { hidden: house.hidden, nowMs: now }).filter((b) => b.daysTo === 1);
    // sensors may still be loading: the day is done only once something was found
    if (bins.length === 0) return null;
    this.state.wasteDay = day;
    return {
      id: `waste-${day}`,
      kind: 'waste',
      level: 'passive',
      title: { key: 'push.plain', vars: { text: { list: bins.map((b) => b.name) } } },
      body: { key: 'push.waste.body', vars: { count: bins.length } },
      data: { at: now, entityId: bins[0]!.entityId },
      ttlSec: TTL.day,
    };
  }

  /** Sentinel's cameras: one that should record but does not, for at least ten minutes. `since` = first seen like that. */
  cameras(list: readonly SentinelCamera[], since: Map<string, number>, now: number): Note[] {
    const out: Note[] = [];
    for (const c of list) {
      const key = `camera:${c.id}`;
      const known = this.state.faults[key];
      const state = sentinelRecordingState(c);
      const title = { key: 'push.camera.title' };
      if (state === 'stalled' || state === 'offline') {
        if (!since.has(c.id)) since.set(c.id, now);
        const at = Math.min(since.get(c.id)!, c.stalledSince ?? now, c.lastSegmentAt && c.lastSegmentAt > 0 ? c.lastSegmentAt : now);
        if (known || now - at < FAULT_AFTER_MS) continue;
        const id = `camera-${short(c.id)}-${at.toString(36)}`;
        this.state.faults[key] = { id, at };
        out.push(this.#faultNote('camera', id, title, { key: 'push.camera.since', vars: { name: c.name, time: { time: at } } }, { at, cameraId: c.id }));
      } else {
        since.delete(c.id);
        if (!known) continue;
        delete this.state.faults[key];
        // switched off by hand is no "records again"
        if (state === 'ok') {
          out.push(this.#faultNote('camera', known.id, title, { key: 'push.camera.over', vars: { name: c.name, time: { time: now } } }, { at: known.at, cameraId: c.id, done: true }));
        }
      }
    }
    return out;
  }

  /** Sentinel's newest events: a person at a camera while nobody is home. One quiet notification per camera and day. */
  events(list: readonly SentinelRecentEvent[], away: boolean, now: number): Note[] {
    const out: Note[] = [];
    const day = localDay(now);
    for (const ev of [...list].sort((a, b) => a.ts - b.ts)) {
      const p = (this.state.persons[ev.camera] ??= { day, count: 0, ts: 0, sentAt: 0, open: false });
      if (p.day !== day) Object.assign(p, { day, count: 0 });
      if (ev.ts <= p.ts || !ev.classes.includes('person')) continue;
      p.ts = ev.ts;
      // seen, but no news: someone is home, or it is long over (first start, filled gap)
      if (!away || now - ev.ts > PERSON_FRESH_MS || localDay(ev.ts) !== day) continue;
      p.count += 1;
      p.open = true;
    }
    for (const [cameraId, p] of Object.entries(this.state.persons)) {
      if (!p.open || now - p.sentAt < PERSON_AGAIN_MS) continue;
      p.open = false;
      p.sentAt = now;
      const camera = list.find((e) => e.camera === cameraId)?.cameraName ?? cameraId;
      const more = p.count - 1;
      out.push({
        id: `person-${short(cameraId)}-${day}`,
        kind: 'person',
        level: 'passive',
        title: { key: 'push.person.title' },
        body: more > 0 ? { key: 'push.person.more', vars: { camera, count: more } } : { key: 'push.person.body', vars: { camera } },
        data: { at: p.ts, cameraId },
        picture: { type: 'event', cameraId, ts: p.ts },
        ttlSec: TTL.day,
      });
    }
    return out;
  }
}
