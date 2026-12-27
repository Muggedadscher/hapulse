// Pictures for the notifications. A device loads them from here by a random address that nobody can guess and that is
// only valid for a few hours; they stay in memory and never touch the disk or Apple.

import { randomBytes } from 'node:crypto';
import type { Note, NotePicture } from './note.js';

/** Loads a JPEG from Sentinel, or throws. */
export type LoadPicture = (what: NotePicture) => Promise<Buffer>;

export interface TakenPicture {
  jpeg: Buffer;
  /** When it was taken (epoch ms). */
  at: number;
}

export const PICTURE_TTL_MS = 6 * 3_600_000;
export const MAX_PICTURES = 60;
/** The doorbell's picture goes on moving this long after the ring. */
export const LIVE_MS = 2 * 60_000;
/** The app asks every 2 seconds; several devices share one picture. */
const LIVE_CACHE_MS = 1_500;

interface Entry {
  noteId: string;
  what: NotePicture;
  at: number;
  still: Promise<TakenPicture | null>;
  live?: { at: number; picture: Promise<TakenPicture | null> };
}

export class Pictures {
  readonly #entries = new Map<string, Entry>();

  constructor(
    private readonly load: LoadPicture,
    private readonly now: () => number = Date.now,
    private readonly log: (line: string) => void = () => {},
  ) {}

  /** Starts loading at once and returns the address part; the notification does not wait for the picture. */
  add(note: Note): string | null {
    if (!note.picture) return null;
    this.#clean();
    const again = [...this.#entries].find(([, e]) => e.noteId === note.id);
    if (again) {
      const same = JSON.stringify(again[1].what) === JSON.stringify(note.picture);
      if (same) return again[0];
    }
    const id = randomBytes(18).toString('base64url');
    this.#entries.set(id, { noteId: note.id, what: note.picture, at: this.now(), still: this.#take(note.picture, 2) });
    while (this.#entries.size > MAX_PICTURES) this.#entries.delete(this.#entries.keys().next().value!);
    return id;
  }

  /** The picture of the moment, or null when there is none (any more). */
  async still(id: string): Promise<TakenPicture | null> {
    this.#clean();
    return (await this.#entries.get(id)?.still) ?? null;
  }

  /** What the camera sees now; null once the doorbell's two minutes are over. */
  async live(id: string): Promise<TakenPicture | null> {
    const e = this.#entries.get(id);
    if (!e || e.what.type !== 'snapshot' || !e.what.live || this.now() - e.at > LIVE_MS) return null;
    if (!e.live || this.now() - e.live.at >= LIVE_CACHE_MS) e.live = { at: this.now(), picture: this.#take(e.what, 1) };
    return e.live.picture;
  }

  async #take(what: NotePicture, tries: number): Promise<TakenPicture | null> {
    for (let i = 0; i < tries; i++) {
      try {
        const jpeg = await this.load(what);
        return { jpeg, at: what.type === 'event' ? what.ts : this.now() };
      } catch (e) {
        this.log(`picture failed: ${(e as Error).message}`);
      }
    }
    return null;
  }

  #clean(): void {
    for (const [id, e] of this.#entries) if (this.now() - e.at > PICTURE_TTL_MS) this.#entries.delete(id);
  }
}
