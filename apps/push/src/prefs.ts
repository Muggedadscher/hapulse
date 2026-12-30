// What a person wants to be told. Stored here per Home Assistant user, so it applies on all their devices and nobody
// else's. Smoke, gas, water and alarm have no switch on purpose.

import { DANGER_KINDS, type NoteKind } from './note.js';

/** `gong` = the house's gong, `standard` = the iPhone's own sound, `off` = silent. */
export const RING_SOUNDS = ['gong', 'standard', 'off'] as const;
export type RingSound = (typeof RING_SOUNDS)[number];

export interface Prefs {
  ring: boolean;
  ringPicture: boolean;
  ringSound: RingSound;
  /** Quick replies of the doorbell that are not offered in the notification. The first two others are. */
  ringRepliesOff: string[];
  rain: boolean;
  waste: boolean;
  person: boolean;
  faults: boolean;
  /** Live Activities: oven and garage on the Lock Screen. */
  live: boolean;
}

export const DEFAULT_PREFS: Readonly<Prefs> = {
  ring: true,
  ringPicture: true,
  ringSound: 'gong',
  ringRepliesOff: [],
  rain: true,
  waste: true,
  person: false,
  faults: true,
  live: true,
};

/** Two replies fit next to "Öffnen" and "Live ansehen". */
export const MAX_REPLIES = 2;

/** Type-checked over the defaults (or over what is stored): an app of another version may send more or less. */
export function sanitizePrefs(raw: unknown, base: Readonly<Prefs> = DEFAULT_PREFS): Prefs {
  const r = raw && typeof raw === 'object' && !Array.isArray(raw) ? (raw as Record<string, unknown>) : {};
  const flag = (k: 'ring' | 'ringPicture' | 'rain' | 'waste' | 'person' | 'faults' | 'live') => (typeof r[k] === 'boolean' ? (r[k] as boolean) : base[k]);
  const off = r.ringRepliesOff;
  return {
    ring: flag('ring'),
    ringPicture: flag('ringPicture'),
    ringSound: RING_SOUNDS.find((s) => s === r.ringSound) ?? base.ringSound,
    ringRepliesOff: Array.isArray(off)
      ? [...new Set(off.filter((x): x is string => typeof x === 'string' && x !== '' && x.length <= 200))].slice(0, 50)
      : [...base.ringRepliesOff],
    rain: flag('rain'),
    waste: flag('waste'),
    person: flag('person'),
    faults: flag('faults'),
    live: flag('live'),
  };
}

export function wants(prefs: Prefs, kind: NoteKind): boolean {
  // a message goes to one person who was chosen on the server for it: no switch
  if (DANGER_KINDS.has(kind) || kind === 'message' || kind === 'test') return true;
  if (kind === 'fault' || kind === 'camera') return prefs.faults;
  return prefs[kind as 'ring' | 'rain' | 'waste' | 'person'];
}
