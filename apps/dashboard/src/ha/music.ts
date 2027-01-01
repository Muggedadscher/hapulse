/**
 * [fork] What the music page asks Music Assistant and sends to the speakers. Playing, moving and the volume are service
 * calls of Home Assistant; it also lists the library and the queue (its titles since 2026.12). Moving and removing titles
 * of the queue needs the optional direct line to Music Assistant (core maClient.ts).
 */

import {
  MA_MEDIA_TYPES, MARefusedError, MusicAssistantClient, demoLibraryPage, parseMALibraryPage, parseMAQueue,
  parseMASearchResults, speakerCallRows,
} from '@hapulse/core';
import type {
  MAMediaItem, MAMediaType, MAQueueArtwork, MAQueueItem, MAQueueSnapshot, SpeakerCall,
} from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useToastStore } from '../stores/toastStore';
import { callService } from './service';
import { demoHeld } from './demoEnergy';
import { demoChangeQueue, demoFirstEditable, demoMusicQueue } from './demoMusic';

const DOMAIN = 'music_assistant';
const isDemo = () => useConnectionStore.getState().demo;
const demoPlayer = (id: string) => useEntityStore.getState().entities[id];

async function ask(service: string, data: Record<string, unknown>, entityId?: string): Promise<unknown> {
  const conn = getLiveConnection();
  if (!conn) throw new Error('No connection to Home Assistant');
  return conn.callServiceWithResponse(DOMAIN, service, data, entityId ? { entity_id: entityId } : undefined);
}

// ---- speakers ----

/** The latest change of volume or mute per player: what an older one still had to send is dropped. */
const latest = new Map<string, number>();
const isSound = (c: SpeakerCall) => c.service === 'volume_set' || c.service === 'volume_mute';

export const sendSpeakerCall = (c: SpeakerCall): Promise<void> => callService(c.domain, c.service, c.data, { entity_id: c.entityId });

/**
 * One tap, one or more calls: every player for itself, its calls one after the other up to the first that fails (that
 * shows its notice).
 */
export function sendSpeakerCalls(calls: readonly SpeakerCall[]): void {
  for (const row of speakerCallRows(calls)) {
    const id = row[0]!.entityId;
    const sound = isSound(row[0]!);
    const turn = (latest.get(id) ?? 0) + 1;
    if (sound) latest.set(id, turn);
    void (async () => {
      for (const c of row) {
        if (sound && latest.get(id) !== turn) return;
        await sendSpeakerCall(c);
      }
    })().catch(() => undefined); // callService has shown the notice
  }
}

// ---- library ----

export interface LibraryQuery {
  offset?: number;
  limit: number;
  favorite: boolean;
}

/** Entries of one kind; null when they cannot be read. */
export async function readLibrary(configEntryId: string, kind: MAMediaType, query: LibraryQuery): Promise<MAMediaItem[] | null> {
  const { offset = 0, limit, favorite } = query;
  if (isDemo()) {
    await demoHeld();
    return demoLibraryPage(kind, { offset, limit, favorite }).items;
  }
  try {
    const data = { config_entry_id: configEntryId, media_type: kind, limit, offset, ...(favorite ? { favorite } : {}) };
    return parseMALibraryPage(await ask('get_library', data), kind).items;
  } catch (err) {
    console.warn('[HAPulse] music assistant: get_library failed:', err);
    return null;
  }
}

export type MusicFinds = Record<MAMediaType, MAMediaItem[]>;

/** Searches everywhere Music Assistant can, all kinds at once (`limit` counts per kind); null when it fails. */
export async function searchMusic(configEntryId: string, name: string, limit = 40): Promise<MusicFinds | null> {
  const perKind = (of: (kind: MAMediaType) => MAMediaItem[]) => Object.fromEntries(MA_MEDIA_TYPES.map((k) => [k, of(k)])) as MusicFinds;
  if (isDemo()) return perKind((k) => demoLibraryPage(k, { search: name, limit }).items);
  try {
    const answer = await ask('search', { config_entry_id: configEntryId, name, media_type: [...MA_MEDIA_TYPES], limit });
    return perKind((k) => parseMASearchResults(answer, k));
  } catch (err) {
    console.warn('[HAPulse] music assistant: search failed:', err);
    return null;
  }
}

// ---- queue ----

const codeOf = (err: unknown): unknown => (typeof err === 'object' && err !== null ? (err as { code?: unknown }).code : undefined);

/**
 * The queue of a Music Assistant player, null when it has none. With `titles` also that many titles from `offset` (counted
 * from 0); Home Assistant before 2026.12 refuses that field and is asked again without it.
 */
async function readQueue(playerId: string, titles = 0, offset = 0): Promise<MAQueueSnapshot | null> {
  if (isDemo()) {
    await demoHeld();
    return demoMusicQueue(demoPlayer(playerId), titles, offset);
  }
  try {
    return parseMAQueue(await ask('get_queue', titles > 0 ? { limit: titles, offset } : {}, playerId), playerId);
  } catch (err) {
    if (titles > 0 && codeOf(err) === 'invalid_format') return readQueue(playerId);
    if (codeOf(err) === 'home_assistant_error') return null; // "no active queue"
    throw err;
  }
}

/**
 * The queue with up to `count` titles after the one that plays. Where that one stands is known only from the first
 * answer, so this asks twice. An older Home Assistant gives at least the next title.
 */
export async function readUpNext(playerId: string, count: number): Promise<{ queue: MAQueueSnapshot; titles: MAQueueItem[] } | null> {
  const queue = await readQueue(playerId);
  if (!queue) return null;
  const at = queue.position ?? 0;
  if (count <= 0 || queue.items <= at) return { queue, titles: [] };
  const more = await readQueue(playerId, count, at);
  return { queue, titles: more?.titles ?? (queue.next ? [queue.next] : []) };
}

/** `count` titles of the queue from `offset`; null: nobody lists them. */
export async function readQueueTitles(playerId: string, queueId: string | null, count: number, offset: number): Promise<MAQueueItem[] | null> {
  try {
    const titles = (await readQueue(playerId, count, offset))?.titles;
    if (titles) return titles;
  } catch (err) {
    console.warn('[HAPulse] music assistant: get_queue failed:', err);
  }
  const client = directClient();
  if (!client || !queueId) return null;
  try {
    const rows = await client.queueItems(queueId, count, offset);
    return rows.map((r) => ({ id: r.queueItemId, name: r.name, artist: r.artist, image: r.image, seconds: r.durationSeconds }));
  } catch (err) {
    console.warn('[HAPulse] music assistant: queue items failed:', err);
    return null;
  }
}

// ---- the direct line ----

let line: { client: MusicAssistantClient; key: string } | null = null;

/** The queue can be changed: address and token are there (the demo needs none). */
export function hasDirectMA(): boolean {
  const { maServerUrl, maToken } = useSettingsStore.getState().customization;
  return isDemo() || Boolean(maServerUrl && maToken);
}

function directClient(): MusicAssistantClient | null {
  const { maServerUrl, maToken } = useSettingsStore.getState().customization;
  if (isDemo() || !maServerUrl || !maToken) return null;
  const key = `${maServerUrl}\u0000${maToken}`;
  if (line?.key !== key) {
    line?.client.close();
    line = { client: new MusicAssistantClient(maServerUrl, maToken), key };
  }
  return line.client;
}

/** The first place, counted from 0, whose title can be moved or removed; null: none, `failed` when the line is set up but does not answer. */
export async function readFirstEditable(queueId: string): Promise<{ first: number | null; failed: boolean }> {
  if (isDemo()) return { first: demoFirstEditable(demoPlayer(queueId)), failed: false };
  const client = directClient();
  if (!client) return { first: null, failed: false };
  try {
    return { first: await client.firstEditable(queueId), failed: false };
  } catch (err) {
    console.warn('[HAPulse] music assistant: no answer on the direct line:', err);
    return { first: null, failed: true };
  }
}

/** Moves a title of the queue `by` places, or removes it (`by` null). A failure shows its notice; read the queue again either way. */
export async function changeQueue(queueId: string, itemId: string, by: number | null): Promise<void> {
  try {
    const client = directClient();
    if (isDemo()) demoChangeQueue(demoPlayer(queueId), itemId, by);
    else if (!client) throw new Error('no direct line');
    else if (by === null) await client.deleteItem(queueId, itemId);
    else await client.moveItem(queueId, itemId, by);
  } catch (err) {
    console.warn('[HAPulse] music assistant: the queue was not changed:', err);
    const locked = err instanceof MARefusedError && err.code === MARefusedError.NOT_EDITABLE;
    useToastStore.getState().push(locked ? 'glas.music.queue.locked' : 'glas.music.queue.notChanged');
  }
}

/** Covers of every active queue, for players whose own picture cannot be loaded (lib/maArtwork.ts). */
export async function getMAQueuesArtwork(): Promise<MAQueueArtwork[] | null> {
  if (isDemo()) return [];
  try {
    return (await directClient()?.queuesArtwork()) ?? null;
  } catch (err) {
    console.warn('[HAPulse] music assistant: queues artwork failed:', err);
    return null;
  }
}
