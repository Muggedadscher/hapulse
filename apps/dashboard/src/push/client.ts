/**
 * [fork] The house's notification service (`apps/push`), which nginx serves under `/push/api/` next to the app: it tells
 * the iPhones and iPads with the HAPulse app what happened while the app is closed. A browser only chooses what is told,
 * looks after the devices and shows the messages the house assistant has passed on. Every call carries this session's Home Assistant access token. Interface:
 * apps/push/README.md; the app's side of it: HAPulseKit `PushService.swift`, `PushHTTP.swift`, `DemoPush.swift`.
 */

import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';

const BASE = '/push/api/';
const TIMEOUT_MS = 10_000;

/** The sound of a ring: the house's gong, the iPhone's own, or none. */
export const PUSH_SOUNDS = ['gong', 'standard', 'off'] as const;
export type PushSound = (typeof PUSH_SOUNDS)[number];

/** What this person wants to be told, on all their devices. Smoke, gas, water and alarm have no switch. */
export interface PushPrefs {
  ring: boolean;
  ringPicture: boolean;
  ringSound: PushSound;
  /** quick replies of the doorbell that do not stand in the notification */
  ringRepliesOff: string[];
  rain: boolean;
  waste: boolean;
  person: boolean;
  faults: boolean;
  /** cards on the Lock Screen while the oven heats up or the garage stands open */
  live: boolean;
}

export const PUSH_DEFAULTS: PushPrefs = {
  ring: true, ringPicture: true, ringSound: 'gong', ringRepliesOff: [], rain: true, waste: true, person: false, faults: true, live: true,
};

const DEVICE_STATES = ['active', 'denied', 'unasked', 'lost'] as const;
/** `lost`: Apple does not know the device any more, or has not given it an address yet. */
export type PushDeviceState = (typeof DEVICE_STATES)[number];

export interface PushDevice {
  id: string;
  name: string;
  pad: boolean;
  /** whose it is */
  user: string;
  state: PushDeviceState;
  seenAt: number;
}

/** A message from somebody in the house, sent by the house assistant. */
export interface PushMessage {
  /** the same as the notification's */
  id: string;
  /** who wrote */
  from: string;
  text: string;
  /** ms since 1970 */
  at: number;
  read: boolean;
}

/** The person's own page: what they chose, their devices and their messages. */
export interface PushMine {
  prefs: PushPrefs;
  devices: PushDevice[];
  /** newest first */
  messages: PushMessage[];
}

/** The admins' page. */
export interface PushOverview {
  homeConnected: boolean;
  /** Apple's key lies on the server; without it nothing can be sent */
  hasKey: boolean;
  /** the newest thing sent (ms since 1970) */
  lastAt: number | null;
  /** Apple refused the newest attempt */
  problem: boolean;
  devices: PushDevice[];
}

/** `absent`: this home has no such service; `failed`: it is there but does not work just now. */
export class PushError extends Error {
  constructor(readonly problem: 'absent' | 'failed') {
    super(problem);
  }
}

export interface PushService {
  mine(): Promise<PushMine>;
  /** Changes only what is in `changes`; answers with everything as it is then. */
  save(changes: Partial<PushPrefs>): Promise<PushPrefs>;
  forget(device: string): Promise<void>;
  readMessages(ids: string[]): Promise<void>;
  deleteMessage(id: string): Promise<void>;
  overview(): Promise<PushOverview>;
}

type Json = Record<string, unknown>;
const isObject = (v: unknown): v is Json => typeof v === 'object' && v !== null && !Array.isArray(v);

/** An answer of the service; what is missing keeps its default. */
export function readPrefs(v: unknown): PushPrefs {
  const p = isObject(v) ? v : {};
  const bool = (key: 'ring' | 'ringPicture' | 'rain' | 'waste' | 'person' | 'faults' | 'live') => {
    const b = p[key];
    return typeof b === 'boolean' ? b : PUSH_DEFAULTS[key];
  };
  return {
    ring: bool('ring'),
    ringPicture: bool('ringPicture'),
    ringSound: PUSH_SOUNDS.find((s) => s === p.ringSound) ?? PUSH_DEFAULTS.ringSound,
    ringRepliesOff: Array.isArray(p.ringRepliesOff) ? p.ringRepliesOff.filter((r) => typeof r === 'string') : [],
    rain: bool('rain'),
    waste: bool('waste'),
    person: bool('person'),
    faults: bool('faults'),
    live: bool('live'),
  };
}

function readDevices(v: unknown): PushDevice[] {
  if (!Array.isArray(v)) return [];
  return v.filter(isObject).flatMap((d) => (typeof d.id === 'string' && d.id ? [{
    id: d.id,
    name: typeof d.name === 'string' ? d.name : '',
    pad: d.model === 'ipad',
    user: typeof d.user === 'string' ? d.user : '',
    state: DEVICE_STATES.find((s) => s === d.state) ?? 'lost',
    seenAt: typeof d.seenAt === 'number' ? d.seenAt : 0,
  }] : []));
}

/** An older service has none. */
function readMessages(v: unknown): PushMessage[] {
  if (!Array.isArray(v)) return [];
  return v.filter(isObject).flatMap((m) => (typeof m.id === 'string' && m.id && typeof m.text === 'string' ? [{
    id: m.id,
    from: typeof m.from === 'string' ? m.from : '',
    text: m.text,
    at: typeof m.at === 'number' ? m.at : 0,
    read: m.read === true,
  }] : []));
}

export function readMine(v: Json): PushMine {
  if (!isObject(v.prefs)) throw new PushError('failed');
  return { prefs: readPrefs(v.prefs), devices: readDevices(v.devices), messages: readMessages(v.messages) };
}

export function readOverview(v: Json): PushOverview {
  if (!isObject(v.key)) throw new PushError('failed');
  return {
    homeConnected: !(isObject(v.state) && v.state.home === 'off'),
    hasKey: v.key.production === true || v.key.sandbox === true,
    lastAt: isObject(v.last) && typeof v.last.at === 'number' ? v.last.at : null,
    problem: isObject(v.problem),
    devices: readDevices(v.devices),
  };
}

async function call(method: string, path: string, body?: Json): Promise<Json> {
  const auth = await getLiveConnection()?.restAuth().catch(() => null);
  if (!auth) throw new PushError('failed');
  let res: Response;
  let json: unknown;
  try {
    res = await fetch(BASE + path, {
      method,
      headers: { Authorization: `Bearer ${auth.accessToken}`, ...(body ? { 'Content-Type': 'application/json' } : {}) },
      body: body ? JSON.stringify(body) : null,
      cache: 'no-store',
      credentials: 'omit',
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (res.status === 204) return {};
    json = await res.json().catch(() => undefined);
  } catch {
    throw new PushError('failed');
  }
  if (res.ok && isObject(json)) return json;
  // without the service nginx answers with the app's own page, or that there is nothing; the service says what it misses
  const nothing = res.ok || ((res.status === 404 || res.status === 405) && !(isObject(json) && typeof json.error === 'string'));
  throw new PushError(nothing ? 'absent' : 'failed');
}

const http: PushService = {
  mine: async () => readMine(await call('GET', 'me')),
  save: async (changes) => readPrefs((await call('PUT', 'prefs', { ...changes })).prefs),
  forget: async (id) => void (await call('DELETE', 'device', { id })),
  readMessages: async (read) => void (await call('PUT', 'message', { read })),
  deleteMessage: async (id) => void (await call('DELETE', 'message', { id })),
  overview: async () => readOverview(await call('GET', 'admin')),
};

/** The same as the app's (`DemoPush.swift`), as minutes ago and text; only the newest is unread. */
const DEMO_MESSAGES: Record<'de' | 'en', [number, string][]> = {
  de: [
    [12, 'Hallo Alice,\nder Hausakku meldet seit 11:41 Uhr nichts mehr. Im Protokoll steht „Keine Antwort vom Akku“. Ich habe nichts verstellt. Kannst du bitte nachsehen, wenn du Zeit hast?'],
    [26 * 60, 'Im Bad wird es nicht warm.'],
    [3 * 1440, 'Die Rollläden im Büro sind heute früh nicht hochgefahren.'],
    [9 * 1440, 'Kannst du mir zeigen, wie ich das Licht im Flur länger anlasse?'],
  ],
  en: [
    [12, 'Hi Alice,\nthe house battery has reported nothing since 11:41. The log says “No answer from the battery”. I have not changed anything. Could you have a look when you have time, please?'],
    [26 * 60, 'The bathroom does not get warm.'],
    [3 * 1440, 'The blinds in the office did not go up this morning.'],
    [9 * 1440, 'Could you show me how to keep the hallway light on for longer?'],
  ],
};

/** The demo home's service: keeps the choices while the page is open and has the app's two devices and messages. */
export function demoPush(now = Date.now(), lang = 'en'): PushService {
  let prefs = PUSH_DEFAULTS;
  let devices: PushDevice[] = [
    { id: 'demo-own', name: 'iPhone', pad: false, user: 'Alice', state: 'active', seenAt: now - 5 * 60_000 },
    { id: 'demo-other', name: 'iPhone', pad: false, user: 'Bob', state: 'denied', seenAt: now - 26 * 3_600_000 },
  ];
  let messages: PushMessage[] = DEMO_MESSAGES[lang === 'de' ? 'de' : 'en'].map(([ago, text], i) => (
    { id: `message-demo-${i}`, from: 'Bob', text, at: now - ago * 60_000, read: i > 0 }));
  return {
    mine: async () => ({ prefs, devices: devices.filter((d) => d.user === 'Alice'), messages }),
    save: async (changes) => (prefs = { ...prefs, ...changes }),
    forget: async (id) => void (devices = devices.filter((d) => d.id !== id)),
    readMessages: async (ids) => void (messages = messages.map((m) => (ids.includes(m.id) ? { ...m, read: true } : m))),
    deleteMessage: async (id) => void (messages = messages.filter((m) => m.id !== id)),
    overview: async () => ({ homeConnected: true, hasKey: true, lastAt: now - 48 * 60_000, problem: false, devices }),
  };
}

let demo: PushService | null = null;

/** The service of the home on screen. */
export const pushService = (): PushService => (useConnectionStore.getState().demo ? (demo ??= demoPush(Date.now(), document.documentElement.lang)) : http);
