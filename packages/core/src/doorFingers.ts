/**
 * [fork] Fingerprints and guests of the front-door controller (doorController.ts; firmware docs/02-firmware.md in the
 * repo Muggedadscher/tuercontroller): the finger list as the page shows it, who may change what, the names of fingers
 * and guests, a guest's last day, and the steps of enrolling. Pure rules, no React/DOM.
 *
 * The controller stores a resident as the Home Assistant person's id (`person.alex`), a guest as a plain name; every
 * finger has a label ("Zeigefinger rechts"). Labels the page picks itself are stored in German, the firmware's
 * language, and shown in the language of the UI (`doorFingerKey`).
 */

import type { HassEntity } from './types.js';

// ---------------------------------------------------------------------------
// Finger names
// ---------------------------------------------------------------------------

export const DOOR_FINGERS = ['thumb', 'index', 'middle', 'ring', 'little'] as const;
export type DoorFingerName = (typeof DOOR_FINGERS)[number];
export const DOOR_HANDS = ['left', 'right'] as const;
export type DoorHand = (typeof DOOR_HANDS)[number];
/** Locale key below `door.fingerName` ("index_right"). */
export type DoorFingerKey = `${DoorFingerName}_${DoorHand}`;

const STORED_FINGER: Record<DoorFingerName, string> = {
  thumb: 'Daumen', index: 'Zeigefinger', middle: 'Mittelfinger', ring: 'Ringfinger', little: 'Kleiner Finger',
};
const STORED_HAND: Record<DoorHand, string> = { left: 'links', right: 'rechts' };

/** The label the controller stores for a finger ("Zeigefinger rechts"). */
export function doorFingerStored(finger: DoorFingerName, hand: DoorHand): string {
  return `${STORED_FINGER[finger]} ${STORED_HAND[hand]}`;
}

/** Which finger a stored label names, null for a label somebody wrote. */
export function doorFingerKey(label: string): DoorFingerKey | null {
  for (const f of DOOR_FINGERS) {
    for (const h of DOOR_HANDS) if (sameDoorName(label, doorFingerStored(f, h))) return `${f}_${h}`;
  }
  return null;
}

/** The firmware compares names like this: A–Z without case, everything else exactly. */
export function sameDoorName(a: string, b: string): boolean {
  const low = (s: string) => s.replace(/[A-Z]/g, (c) => c.toLowerCase());
  return low(a) === low(b);
}

/** The firmware's limit for a person's and a finger's name (UTF-8, an umlaut counts twice). */
export const DOOR_NAME_MAX_BYTES = 32;

export type DoorNameProblem = 'empty' | 'long' | 'taken' | 'reserved';

/** A typed name as it is sent: without spaces around it, inner ones single. */
export function tidyDoorName(name: string): string {
  return name.trim().replace(/\s+/g, ' ');
}

/** What is wrong with a new name, null = fine. `taken` = the names it must not repeat (without its own). */
export function doorNameProblem(name: string, taken: readonly string[], guest: boolean): DoorNameProblem | null {
  const n = tidyDoorName(name);
  if (!n) return 'empty';
  if (new TextEncoder().encode(n).length > DOOR_NAME_MAX_BYTES) return 'long';
  // `person.…` is a resident's id
  if (guest && /^person\./i.test(n)) return 'reserved';
  return taken.some((t) => sameDoorName(t, n)) ? 'taken' : null;
}

// ---------------------------------------------------------------------------
// The list
// ---------------------------------------------------------------------------

export interface DoorFinger {
  /** as stored */
  name: string;
  slot: number;
  /** epoch ms, null = unknown (no clock while it was enrolled) */
  enrolledAt: number | null;
  /** false = the sensor holds no print for it (exchanged sensor): it does not open */
  print: boolean;
}

export interface DoorFingerPerson {
  name: string;
  /** last moment the fingers open (epoch ms), null = no end */
  until: number | null;
  fingers: DoorFinger[];
}

export interface DoorFingerList {
  slots: number;
  used: number;
  persons: DoorFingerPerson[];
  /** slots with a print without a name */
  unnamed: number[];
}

export interface DoorFingerPart extends DoorFingerList {
  part: number;
  parts: number;
}

function num(v: unknown): number | null {
  return typeof v === 'number' && Number.isFinite(v) ? v : null;
}

/** One answer of `finger_liste` (at most 50 fingers each), null when it is not one. */
export function parseDoorFingerPart(raw: unknown): DoorFingerPart | null {
  if (typeof raw !== 'object' || raw === null) return null;
  const o = raw as Record<string, unknown>;
  const slots = num(o['faecher']);
  if (slots === null || !Array.isArray(o['personen'])) return null;
  const persons: DoorFingerPerson[] = [];
  for (const p of o['personen'] as unknown[]) {
    if (typeof p !== 'object' || p === null) continue;
    const q = p as Record<string, unknown>;
    if (typeof q['name'] !== 'string' || !q['name']) continue;
    const until = num(q['bis']) ?? 0;
    const fingers: DoorFinger[] = [];
    for (const f of Array.isArray(q['finger']) ? (q['finger'] as unknown[]) : []) {
      if (typeof f !== 'object' || f === null) continue;
      const g = f as Record<string, unknown>;
      const slot = num(g['fach']);
      if (typeof g['name'] !== 'string' || slot === null) continue;
      const at = num(g['angelernt']) ?? 0;
      fingers.push({ name: g['name'], slot, enrolledAt: at > 0 ? at * 1000 : null, print: g['abdruck'] !== false });
    }
    persons.push({ name: q['name'], until: until > 0 ? until * 1000 : null, fingers });
  }
  const free = num(o['frei']);
  const total = num(o['finger_gesamt']) ?? 0;
  return {
    slots,
    used: free === null ? total : Math.max(0, slots - free),
    persons,
    unnamed: (Array.isArray(o['ohne_name']) ? (o['ohne_name'] as unknown[]) : []).flatMap((x) => num(x) ?? []),
    part: num(o['teil']) ?? 1,
    parts: Math.max(1, num(o['teile']) ?? 1),
  };
}

/** The parts as one list; a person whose fingers fall into two parts is one person again. */
export function mergeDoorFingerParts(parts: readonly DoorFingerPart[]): DoorFingerList {
  const persons: DoorFingerPerson[] = [];
  const unnamed: number[] = [];
  for (const part of parts) {
    for (const p of part.persons) {
      const known = persons.find((x) => x.name === p.name);
      if (known) known.fingers.push(...p.fingers.filter((f) => !known.fingers.some((g) => g.slot === f.slot)));
      else persons.push({ ...p, fingers: [...p.fingers] });
    }
    unnamed.push(...part.unnamed.filter((n) => !unnamed.includes(n)));
  }
  const first = parts[0];
  return { slots: first?.slots ?? 0, used: first?.used ?? 0, persons, unnamed };
}

// ---------------------------------------------------------------------------
// Residents and guests
// ---------------------------------------------------------------------------

const PERSON_ID = /^person\.[a-z0-9_]+$/;

export function isDoorResident(name: string): boolean {
  return PERSON_ID.test(name);
}

export interface DoorResident {
  /** `person.<id>`, what the controller stores */
  id: string;
  name: string;
  fingers: DoorFinger[];
  /** the person linked to the signed-in account */
  me: boolean;
  canEdit: boolean;
}

/**
 * The people of the house with their fingers: every person of Home Assistant that is not hidden in HAPulse, and any
 * other the controller still has fingers of; the signed-in one first, then by name.
 *
 * Who may change a resident's fingers (plan "Wer was darf"): the resident, everyone for a person without an account
 * (nobody else could), and for all of them admins and the wall tablet (an account without a person).
 */
export function doorResidents(
  list: DoorFingerList | null,
  persons: readonly HassEntity[],
  hidden: ReadonlySet<string>,
  user: { id: string; is_admin: boolean } | null,
): DoorResident[] {
  const account = (e: HassEntity): string | null => {
    const id = e.attributes['user_id'];
    return typeof id === 'string' && id ? id : null;
  };
  const people = persons.filter((e) => PERSON_ID.test(e.entity_id));
  const wall = !!user && !people.some((e) => account(e) === user.id);
  const all = !!user && (user.is_admin || wall);
  const fingersOf = (id: string) => list?.persons.find((p) => p.name === id)?.fingers ?? [];
  const out: DoorResident[] = [];
  for (const e of people) {
    const fingers = fingersOf(e.entity_id);
    if (hidden.has(e.entity_id) && fingers.length === 0) continue;
    const owner = account(e);
    const me = !!user && owner === user.id;
    out.push({
      id: e.entity_id,
      name: String(e.attributes['friendly_name'] ?? '').trim() || e.entity_id,
      fingers,
      me,
      canEdit: !!user && (all || me || owner === null),
    });
  }
  // removed from Home Assistant, still in the controller: their fingers still open the door
  for (const p of list?.persons ?? []) {
    if (PERSON_ID.test(p.name) && !people.some((e) => e.entity_id === p.name)) {
      out.push({ id: p.name, name: p.name, fingers: p.fingers, me: false, canEdit: all });
    }
  }
  return out.sort((a, b) => Number(b.me) - Number(a.me) || a.name.localeCompare(b.name) || (a.id < b.id ? -1 : 1));
}

export interface DoorGuest extends DoorFingerPerson {
  expired: boolean;
}

/** The guests by name, expired ones last (the latest first). */
export function doorGuests(list: DoorFingerList | null, now: number): DoorGuest[] {
  return (list?.persons ?? [])
    .filter((p) => !PERSON_ID.test(p.name))
    .map((p) => ({ ...p, expired: p.until !== null && p.until <= now }))
    .sort((a, b) => Number(a.expired) - Number(b.expired)
      || (a.expired ? (b.until ?? 0) - (a.until ?? 0) : 0)
      || a.name.localeCompare(b.name));
}

/** How long a guest may open. `date` = until the end of a chosen day. */
export const DOOR_GUEST_TERMS = ['tonight', 'week', 'date', 'never'] as const;
export type DoorGuestTerm = (typeof DOOR_GUEST_TERMS)[number];

/** The last second of the day `days` after the one of `at`, in the viewer's time zone (epoch ms). */
export function doorEndOfDay(at: number, days = 0): number {
  const d = new Date(at);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + days, 23, 59, 59, 0).getTime();
}

/** What is sent as `bis` (Unix seconds, 0 = no end). `date` = any moment of the chosen day. */
export function doorGuestUntil(term: DoorGuestTerm, now: number, date: number): number {
  if (term === 'never') return 0;
  return doorEndOfDay(term === 'date' ? date : now, term === 'week' ? 7 : 0) / 1000;
}

// ---------------------------------------------------------------------------
// Enrolling
// ---------------------------------------------------------------------------

/** The firmware ends an enrolment after this. */
export const DOOR_ENROLL_S = 60;

export type DoorEnrollStep = 'start' | 'touch' | 'lift' | 'again' | 'done' | 'failed';
/** Why it failed: the firmware's reasons; the controller lost its connection; it ended while nobody was looking. */
export type DoorEnrollReason = 'mismatch' | 'unclear' | 'cancelled' | 'timeout' | 'failed' | 'offline' | 'unseen';

export interface DoorEnroll {
  step: DoorEnrollStep;
  reason?: DoorEnrollReason | undefined;
  /** 0–1, how full the circle is */
  progress: number;
}

const RUNNING: Readonly<Record<string, DoorEnrollStep>> = { auflegen: 'touch', abheben: 'lift', nochmal_auflegen: 'again' };
const ENDED: Readonly<Record<string, DoorEnrollReason>> = {
  passt_nicht: 'mismatch', lesefehler: 'unclear', abgebrochen: 'cancelled', zeit_abgelaufen: 'timeout', fehlgeschlagen: 'failed',
};

/**
 * The next step from "Anlernen" and "Anlernen Fortschritt". The result of the enrolment before it stands for 10 s: an
 * end counts only once this one has run. An end is final, the circle never runs backwards.
 */
export function doorEnrollNext(prev: DoorEnroll, state: string | undefined, percent: number | null): DoorEnroll {
  if (prev.step === 'done' || prev.step === 'failed') return prev;
  const running = state === undefined ? undefined : RUNNING[state];
  if (running) {
    const p = percent === null || !Number.isFinite(percent) ? 0 : Math.min(1, Math.max(0, percent / 100));
    // the first touch: a percentage still there belongs to the enrolment before
    return { step: running, progress: running === 'touch' ? 0 : Math.max(prev.progress, p) };
  }
  if (prev.step === 'start') return prev;
  if (state === 'fertig') return { step: 'done', progress: 1 };
  if (state !== undefined && ENDED[state]) return { step: 'failed', reason: ENDED[state], progress: prev.progress };
  // "bereit" without an end in between: the end came and went while the connection was lost. Whether the finger was
  // stored is in the controller's list, not here
  if (state === undefined || state === 'unavailable') return { step: 'failed', reason: 'offline', progress: prev.progress };
  return state === 'bereit' ? { step: 'failed', reason: 'unseen', progress: prev.progress } : prev;
}

/** Seconds left of the enrolment. */
export function doorEnrollLeft(startedAt: number, now: number): number {
  return Math.min(DOOR_ENROLL_S, Math.max(0, Math.ceil(DOOR_ENROLL_S - (now - startedAt) / 1000)));
}

/** The controller's own reasons (`error_message` in the firmware, always German); Home Assistant puts its words around them. */
const REFUSALS = [
  'Es wird gerade', 'gibt es', 'Alle Fächer belegt', 'Diese Person hat einen anderen Ablauf', 'Der Ablauf liegt', 'Bitte ',
  'ließ sich nicht', 'Der Fingersensor antwortet nicht', 'NICHT gelöscht',
];
/** Home Assistant gives these codes also when it could not reach the controller or did not hear from it in time. */
const VAGUE_CODES: ReadonlySet<string> = new Set(['home_assistant_error', 'unknown_error', 'timeout']);

const errorPart = (err: unknown, key: 'code' | 'message'): unknown =>
  typeof err === 'object' && err !== null ? (err as Record<string, unknown>)[key] : undefined;

/**
 * Was an action surely not carried out? Only when the controller gave its reason, or Home Assistant turned the call away
 * itself (`not_found`, `unauthorized`, …). Any other error says nothing about the controller: it may have done it.
 */
export function doorRefused(err: unknown): boolean {
  const code = errorPart(err, 'code');
  if (typeof code !== 'string') return false;
  const message = String(errorPart(err, 'message') ?? '');
  return !VAGUE_CODES.has(code) || REFUSALS.some((x) => message.includes(x));
}

/** The answer to calling off an enrolment that is over already: no finger is being enrolled at the sensor. */
export function doorNothingToCancel(err: unknown): boolean {
  return String(errorPart(err, 'message') ?? '').includes('kein Finger angelernt');
}
