/**
 * React hooks for HA data access.
 * All hooks are selector-based — no component subscribes to the whole entity map.
 */

import { useCallback, useMemo } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { useEntityStore } from '../stores/entityStore';
import { useConnectionStore } from '../stores/connectionStore';
import { findMusicAssistant, sceneMembers } from '@hapulse/core';
import type { HassEntity, Room, MusicAssistantInfo } from '@hapulse/core';
import type { StoreStatus } from '../stores/connectionStore';

/**
 * Get a single entity by ID.
 * Returns undefined if the entity is not found.
 */
export function useEntity(id: string): HassEntity | undefined {
  return useEntityStore((s) => s.entities[id]);
}

/**
 * Get multiple entities by ID.
 * Returns a stable array reference when values haven't changed.
 */
export function useEntities(ids: string[]): (HassEntity | undefined)[] {
  return useEntityStore(
    useShallow((s) => ids.map((id) => s.entities[id]))
  );
}

/**
 * Get all computed rooms.
 */
export function useRooms(): Room[] {
  return useEntityStore((s) => s.rooms);
}

/**
 * Get the current connection status and demo flag.
 */
export function useConnectionStatus(): { status: StoreStatus; demo: boolean; error?: string | undefined } {
  return useConnectionStore(
    useShallow((s) => ({ status: s.status, demo: s.demo, error: s.error }))
  );
}

/**
 * Get all entities whose IDs match a domain prefix.
 */
export function useEntitiesByDomain(domain: string): HassEntity[] {
  return useEntityStore(
    useShallow((s) => {
      const result: HassEntity[] = [];
      for (const [id, entity] of Object.entries(s.entities)) {
        if (id.startsWith(domain + '.')) {
          result.push(entity);
        }
      }
      return result;
    })
  );
}

/**
 * Get a room by area ID.
 */
export function useRoom(areaId: string): Room | undefined {
  return useEntityStore(
    useShallow((s) => s.rooms.find((r) => r.id === areaId))
  );
}

// ---------------------------------------------------------------------------
// Phase 3 additions — append-only
// ---------------------------------------------------------------------------

import { useSettingsStore } from '../stores/settingsStore';
import type { CustomizationSettings } from '../stores/settingsStore';

/**
 * Get the customization settings from settingsStore.
 */
export function useCustomization(): CustomizationSettings {
  return useSettingsStore(
    useShallow((s) => s.customization)
  );
}

/**
 * Get the active weather.* entity.
 *
 * Respects the user's chosen `customization.weatherEntity` when it's set and the
 * entity still exists; otherwise falls back to the first weather.* entity. Used
 * by both the header glance and the weather modal so they stay in sync.
 */
export function useWeatherEntity(): HassEntity | undefined {
  const preferred = useSettingsStore((s) => s.customization.weatherEntity);
  return useEntityStore(
    useShallow((s) => {
      if (preferred && s.entities[preferred]) return s.entities[preferred];
      // [fork] the first by id, as in the app: the order Home Assistant sends them in may change
      const first = (s.byDomain['weather'] ?? []).map((e) => e.entity_id).sort()[0];
      return first ? s.entities[first] : undefined;
    })
  );
}

/**
 * Get all weather.* entities (for the weather-entity picker), sorted by name.
 */
export function useWeatherEntities(): HassEntity[] {
  return useEntityStore(
    useShallow((s) => {
      return [...(s.byDomain['weather'] ?? [])].sort((a, b) => {
        const an = (a.attributes.friendly_name as string | undefined) ?? a.entity_id;
        const bn = (b.attributes.friendly_name as string | undefined) ?? b.entity_id;
        return an.localeCompare(bn);
      });
    })
  );
}

/**
 * Get the sun.sun entity, or undefined.
 */
export function useSunEntity(): HassEntity | undefined {
  return useEntityStore((s) => s.entities['sun.sun']);
}

/**
 * Get the full entity map (use sparingly — causes re-renders on every tick).
 * Prefer useEntity / useEntities for component-level reads.
 */
export function useEntityMap(): Record<string, HassEntity> {
  return useEntityStore((s) => s.entities);
}

/** Domains the overview, its chips and its hints look at. Sensors: see `matters`. */
const OVERVIEW_DOMAINS = new Set([
  'light', 'switch', 'fan', 'media_player', 'person', 'binary_sensor', 'alarm_control_panel', 'cover', 'lock', 'climate',
  'humidifier', 'vacuum', 'scene', 'zone', 'input_boolean', 'weather', 'camera',
]);
const OVERVIEW_SENSORS = new Set(['temperature', 'humidity']);

/**
 * The entity map, but a new one only when something changed that `matters` (called with the entity before and now) or
 * entities came or went. Entities that do not matter may be out of date in it. `matters` must keep its identity.
 */
export function useEntitiesWhen(matters: (now: HassEntity, before: HassEntity) => boolean): Record<string, HassEntity> {
  const select = useMemo(() => {
    let seen: Record<string, HassEntity> | null = null;
    let kept: Record<string, HassEntity> = {};
    return (s: { entities: Record<string, HassEntity>; change: { from: Record<string, HassEntity>; ids: readonly string[] | null } }) => {
      const next = s.entities;
      if (next === seen) return kept;
      const from = seen;
      seen = next;
      // missed an update (or the first time): take the map as it is
      if (!from || s.change.from !== from || !s.change.ids) return (kept = next);
      if (s.change.ids.some((id) => matters(next[id]!, from[id]!))) kept = next;
      return kept;
    };
  }, [matters]);
  return useEntityStore(select);
}

/** Whether a change of this entity can change anything on the overview (`extra`: ids that matter whatever they are). */
export function showsOnOverview(now: HassEntity, before: HassEntity, extra: ReadonlySet<string>): boolean {
  const id = now.entity_id, domain = id.slice(0, id.indexOf('.'));
  if (OVERVIEW_DOMAINS.has(domain) || extra.has(id)) return true;
  return domain === 'sensor' && [now.attributes, before.attributes].some((a) =>
    OVERVIEW_SENSORS.has(a.device_class as string) || 'upcoming' in a || 'types' in a);
}

/**
 * The entity map for the overview. A real home reports all the time (Heimbach: 1620 entities, nearly all of it sensors
 * and device trackers), and the overview worked everything out anew each time. `extra`: see `useOverviewExtra`.
 */
export function useOverviewEntities(extra: ReadonlySet<string>): Record<string, HassEntity> {
  return useEntitiesWhen(useCallback((now: HassEntity, before: HassEntity) => showsOnOverview(now, before, extra), [extra]));
}

// ---------------------------------------------------------------------------
// Phase v0.2 additions — current user awareness
// ---------------------------------------------------------------------------

/** Result of useCurrentUserAvatar. */
export interface CurrentUserAvatarInfo {
  name: string;
  pictureUrl: string | null;
  initial: string;
}

/**
 * Resolve the current user's avatar info for the UserAvatar component.
 *
 * - Finds the `person.*` entity whose `attributes.user_id` matches `currentUser.id`
 * - `pictureUrl`: entity_picture resolved against the connection URL, or null
 *   (demo persons have null entity_picture, so this will be null in demo)
 * - `initial`: first letter of currentUser.name, fallback person friendly_name,
 *   fallback '?'
 *
 * Returns null when no currentUser is set.
 */
export function useCurrentUserAvatar(): CurrentUserAvatarInfo | null {
  const currentUser = useConnectionStore((s) => s.currentUser);
  const url = useConnectionStore((s) => s.url);

  const personPicture = useEntityStore(
    useShallow((s) => {
      if (!currentUser) return null;
      for (const entity of s.byDomain['person'] ?? []) {
        const id = entity.entity_id;
        if (entity.attributes.user_id === currentUser.id) {
          const pic = entity.attributes.entity_picture ?? null;
          const friendlyName = (entity.attributes.friendly_name ?? id.split('.')[1]) as string;
          return { pic, friendlyName };
        }
      }
      return null;
    })
  );

  if (!currentUser) return null;

  const name = currentUser.name || personPicture?.friendlyName || '?';
  const initial = (name[0] ?? '?').toUpperCase();

  let pictureUrl: string | null = null;
  if (personPicture?.pic) {
    // Resolve relative paths against HA URL; absolute URLs pass through
    const pic = personPicture.pic;
    if (pic.startsWith('http://') || pic.startsWith('https://')) {
      pictureUrl = pic;
    } else if (url) {
      pictureUrl = `${url}${pic}`;
    } else {
      pictureUrl = pic;
    }
  }

  return { name, pictureUrl, initial };
}

/**
 * Whether the current user may edit pages (enter edit mode).
 *
 * Only Home Assistant admins can edit. Demo mode uses a synthetic admin user,
 * so demo always returns true. Returns false while the user is still unknown
 * (e.g. before auth/current_user resolves) — a safe default that hides editing.
 */
export function useCanEdit(): boolean {
  const currentUser = useConnectionStore((s) => s.currentUser);
  return currentUser?.is_admin === true;
}

/**
 * Music Assistant presence (issue #2). Detected from the entity registry
 * (platform === 'music_assistant'); demo mode reports a synthetic install so
 * the public demo can showcase the library browser. Null → no MA, and the
 * Music page keeps its regular layout.
 */
export function useMusicAssistant(): MusicAssistantInfo | null {
  const demo = useConnectionStore((s) => s.demo);
  const registries = useEntityStore((s) => s.registries);
  return useMemo(() => {
    if (demo) {
      const players = Object.keys(useEntityStore.getState().entities)
        .filter((id) => id.startsWith('media_player.'))
        .sort();
      return players.length > 0 ? { configEntryId: 'demo', playerIds: players } : null;
    }
    return findMusicAssistant(registries);
  }, [demo, registries]);
}

/** What the overview follows besides its domains: the favourites, what the favourite scenes set ("Aktiv" goes when a
 *  member moves, whatever kind it is) and the rooms' chosen temperature sensors. */
export function useOverviewExtra(): ReadonlySet<string> {
  const favorites = useSettingsStore(useShallow((s) => s.customization.favorites));
  const sources = useSettingsStore((s) => s.customization.roomTemperatureSource);
  const members = useEntityStore(useShallow((s) => favorites.flatMap((id) => {
    const scene = id.startsWith('scene.') ? s.entities[id] : undefined;
    return scene ? sceneMembers(scene) : [];
  })));
  return useMemo(
    () => new Set([...favorites, ...members, ...Object.values(sources ?? {}).filter((x): x is string => typeof x === 'string')]),
    [favorites, members, sources],
  );
}
