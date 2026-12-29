/**
 * entityStore — live HA entity map, registries, and computed rooms.
 */

import { create } from 'zustand';
import { buildRooms } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Registries, Room } from '@hapulse/core';

interface EntityState {
  entities: HassEntityMap;
  /** how many there are: so a component that waits for entities to come or go need not count them on every change */
  entityCount: number;
  /** the entities per domain; a list is a new one only when something in that domain changed */
  byDomain: Readonly<Record<string, readonly HassEntity[]>>;
  /** what the last update changed: `ids` since the map `from` (`null` = some came or went, look at all of them) */
  change: { from: HassEntityMap; ids: readonly string[] | null };
  registries: Registries | null;
  rooms: Room[];
}

interface EntityActions {
  setEntities: (entities: HassEntityMap) => void;
  setRegistries: (registries: Registries) => void;
  reset: () => void;
}

const domainOf = (id: string): string => id.slice(0, id.indexOf('.'));

// [fork] unused EMPTY_REGISTRIES removed (lint)
const initialState: EntityState = {
  entities: {},
  entityCount: 0,
  byDomain: {},
  change: { from: {}, ids: null },
  registries: null,
  rooms: [],
};

export const useEntityStore = create<EntityState & EntityActions>()((set, get) => ({
  ...initialState,

  setEntities(entities) {
    const { registries, entities: prevEntities } = get();

    // One pass over the ids: what changed, and did one come or go (only then the rooms are worked out anew).
    const { byDomain: before, entityCount: prevCount } = get();
    const ids: string[] = [];
    let count = 0, membershipChanged = false;
    for (const id in entities) {
      count++;
      const old = prevEntities[id];
      if (old === entities[id]) continue;
      ids.push(id);
      if (!old) membershipChanged = true;
    }
    membershipChanged ||= count !== prevCount;

    let byDomain: Record<string, readonly HassEntity[]>;
    if (membershipChanged) {
      const lists: Record<string, HassEntity[]> = {};
      for (const id in entities) (lists[domainOf(id)] ??= []).push(entities[id]!);
      byDomain = lists;
    } else {
      byDomain = { ...before };
      for (const domain of new Set(ids.map(domainOf))) byDomain[domain] = before[domain]!.map((e) => entities[e.entity_id]!);
    }

    const next = { entities, byDomain, entityCount: count, change: { from: prevEntities, ids: membershipChanged ? null : ids } };
    if (membershipChanged && registries) set({ ...next, rooms: buildRooms(registries, entities) });
    else set(next);
  },

  setRegistries(registries) {
    const { entities } = get();
    const rooms = buildRooms(registries, entities);
    set({ registries, rooms });
  },

  reset() {
    set({ ...initialState });
  },
}));
