/**
 * [fork] Music in the demo home, as in the native app's (`HAPulseKit/HomeAssistant/DemoMusic.swift`): a queue per player and
 * what the player's services change (core's `applyDemoService` knows no queue, no position and no other title).
 */

import { DEMO_MA_LIBRARY, MA_MEDIA_TYPES, MARefusedError, musicPosition } from '@hapulse/core';
import type { HassEntity, HassEntityMap, MAQueueItem, MAQueueSnapshot } from '@hapulse/core';

interface Queue {
  items: MAQueueItem[];
  index: number;
}

const queues = new Map<string, Queue>();
let made = 0;

const attrText = (e: HassEntity | undefined, key: string): string | null => {
  const v = e?.attributes[key];
  return typeof v === 'string' && v !== '' ? v : null;
};
const strings = (v: unknown): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []);

/** One of the library's artists, always the same for the same title. */
function someArtist(title: string): string {
  const names = DEMO_MA_LIBRARY.artist;
  return names[[...title].reduce((sum, c) => sum + c.charCodeAt(0), 0) % names.length]!.name;
}

function entry(name: string, artist: string | null = null, seconds: number | null = null): MAQueueItem {
  made += 1;
  return { id: `demo-${made}`, name, artist: artist ?? someArtist(name), image: null, seconds: seconds ?? 150 + ((name.length * 37) % 160) };
}

/** What plays, two titles before it and the library's titles after it, 14 in all. */
function queueOf(player: HassEntity | undefined): Queue | null {
  if (!player) return null;
  const known = queues.get(player.entity_id);
  if (known) return known;
  const title = attrText(player, 'media_title');
  if (!title) return null;
  const tracks = DEMO_MA_LIBRARY.track;
  const rest = Array.from({ length: 13 }, (_, i) => tracks[(title.length + i) % tracks.length]!.name);
  const length = player.attributes['media_duration'];
  const queue = {
    items: [
      ...rest.slice(-2).map((n) => entry(n)),
      entry(title, attrText(player, 'media_artist'), typeof length === 'number' ? length : null),
      ...rest.slice(0, 11).map((n) => entry(n)),
    ],
    index: 2,
  };
  queues.set(player.entity_id, queue);
  return queue;
}

export function demoMusicQueue(player: HassEntity | undefined, limit = 0, offset = 0): MAQueueSnapshot | null {
  const q = queueOf(player);
  if (!player || !q || q.items.length === 0) return null;
  const repeat = player.attributes['repeat'];
  return {
    queueId: player.entity_id,
    items: q.items.length,
    shuffle: player.attributes['shuffle'] === true,
    repeat: repeat === 'all' || repeat === 'one' ? repeat : 'off',
    position: q.index + 1,
    current: q.items[q.index] ?? null,
    next: q.items[q.index + 1] ?? null,
    titles: limit > 0 ? q.items.slice(offset, offset + limit) : null,
  };
}

/** As a real player it holds the next title while it plays. */
const lockedPlace = (player: HassEntity, q: Queue) => Math.min(q.index + (player.state === 'playing' ? 1 : 0), q.items.length - 1);

export function demoFirstEditable(player: HassEntity | undefined): number | null {
  const q = queueOf(player);
  return player && q ? lockedPlace(player, q) + 1 : null;
}

/** Moves a title of the demo's queue by `by` places, or removes it (`by` null). */
export function demoChangeQueue(player: HassEntity | undefined, itemId: string, by: number | null): void {
  const q = queueOf(player);
  const from = q?.items.findIndex((i) => i.id === itemId) ?? -1;
  if (!player || !q || from <= lockedPlace(player, q)) throw new MARefusedError(MARefusedError.NOT_EDITABLE, 'demo');
  const [item] = q.items.splice(from, 1);
  if (by !== null) q.items.splice(from + by, 0, item!);
}

const SHOWN = ['media_title', 'media_artist', 'media_album_name', 'entity_picture', 'media_duration', 'media_position', 'media_position_updated_at'];

/** What a call changes in the demo's players; null: core's demo does that. */
export function applyDemoMusic(
  entities: HassEntityMap, domain: string, service: string, data: Record<string, unknown>, target: { entity_id?: string | string[] },
): HassEntityMap | null {
  if (domain !== 'media_player' && domain !== 'music_assistant') return null;
  const now = new Date().toISOString();
  const out: HassEntityMap = { ...entities };
  let handled = false;
  const change = (id: string, attributes: Record<string, unknown>, state?: string) => {
    const e = out[id];
    if (!e) return;
    const changed = state !== undefined && state !== e.state;
    out[id] = { ...e, state: state ?? e.state, attributes: { ...e.attributes, ...attributes }, last_updated: now, last_changed: changed ? now : e.last_changed };
    handled = true;
  };
  const at = (seconds: unknown) => ({ media_position: seconds, media_position_updated_at: now });
  /** keeps the time played so far when the state changes */
  const held = (e: HassEntity) => (e.attributes['media_duration'] == null ? {} : at(musicPosition(e, Date.now())));
  const shows = (item: MAQueueItem) =>
    ({ media_title: item.name, media_artist: item.artist, media_album_name: null, entity_picture: null, media_duration: item.seconds, ...at(0) });

  for (const id of [target.entity_id ?? []].flat()) {
    const player = out[id];
    if (!player) continue;
    switch (service) {
      case 'media_play': case 'media_pause': case 'media_play_pause': {
        const play = service === 'media_play' || (service === 'media_play_pause' && player.state !== 'playing');
        change(id, held(player), play ? 'playing' : 'paused');
        break;
      }
      case 'media_next_track': case 'media_previous_track': {
        const q = queueOf(player);
        if (!q || q.items.length === 0) break;
        q.index = Math.min(Math.max(q.index + (service === 'media_next_track' ? 1 : -1), 0), q.items.length - 1);
        change(id, shows(q.items[q.index]!));
        break;
      }
      case 'media_seek': change(id, at(data['seek_position'])); break;
      case 'shuffle_set': change(id, { shuffle: data['shuffle'] }); break;
      case 'repeat_set': change(id, { repeat: data['repeat'] }); break;
      case 'select_source': change(id, { source: data['source'] }); break;
      case 'join': {
        const old = strings(player.attributes['group_members']);
        const group = [...new Set([...(old.length > 0 ? old : [id]), ...strings(data['group_members'])])];
        for (const g of group) change(g, { group_members: group });
        break;
      }
      case 'play_media': {
        const found = MA_MEDIA_TYPES.flatMap((kind) => DEMO_MA_LIBRARY[kind]).find((i) => i.uri === data['media_id']);
        if (!found) break;
        const item = entry(found.name, found.media_type === 'artist' ? found.name : null);
        const q = queueOf(player);
        const how = data['enqueue'];
        if (q && q.items.length > 0 && (how === 'next' || how === 'add')) {
          q.items.splice(how === 'next' ? q.index + 1 : q.items.length, 0, item);
          handled = true;
          break;
        }
        if (q && q.items.length > 0 && how !== 'replace') {
          q.index += 1;
          q.items.splice(q.index, 0, item);
        } else {
          queues.set(id, { items: [item], index: 0 });
        }
        change(id, shows(item), 'playing');
        break;
      }
      case 'transfer_queue': {
        const from = typeof data['source_player'] === 'string' ? out[data['source_player']] : undefined;
        const q = queueOf(from);
        if (!from || !q || from.entity_id === id) break;
        const moved = { ...from.attributes, ...held(from) } as Record<string, unknown>;
        change(id, { ...Object.fromEntries(SHOWN.map((k) => [k, moved[k] ?? null])), ...at(moved['media_position'] ?? 0) }, data['auto_play'] === true ? 'playing' : 'paused');
        change(from.entity_id, Object.fromEntries(SHOWN.map((k) => [k, null])), 'idle');
        queues.set(id, q);
        queues.set(from.entity_id, { items: [], index: 0 });
        break;
      }
    }
  }
  return handled ? out : null;
}
