/**
 * [fork] Sentinel NVR overview store — cameras, recent events, stats and the
 * hourly histogram, polled by whichever page/card needs them (like Sentinel's
 * own `nvrStore`). One shared poller: the first subscriber starts it, the last
 * stops it; the interval is the smallest requested.
 */

import { useEffect } from 'react';
import { create } from 'zustand';
import type { SentinelCamera, SentinelRecentEvent, SentinelStats } from '@sentinel-nvr/web/api';
import type { SentinelClient } from './api';
import { useNvrConfig } from './config';
import { NvrPoller } from './poller';
import type { NvrPollScope } from './poller';
import { useConnectionStore } from '../stores/connectionStore';
import { keepOverview } from '../lib/lastOverview';

export type NvrStatus = 'idle' | 'loading' | 'ready' | 'error';
export type { NvrPollScope } from './poller';

interface NvrState {
  /** Client key the data belongs to — a config change resets everything. */
  key: string | null;
  status: NvrStatus;
  cameras: SentinelCamera[];
  recent: SentinelRecentEvent[];
  stats: SentinelStats | null;
  histogram: number[];
  loadedAt: number;
  /** HTTP status (401 = bad token, 0 = unreachable) or null. */
  errorStatus: number | null;
  /** `cameras` fetches only the camera list (room pages, counters); `full` everything. */
  refresh: (client: SentinelClient, scope?: NvrPollScope) => Promise<void>;
  reset: () => void;
}

/** How many cameras keep a place at the next start; none in the answer says nothing. */
function keepCount(cameras: SentinelCamera[]): void {
  if (cameras.length > 0 && !useConnectionStore.getState().demo) keepOverview({ cameras: cameras.length });
}

export const useNvrStore = create<NvrState>()((set, get) => ({
  key: null,
  status: 'idle',
  cameras: [],
  recent: [],
  stats: null,
  histogram: [],
  loadedAt: 0,
  errorStatus: null,

  async refresh(client, scope = 'full') {
    if (get().key !== client.key) {
      set({ key: client.key, status: 'loading', cameras: [], recent: [], stats: null, histogram: [], loadedAt: 0, errorStatus: null });
    }
    // "today" (events today, hourly chart) in the browser's zone — the plugin may run in UTC; older plugins ignore it
    const tz = `tz=${encodeURIComponent(Intl.DateTimeFormat().resolvedOptions().timeZone)}`;
    try {
      if (scope === 'cameras') {
        const cameras = await client.getJson<SentinelCamera[]>(`api/cameras?${tz}`);
        if (get().key !== client.key) return;
        keepCount(cameras);
        set({ status: 'ready', cameras, loadedAt: Date.now(), errorStatus: null });
        return;
      }
      const [cameras, recent, stats, hist] = await Promise.all([
        client.getJson<SentinelCamera[]>(`api/cameras?${tz}`),
        // the whole 24 h window (the plugin caps at 2000, before Oct 2026 at 200 — a busy day has more; very old plugins at 40)
        client.getJson<SentinelRecentEvent[]>('api/recent-events?limit=2000'),
        client.getJson<SentinelStats>(`api/stats?${tz}`),
        // optional (older plugins have no histogram): its failure must not empty everything else
        client.getJson<{ buckets: number[] }>(`api/events-histogram?${tz}`).catch(() => ({ buckets: [] as number[] })),
      ]);
      if (get().key !== client.key) return; // config changed mid-flight
      keepCount(cameras);
      keepOverview({ events: recent.length > 0 ? undefined : false });
      set({ status: 'ready', cameras, recent, stats, histogram: hist.buckets ?? [], loadedAt: Date.now(), errorStatus: null });
    } catch (e) {
      if (get().key !== client.key) return;
      const status = typeof (e as { status?: unknown })?.status === 'number' ? (e as { status: number }).status : 0;
      // Keep stale data visible on a transient failure; flip to error when we have nothing — or when access is
      // gone (401/403: token rotated, token access off): old cameras/events must not pose as current forever.
      set((s) => ({ status: s.loadedAt && status !== 401 && status !== 403 ? s.status : 'error', errorStatus: status }));
    }
  },

  reset() {
    set({ key: null, status: 'idle', cameras: [], recent: [], stats: null, histogram: [], loadedAt: 0, errorStatus: null });
  },
}));

// ---------------------------------------------------------------------------
// Shared poller (core in ./poller.ts: one timer, one visibility listener, in-flight requests joined)
// ---------------------------------------------------------------------------

const poller = new NvrPoller<SentinelClient>({
  refresh: (client, scope) => useNvrStore.getState().refresh(client, scope),
  isHidden: () => document.visibilityState === 'hidden',
  onVisible: (cb) => {
    const vis = () => { if (document.visibilityState === 'visible') cb(); };
    document.addEventListener('visibilitychange', vis);
    return () => document.removeEventListener('visibilitychange', vis);
  },
  setInterval: (cb, ms) => setInterval(cb, ms),
  clearInterval: (h) => clearInterval(h as ReturnType<typeof setInterval>),
  // subscribers mounted in the same commit (Home card + security counter) share one initial refresh
  defer: (cb) => queueMicrotask(cb),
});

/**
 * Keep the overview data fresh while mounted. Refreshes immediately on mount
 * and whenever the tab becomes visible again.
 */
export function useNvrPolling(client: SentinelClient | null, intervalMs = 10_000, scope: NvrPollScope = 'full'): void {
  useEffect(() => {
    if (!client) return;
    return poller.subscribe(client, intervalMs, scope);
  }, [client, intervalMs, scope]);
}

/** The camera has a speaker one can talk through (`intercom`); asks for the camera list while `cameraId` is set. */
export function useCameraTalks(cameraId: string | null): boolean {
  const cfg = useNvrConfig();
  useNvrPolling(cameraId ? cfg?.client ?? null : null, 30_000, 'cameras');
  return useNvrStore((s) => !!cameraId && s.cameras.some((c) => c.id === cameraId && c.intercom === true));
}

/** Convenience: config + polling in one call. */
export function useNvrOverview(intervalMs = 10_000) {
  const cfg = useNvrConfig();
  useNvrPolling(cfg?.client ?? null, intervalMs);
  const state = useNvrStore();
  return { cfg, ...state };
}
