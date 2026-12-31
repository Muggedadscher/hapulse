// What the service remembers, in one file: devices, everybody's choices, what was already reported. Written atomically
// (temp file, then rename) and only readable by the service's user: device tokens are nobody else's business.

import { chmodSync, mkdirSync, readFileSync, renameSync } from 'node:fs';
import { rename, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Note } from './note.js';
import { emptyLive, type LiveState } from './live.js';
import { sanitizePrefs, type Prefs } from './prefs.js';
import { emptyState, type RulesState } from './rules.js';

export type Permission = 'allowed' | 'quiet' | 'denied' | 'unasked';

export interface Device {
  /** The app's own id for this installation. */
  id: string;
  userId: string;
  userName: string;
  /** Apple's address of the app on this device, hexadecimal. Empty while iOS gives none (not allowed, no push account). */
  token: string;
  env: 'production' | 'sandbox';
  name: string;
  /** `iphone` or `ipad`, for the symbol in the list. */
  model: 'iphone' | 'ipad';
  permission: Permission;
  critical: boolean;
  locale: string;
  /** Where this device reaches HAPulse ("https://haus.example.org"), for the pictures. */
  origin: string;
  seenAt: number;
}

/** Apple's addresses for the Live Activities of one device, and what it has been told. */
export interface LiveDevice {
  /** For starting a card while the app is closed. Empty where iOS gives none (switched off, too old). */
  start: string;
  cards: Record<string, LiveDeviceCard>;
}
export interface LiveDeviceCard {
  /** For changing this card; the app sends it once iOS has shown the card. */
  token: string;
  /** The newest content that got through; 0 = started, nothing known to be shown. */
  rev: number;
  /** The sound "preheated" was made. */
  rang?: boolean;
  /** Ended, or swiped away: nothing more goes there. */
  over?: boolean;
}

/** Words of the family to the one who looks after the house, kept until that person deletes them. */
export interface StoredMessage {
  /** The same as the notification's. */
  id: string;
  /** Home Assistant user id of the one person who may read it. */
  to: string;
  /** Name of the person who wrote. */
  from: string;
  text: string;
  at: number;
  read: boolean;
}

export interface StoreData {
  v: 1;
  devices: Device[];
  prefs: Record<string, Prefs>;
  /** Oldest first. */
  messages: StoredMessage[];
  /** Per user: rain warnings are off until then (epoch ms). */
  rainOffUntil: Record<string, number>;
  rules: RulesState;
  live: LiveState;
  /** By device id. */
  liveDevices: Record<string, LiveDevice>;
  /** The last thing sent, for the admin page. */
  last: { at: number; kind: Note['kind'] } | null;
  /** Why the newest attempt failed (Apple's word for it), for the admin page; null once something got through again. */
  problem: { at: number; reason: string } | null;
}

/** An app that has not been opened for this long gets nothing more: its owner may have left the house for good. */
export const DEVICE_EXPIRES_MS = 90 * 24 * 3_600_000;
export const MAX_DEVICES_PER_USER = 20;
/** Messages kept for one person; the oldest go first. */
export const MAX_MESSAGES = 100;

const empty = (): StoreData => ({ v: 1, devices: [], prefs: {}, messages: [], rainOffUntil: {}, rules: emptyState(), live: emptyLive(), liveDevices: {}, last: null, problem: null });

export class Store {
  readonly data: StoreData;
  readonly #file: string;
  #writing: Promise<void> = Promise.resolve();
  #written = '';

  constructor(dir: string, private readonly log: (line: string) => void = () => {}) {
    mkdirSync(dir, { recursive: true, mode: 0o700 });
    this.#file = join(dir, 'state.json');
    this.data = this.#read();
  }

  #read(): StoreData {
    let raw: string;
    try {
      raw = readFileSync(this.#file, 'utf8');
    } catch (e) {
      if ((e as NodeJS.ErrnoException).code === 'ENOENT') return empty();
      throw e;
    }
    try {
      const d = JSON.parse(raw) as Partial<StoreData>;
      const base = empty();
      return {
        v: 1,
        devices: Array.isArray(d.devices) ? d.devices : [],
        prefs: Object.fromEntries(Object.entries(d.prefs ?? {}).map(([id, p]) => [id, sanitizePrefs(p)])),
        messages: Array.isArray(d.messages) ? d.messages : [],
        rainOffUntil: d.rainOffUntil ?? {},
        rules: { ...base.rules, ...(d.rules ?? {}) },
        live: { ...base.live, ...(d.live ?? {}) },
        liveDevices: d.liveDevices ?? {},
        last: d.last ?? null,
        problem: d.problem ?? null,
      };
    } catch {
      // keep the broken file for a look, start empty: the apps sign in again on their next start
      const aside = `${this.#file}.broken-${Date.now()}`;
      renameSync(this.#file, aside);
      chmodSync(aside, 0o600);
      this.log(`state file unreadable, moved to ${aside}`);
      return empty();
    }
  }

  /** Writes when something changed; calls run one after the other. A failed write is logged, the service goes on. */
  save(): Promise<void> {
    this.#writing = this.#writing.then(async () => {
      const text = JSON.stringify(this.data);
      if (text === this.#written) return;
      try {
        const tmp = `${this.#file}.tmp`;
        await writeFile(tmp, text, { mode: 0o600 });
        await rename(tmp, this.#file);
        this.#written = text;
      } catch (e) {
        this.log(`state not saved: ${(e as Error).message}`);
      }
    });
    return this.#writing;
  }

  prefs(userId: string): Prefs {
    return sanitizePrefs(this.data.prefs[userId]);
  }

  /** A person's own messages, newest first. */
  messages(userId: string): StoredMessage[] {
    return this.data.messages.filter((m) => m.to === userId).reverse();
  }

  /** Only the newest stay. */
  trimMessages(userId: string): void {
    const old = new Set(this.messages(userId).slice(MAX_MESSAGES));
    if (old.size) this.data.messages = this.data.messages.filter((m) => !old.has(m));
  }

  /** Somebody else's message is left alone. */
  removeMessage(userId: string, id: string): void {
    this.data.messages = this.data.messages.filter((m) => m.id !== id || m.to !== userId);
  }

  /** Adds or renews a device. An installation has one owner: whoever signed in last. */
  putDevice(device: Device): void {
    const rest = this.data.devices.filter((d) => d.id !== device.id && (device.token === '' || d.token !== device.token));
    const own = rest.filter((d) => d.userId === device.userId).sort((a, b) => b.seenAt - a.seenAt);
    const tooMany = new Set(own.slice(MAX_DEVICES_PER_USER - 1).map((d) => d.id));
    this.data.devices = [...rest.filter((d) => !tooMany.has(d.id)), device];
    this.#dropLive();
  }

  removeDevice(id: string): void {
    this.data.devices = this.data.devices.filter((d) => d.id !== id);
    this.#dropLive();
  }

  dropExpired(now: number): void {
    this.data.devices = this.data.devices.filter((d) => now - d.seenAt < DEVICE_EXPIRES_MS);
    this.#dropLive();
  }

  /** Addresses of devices that are gone. */
  #dropLive(): void {
    for (const id of Object.keys(this.data.liveDevices)) if (!this.data.devices.some((d) => d.id === id)) delete this.data.liveDevices[id];
  }
}
