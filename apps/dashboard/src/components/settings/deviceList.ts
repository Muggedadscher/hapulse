/**
 * [fork] The entities as the settings list them for an admin, after the native app's `DeviceList`: by room, those
 * without one, and across all rooms the hidden ones and the favourites. Only what Home Assistant gives a state; hidden
 * ones stay in the list. Pure (test/deviceList.test.ts).
 */

import type { CustomizationSettings, HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { plain } from './settingsNav';

/** What one page of the list shows; as text it is the page's address below /settings/devices. */
export type DeviceScope = 'hidden' | 'favorites' | 'none' | `room.${string}`;

export interface DeviceListItem {
  id: string;
  /** the name in HAPulse */
  name: string;
  /** Home Assistant's own name, where the one in HAPulse is another */
  original: string | null;
  hidden: boolean;
  favorite: boolean;
}

export type DeviceListSettings = Pick<CustomizationSettings, 'entityOverrides' | 'hiddenEntities' | 'favorites'>;

/** Home Assistant's name of an entity, its id without one. */
export const originalName = (e: HassEntity): string => (e.attributes.friendly_name as string | undefined) || e.entity_id;

/** The page an address names below "Geräte", null for anything unknown and for a room that is not there. */
export function deviceScopeOf(sub: string, rooms: readonly Room[]): DeviceScope | null {
  if (sub === 'hidden' || sub === 'favorites' || sub === 'none') return sub;
  if (!sub.startsWith('room.')) return null;
  let id = sub.slice(5);
  try {
    id = decodeURIComponent(id);
  } catch {
    return null;
  }
  return rooms.some((r) => r.id === id) ? `room.${id}` : null;
}

export const deviceScopeSub = (scope: DeviceScope): string => encodeURIComponent(scope);

export class DeviceList {
  private readonly hidden: ReadonlySet<string>;
  private readonly favorites: ReadonlySet<string>;
  private readonly roomById = new Map<string, Room>();

  constructor(
    private readonly rooms: readonly Room[],
    private readonly entities: HassEntityMap,
    private readonly settings: DeviceListSettings,
    private readonly locale: string,
  ) {
    this.hidden = new Set(settings.hiddenEntities);
    this.favorites = new Set(settings.favorites);
    for (const room of rooms) for (const id of room.entityIds) if (!this.roomById.has(id)) this.roomById.set(id, room);
  }

  private ids(scope: DeviceScope): string[] {
    const known = (ids: Iterable<string>) => [...ids].filter((id) => this.entities[id]);
    if (scope === 'hidden') return known(this.hidden);
    if (scope === 'favorites') return known(this.favorites);
    if (scope === 'none') return Object.keys(this.entities).filter((id) => !this.roomById.has(id));
    return known(this.rooms.find((r) => r.id === scope.slice(5))?.entityIds ?? []);
  }

  count(scope: DeviceScope): number {
    return this.ids(scope).length;
  }

  /** The entities of a page by name, the hidden ones too (the page puts them below). */
  items(scope: DeviceScope): DeviceListItem[] {
    return this.sorted(this.ids(scope).map((id) => this.item(id)!));
  }

  /** Every entity whose name (here or in Home Assistant) or id holds the words, case and accents aside. */
  search(query: string): DeviceListItem[] {
    const q = plain(query.trim());
    if (!q) return [];
    const holds = (i: DeviceListItem) => plain(i.name).includes(q) || i.id.toLowerCase().includes(q) || (i.original !== null && plain(i.original).includes(q));
    return this.sorted(Object.keys(this.entities).map((id) => this.item(id)!).filter(holds));
  }

  room(id: string): Room | undefined {
    return this.roomById.get(id);
  }

  item(id: string): DeviceListItem | null {
    const e = this.entities[id];
    if (!e) return null;
    const original = originalName(e);
    const own = this.settings.entityOverrides[id]?.name || '';
    return {
      id,
      name: own || original,
      original: !own || own === original ? null : original,
      hidden: this.hidden.has(id),
      favorite: this.favorites.has(id),
    };
  }

  private sorted(items: DeviceListItem[]): DeviceListItem[] {
    const { compare } = new Intl.Collator(this.locale);
    return items.sort((a, b) => compare(a.name, b.name) || (a.id < b.id ? -1 : 1));
  }
}

export interface DeviceEdit {
  name: string;
  favorite: boolean;
  hidden: boolean;
}

/**
 * What the window "Gerät anpassen" writes: only what was changed in it. An empty name, or Home Assistant's own, takes
 * the own one away; anything else stored with the entity stays.
 */
export function deviceEditPatch(settings: DeviceListSettings, before: DeviceListItem, edit: DeviceEdit): Partial<DeviceListSettings> {
  const { id } = before;
  const patch: Partial<DeviceListSettings> = {};
  const typed = edit.name.trim();
  if (typed !== before.name) {
    const { name: _own, ...rest } = settings.entityOverrides[id] ?? {};
    const own = typed === '' || typed === (before.original ?? before.name) ? {} : { name: typed };
    const { [id]: _entry, ...others } = settings.entityOverrides;
    const entry = { ...rest, ...own };
    patch.entityOverrides = Object.keys(entry).length === 0 ? others : { ...others, [id]: entry };
  }
  if (edit.hidden !== before.hidden) patch.hiddenEntities = withId(settings.hiddenEntities, id, edit.hidden);
  if (edit.favorite !== before.favorite) patch.favorites = withId(settings.favorites, id, edit.favorite);
  return patch;
}

/** The list with or without an id; the others keep their order. */
export function withId(ids: readonly string[], id: string, on: boolean): string[] {
  const others = ids.filter((i) => i !== id);
  return on ? (ids.includes(id) ? [...ids] : [...others, id]) : others;
}
