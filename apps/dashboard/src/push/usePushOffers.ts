/** [fork] What this home can report: only that stands on the page, so nobody waits for a notification that cannot come. */

import { useMemo } from 'react';
import { detectWasteBins } from '@hapulse/core';
import { useDoorbells } from '../doorbell/useDoorbells';
import { useNvrStore } from '../nvr/store';
import { useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useEntityName } from '../lib/entityName';
import { pushDangers, pushHasLive, pushHasRain } from './pushText';
import type { PushDanger } from './pushText';

export interface PushOffers {
  ring: boolean;
  rain: boolean;
  waste: boolean;
  /** the names of the cameras that recognise people; empty: no such row */
  cameras: string[];
  dangers: PushDanger[];
  /** something for the Lock Screen: an oven or a garage door */
  live: boolean;
}

export function usePushOffers(): PushOffers {
  const ring = useDoorbells().length > 0; // it also keeps Sentinel's camera list up to date
  const sentinel = useNvrStore((s) => s.cameras);
  const demo = useConnectionStore((s) => s.demo);
  const count = useEntityStore((s) => Object.keys(s.entities).length);
  const registries = useEntityStore((s) => s.registries);
  const hidden = useSettingsStore((s) => s.customization.hiddenEntities);
  const nameOf = useEntityName();
  return useMemo(() => {
    const map = useEntityStore.getState().entities;
    const all = Object.values(map);
    // the demo home without a Sentinel has Home Assistant's cameras
    const cameras = sentinel.length > 0 || !demo ? sentinel.map((c) => c.name) : all.filter((e) => e.entity_id.startsWith('camera.')).map((e) => nameOf(e));
    return {
      ring,
      rain: pushHasRain(all),
      waste: detectWasteBins(map, { hidden, nowMs: Date.now() }).length > 0,
      cameras,
      dangers: pushDangers(all),
      live: pushHasLive(all, registries),
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- when entities come or go, not with every state
  }, [ring, sentinel, demo, count, registries, hidden, nameOf]);
}
