// Sends a note to every device whose owner wants it, and sees to what Apple answers: dead addresses are forgotten,
// lost connections are tried again as long as the note is worth something.

import type { ApnsResult, ApnsSender } from './apns.js';
import { DANGER_KINDS, type Note } from './note.js';
import { buildPayload } from './payload.js';
import type { Pictures } from './pictures.js';
import { wants } from './prefs.js';
import type { Device, Store } from './store.js';

export const PICTURE_PATH = '/push/api/picture/';

export interface PostDeps {
  store: Store;
  apns: ApnsSender;
  pictures: Pictures;
  timeZone: string;
  now?: () => number;
  log?: (line: string) => void;
  /** Waits between two tries (tests make it immediate). */
  wait?: (ms: number) => Promise<void>;
}

const pause = (ms: number) => new Promise<void>((r) => setTimeout(r, ms).unref());

/** The device can show something: iOS allows it and gave the app an address. */
export const reachable = (d: Device): boolean => d.token !== '' && (d.permission === 'allowed' || d.permission === 'quiet');

export class Post {
  /** Per device and notification the newest note: an older one still being tried must not overwrite it. */
  readonly #newest = new Map<string, Note>();
  readonly #now: () => number;
  readonly #log: (line: string) => void;
  readonly #wait: (ms: number) => Promise<void>;

  constructor(private readonly deps: PostDeps) {
    this.#now = deps.now ?? Date.now;
    this.#log = deps.log ?? (() => {});
    this.#wait = deps.wait ?? pause;
  }

  /** Who gets this note. */
  recipients(note: Note): Device[] {
    const { store } = this.deps;
    return store.data.devices.filter((d) => {
      if (!reachable(d) || !wants(store.prefs(d.userId), note.kind)) return false;
      return note.kind !== 'rain' || (store.data.rainOffUntil[d.userId] ?? 0) <= this.#now();
    });
  }

  async send(notes: readonly Note[]): Promise<void> {
    await Promise.all(notes.map((n) => this.#sendTo(n, this.recipients(n))));
  }

  async #sendTo(note: Note, devices: readonly Device[]): Promise<void> {
    const picture = this.deps.pictures.add(note);
    const results = await Promise.all(devices.map((d) => this.deliver(note, d, picture)));
    const sent = results.filter((r) => r.state === 'sent').length;
    // no names, no texts: the journal says what kind of thing went where, not who was at the door
    this.#log(`${note.kind} (${note.level}): ${sent} of ${devices.length} device(s)`);
  }

  /**
   * One note to one device, with its tries. The result of the last one. `tryForMs`: how long to try again while Apple is
   * not reached, where somebody waits for the answer; Apple itself keeps the note for its whole `ttlSec`.
   */
  async deliver(note: Note, device: Device, pictureId: string | null = null, tryForMs = note.ttlSec * 1000): Promise<ApnsResult> {
    const { store, apns, timeZone } = this.deps;
    const url = pictureId && device.origin ? `${device.origin}${PICTURE_PATH}${pictureId}` : null;
    const payload = JSON.stringify(buildPayload(note, device, store.prefs(device.userId), url, timeZone));
    const key = `${device.id}|${note.id}`;
    const until = this.#now() + note.ttlSec * 1000;
    const giveUp = Math.min(until, this.#now() + tryForMs);
    this.#newest.set(key, note);
    let result: ApnsResult;
    let wait = 0;
    let tries = 0;
    for (;;) {
      result = await apns.send({
        env: device.env,
        token: device.token,
        collapseId: note.id,
        priority: note.level === 'passive' ? 5 : 10,
        expiration: Math.floor(until / 1000),
        payload,
      });
      if (result.state !== 'retry') break;
      // each lost try waits longer, up to a minute; a danger is not given up for a day
      wait = Math.max(result.afterMs, Math.min(wait * 2, 60_000));
      if (this.#now() + wait >= giveUp) break;
      if (tries++ === 0) this.#log(`${note.kind}: Apple not reached (${result.reason}), trying again`);
      await this.#wait(wait);
      if (this.#newest.get(key) !== note || !store.data.devices.includes(device)) break;
    }
    if (this.#newest.get(key) === note) this.#newest.delete(key);
    if (result.state === 'sent') {
      store.data.last = { at: this.#now(), kind: note.kind };
      store.data.problem = null;
    } else if (result.state === 'gone') this.#gone(device, result);
    else store.data.problem = { at: this.#now(), reason: result.reason };
    if (result.state !== 'sent') this.#log(`${note.kind} not delivered to one device: ${result.state} ${result.reason}`);
    if (DANGER_KINDS.has(note.kind) && result.state === 'failed') this.#log(`WARNING: a danger could not be reported (${result.reason})`);
    void store.save();
    return result;
  }

  /** The address is dead. If the app has signed in again since Apple noticed, the new address stays. */
  #gone(device: Device, result: Extract<ApnsResult, { state: 'gone' }>): void {
    if (result.since !== undefined && device.seenAt > result.since) return;
    device.token = '';
  }
}
