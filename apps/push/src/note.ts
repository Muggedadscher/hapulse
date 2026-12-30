// One notification, before it is turned into words and sent: what happened, how loud, and what the app shows with it.

import type { Text } from './text.js';

export const NOTE_KINDS = ['ring', 'smoke', 'gas', 'leak', 'alarm', 'rain', 'waste', 'person', 'fault', 'camera', 'message', 'test'] as const;
export type NoteKind = (typeof NOTE_KINDS)[number];

/** Rauch, Gas, Wasser und Alarm: nobody can switch these off. */
export const DANGER_KINDS: ReadonlySet<NoteKind> = new Set<NoteKind>(['smoke', 'gas', 'leak', 'alarm']);

/** Apple's interruption levels. `critical` needs Apple's permission; without it the note goes out time-sensitive. */
export type NoteLevel = 'passive' | 'active' | 'time-sensitive' | 'critical';

/** Which picture belongs to the note. The device loads it from this service, it never travels through Apple. */
export type NotePicture =
  | { type: 'snapshot'; cameraId: string; live: boolean }
  | { type: 'event'; cameraId: string; ts: number };

/** What the app needs to draw the large view and to know where a tap leads. Language-neutral. */
export interface NoteData {
  /** When it happened (epoch ms). */
  at: number;
  entityId?: string;
  areaId?: string;
  room?: string;
  cameraId?: string;
  lockEntity?: string;
  replyEntity?: string;
  replies?: string[];
  /** Leak: rooms whose sensors are dry. */
  dry?: string[];
  /** Rain: first hour and the hourly amounts from there (mm), and the open windows. */
  rainFrom?: number;
  rain?: number[];
  windows?: string[];
  /** The note is over or taken care of: the app hides its buttons. */
  done?: boolean;
}

export interface Note {
  /** Same id = the same notification: a later note with it replaces the earlier one on every device (≤ 64 bytes). */
  id: string;
  kind: NoteKind;
  level: NoteLevel;
  title: Text;
  body: Text;
  data: NoteData;
  picture?: NotePicture;
  /** How long Apple may keep trying to deliver it. */
  ttlSec: number;
}

/** Danger keeps waking people even if the phone was off for a while; a ring is worthless after two minutes; a
 *  message of the family can wait a day for a phone that is off. */
export const TTL = { ring: 120, danger: 24 * 3600, day: 6 * 3600, message: 24 * 3600 } as const;
