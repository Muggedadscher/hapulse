/**
 * [fork] The overview's rules, as in the native app (HAPulseKit `HomeName`, the app's `ShellDevice`): the home's name as
 * the title, the favourites and the devices of each room as tiles. DOM-free; the words come from the caller.
 */

import { domainOf, isFavoriteRelevant } from './domain.js';
import { lightPercent } from './roomGlance.js';
import { stripRoomName } from './roomSections.js';
import type { HassEntity, HassEntityMap, Registries, Room } from './types.js';

/** The home's name in Home Assistant (its general settings; `zone.home` carries it), else the app's. */
export function homeName(entities: HassEntityMap, appName?: string | null): string {
  const name = entities['zone.home']?.attributes['friendly_name'];
  return (typeof name === 'string' && name.trim()) || appName || 'HAPulse';
}

/** The kinds of device a room's section lists. */
const ROOM_DOMAINS: readonly string[] = ['light', 'switch', 'fan', 'media_player'];
/** A favourite can also be a vacuum. */
const FAVORITE_DOMAINS: readonly string[] = [...ROOM_DOMAINS, 'vacuum'];

/** The colour of a device that is on; yellow means light. */
export type OverviewTone = 'yellow' | 'green' | 'teal' | 'blue';

export interface OverviewLook {
  /** a Lucide name */
  symbol: string;
  tone: OverviewTone;
  on: boolean;
  /** a light's brightness in percent while it is on */
  level: number | null;
}

/** How a tile shows a device. A player counts as on unless it is off: a tap on an idle one turns it off. */
export function overviewLook(e: HassEntity): OverviewLook {
  const id = e.entity_id;
  const on = domainOf(id) === 'media_player' ? !['off', 'standby', 'unavailable', 'unknown'].includes(e.state) : isFavoriteRelevant(e);
  const level = on ? lightPercent(e) : null;
  switch (domainOf(id)) {
    case 'light':
      return { symbol: /lamp|nightstand|desk/.test(id) ? 'lamp' : 'lightbulb', tone: 'yellow', on, level };
    case 'fan':
      return { symbol: 'fan', tone: 'teal', on, level };
    case 'media_player':
      return { symbol: 'tv', tone: 'blue', on, level };
    case 'vacuum':
      return { symbol: 'refresh-cw', tone: 'green', on, level };
    default:
      return { symbol: 'power', tone: 'green', on, level };
  }
}

/** The favourites that are devices, on or off, in the order they were starred; none that does not answer. */
export function overviewFavorites(entities: HassEntityMap, favorites: readonly string[]): HassEntity[] {
  return favorites.flatMap((id) => {
    const e = entities[id];
    return e && FAVORITE_DOMAINS.includes(domainOf(id)) && e.state !== 'unavailable' ? [e] : [];
  });
}

/** The name with the room's name in front, once, where no heading names the room. */
export function nameWithRoom(name: string, room: string | undefined): string {
  if (!room || stripRoomName(name, room) !== name || name.toLowerCase() === room.toLowerCase()) return name;
  return `${room} ${name}`;
}

export interface OverviewDevices {
  /** entity ids by room id, only rooms that have some */
  byRoom: ReadonlyMap<string, readonly string[]>;
  /** the devices without a room */
  rest: readonly string[];
}

/**
 * Every room's switchable devices, by entity id. Only what a user should see: no hidden or disabled entities, and no
 * configuration or diagnostic ones (a child lock); in a room exactly the room's own (`Room.domains`).
 */
export function overviewDevices(
  entities: HassEntityMap,
  rooms: readonly Room[],
  registries: Registries | null,
  hidden: readonly string[] = [],
): OverviewDevices {
  const hiddenSet = new Set(hidden);
  const roomOf = new Map(rooms.flatMap((r) => ROOM_DOMAINS.flatMap((d) => (r.domains[d] ?? []).map((id) => [id, r.id] as const))));
  const entries = new Map((registries?.entities ?? []).map((e) => [e.entity_id, e]));
  const byRoom = new Map<string, string[]>();
  const rest: string[] = [];
  for (const id of Object.keys(entities).sort()) {
    if (!ROOM_DOMAINS.includes(domainOf(id)) || hiddenSet.has(id)) continue;
    const room = roomOf.get(id);
    if (room !== undefined) {
      const list = byRoom.get(room);
      if (list) list.push(id);
      else byRoom.set(room, [id]);
      continue;
    }
    const entry = entries.get(id);
    if (!entry || (entry.entity_category == null && entry.hidden_by == null && entry.disabled_by == null)) rest.push(id);
  }
  return { byRoom, rest };
}
