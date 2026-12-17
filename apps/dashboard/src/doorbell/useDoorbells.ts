/**
 * [fork] The doorbells: found by HAPulse in Home Assistant (core `findDoorbells`: entity, quick reply of the same device,
 * the Sentinel camera with the device's name), minus the ones an admin switched off, plus their door lock (GLOBAL
 * `customization.doorbells`). Their rings of the last days are read once per session from Home Assistant's history
 * (`useDoorbellHistory`) and then kept up to date by the watcher's live rings.
 */

import { useEffect, useMemo } from 'react';
import { DOORBELL_HISTORY_DAYS, doorbellRingsFromHistory, findDoorbells, missedRings, resolveDoorbells } from '@hapulse/core';
import type { DoorbellConfig, FoundDoorbell } from '@hapulse/core';
import { useSettingsStore } from '../stores/settingsStore';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useNvrPolling, useNvrStore } from '../nvr/store';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import type { DoorbellRing } from './doorbellStore';

/** Sentinel's camera list, refreshed every 5 min (shared poller: no extra request while a page polls anyway). */
function useCameraNames(): { id: string; name: string }[] {
  const cfg = useNvrConfig();
  useNvrPolling(nvrUsable(cfg) ? cfg.client : null, 300_000, 'cameras');
  const cameras = useNvrStore((s) => s.cameras);
  const key = cameras.map((c) => `${c.id}=${c.name}`).join('|');
  // eslint-disable-next-line react-hooks/exhaustive-deps
  return useMemo(() => cameras.map((c) => ({ id: c.id, name: c.name })), [key]);
}

/** Every doorbell HAPulse finds, switched off or not (the admin's list). Recomputed when entities come or go. */
export function useFoundDoorbells(): FoundDoorbell[] {
  const count = useEntityStore((s) => Object.keys(s.entities).length);
  const registries = useEntityStore((s) => s.registries);
  const cameras = useCameraNames();
  return useMemo(
    () => findDoorbells(Object.values(useEntityStore.getState().entities), registries, cameras),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [count, registries, cameras],
  );
}

/** The doorbells in use: found and not switched off, with their lock. */
export function useDoorbells(): DoorbellConfig[] {
  const found = useFoundDoorbells();
  const raw = useSettingsStore((s) => s.customization.doorbells);
  return useMemo(() => resolveDoorbells(found, raw), [found, raw]);
}

const loaded = new Set<string>();

/** Load each doorbell's rings of the last DOORBELL_HISTORY_DAYS once (per entity and session). */
export function useDoorbellHistory(doorbells: DoorbellConfig[]): void {
  const status = useConnectionStore((s) => s.status);
  const demo = useConnectionStore((s) => s.demo);
  const setRings = useDoorbellUi((s) => s.setRings);
  const key = doorbells.map((d) => `${d.id}=${d.entityId}`).join('|');
  useEffect(() => {
    if (demo || status !== 'connected') return;
    const conn = getLiveConnection();
    if (!conn) return;
    const start = new Date(Date.now() - DOORBELL_HISTORY_DAYS * 86_400_000).toISOString();
    for (const d of doorbells) {
      const k = `${d.id}=${d.entityId}`;
      if (loaded.has(k)) continue;
      loaded.add(k);
      conn
        .fetchSensorHistory(d.entityId, start)
        .then((raw) => setRings(d.id, doorbellRingsFromHistory(d.entityId, raw)))
        .catch(() => loaded.delete(k));
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, status, demo, setRings]);
}

/**
 * Rings not seen on this device yet, newest first, with the door each belongs to. The rings of the window that is
 * open right now are being seen, so they are not missed (closing the window marks them seen); a test ring hides none.
 */
export function missedList(
  doorbells: DoorbellConfig[],
  rings: Record<string, number[]>,
  seenAt: number,
  open: DoorbellRing | null,
): { at: number; doorbell: DoorbellConfig }[] {
  const out: { at: number; doorbell: DoorbellConfig }[] = [];
  for (const d of doorbells) {
    const showing = open && open.doorbellId === d.id && !open.test ? open.at : Infinity;
    for (const at of missedRings(rings[d.id] ?? [], seenAt)) if (at < showing) out.push({ at, doorbell: d });
  }
  return out.sort((a, b) => b.at - a.at);
}

export function useMissedRings(doorbells: DoorbellConfig[]): { at: number; doorbell: DoorbellConfig }[] {
  const rings = useDoorbellUi((s) => s.rings);
  const open = useDoorbellUi((s) => s.ring);
  const seenAt = useDoorbellDevice((s) => s.seenAt);
  return useMemo(() => missedList(doorbells, rings, seenAt, open), [doorbells, rings, seenAt, open]);
}

/** All known rings (history + live), newest first. */
export function useAllRings(doorbells: DoorbellConfig[]): { at: number; doorbell: DoorbellConfig }[] {
  const rings = useDoorbellUi((s) => s.rings);
  return useMemo(() => {
    const out: { at: number; doorbell: DoorbellConfig }[] = [];
    for (const d of doorbells) for (const at of rings[d.id] ?? []) out.push({ at, doorbell: d });
    return out.sort((a, b) => b.at - a.at);
  }, [doorbells, rings]);
}
