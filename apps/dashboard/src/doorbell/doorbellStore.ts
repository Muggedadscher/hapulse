/**
 * [fork] Doorbell state of THIS device.
 *
 * `useDoorbellDevice` (persisted in localStorage, never synced or exported): how this device answers a ring — the
 * window, the chime, the live picture at once or on a tap (Sentinel serves at most 6 live pictures at a time, a phone
 * should not take one away from a wall tablet), keeping the screen awake (wall tablets) — and up to when the rings
 * have been seen here (`seenAt`; a fresh device starts now, so it does not report the last 10 days as missed).
 *
 * `useDoorbellUi` (memory only): the ring window that is open and the rings known this session (history + live).
 */

import { create } from 'zustand';
import { persist } from 'zustand/middleware';
import { mergeRings } from '@hapulse/core';

export type DoorbellLiveMode = 'auto' | 'tap';

export interface DoorbellDeviceState {
  popup: boolean;
  sound: boolean;
  live: DoorbellLiveMode;
  keepAwake: boolean;
  /** Rings up to this time (epoch ms) count as seen on this device. */
  seenAt: number;
  set: (patch: Partial<Omit<DoorbellDeviceState, 'set' | 'markSeen'>>) => void;
  markSeen: (at?: number) => void;
}

export const useDoorbellDevice = create<DoorbellDeviceState>()(
  persist(
    (set, get) => ({
      popup: true,
      sound: true,
      live: 'tap',
      keepAwake: false,
      seenAt: Date.now(),
      set: (patch) => set(patch),
      markSeen: (at) => set({ seenAt: Math.max(get().seenAt, at ?? Date.now()) }),
    }),
    {
      name: 'hapulse:doorbell-device',
      partialize: (s) => ({ popup: s.popup, sound: s.sound, live: s.live, keepAwake: s.keepAwake, seenAt: s.seenAt }),
      merge: (persisted, current) => {
        const p = (persisted ?? {}) as Partial<DoorbellDeviceState>;
        return {
          ...current,
          popup: typeof p.popup === 'boolean' ? p.popup : current.popup,
          sound: typeof p.sound === 'boolean' ? p.sound : current.sound,
          live: p.live === 'auto' || p.live === 'tap' ? p.live : current.live,
          keepAwake: typeof p.keepAwake === 'boolean' ? p.keepAwake : current.keepAwake,
          seenAt: typeof p.seenAt === 'number' && Number.isFinite(p.seenAt) ? p.seenAt : current.seenAt,
        };
      },
    },
  ),
);

export interface DoorbellRing {
  doorbellId: string;
  /** Time of the first ring of this window (epoch ms). */
  at: number;
  /** Time of the newest ring while the window is open. */
  lastAt: number;
  /** How often it rang while the window was open. */
  count: number;
  /** "Probeklingeln": only this device, not counted as a ring. */
  test: boolean;
}

interface DoorbellUiState {
  ring: DoorbellRing | null;
  /** Ring times per doorbell id, ascending (history of the last days + live rings of this session). */
  rings: Record<string, number[]>;
  /** The window "Es hat geklingelt" (missed rings) is open. */
  historyOpen: boolean;
  /** A ring happened (counted for "missed"). */
  recordRing: (doorbellId: string, at: number) => void;
  /** Show the ring window (or count up the open one of the same door). */
  openRing: (doorbellId: string, at: number, test?: boolean) => void;
  closeRing: () => void;
  setRings: (doorbellId: string, rings: number[]) => void;
  setHistoryOpen: (open: boolean) => void;
}

export const useDoorbellUi = create<DoorbellUiState>()((set, get) => ({
  ring: null,
  rings: {},
  historyOpen: false,
  recordRing(doorbellId, at) {
    const list = get().rings[doorbellId] ?? [];
    set({ rings: { ...get().rings, [doorbellId]: mergeRings([...list, at].sort((x, y) => x - y)) } });
  },
  openRing(doorbellId, at, test = false) {
    const cur = get().ring;
    // the same door rings again while its window is open: count it, the window stays
    if (cur && cur.doorbellId === doorbellId) {
      set({ ring: { ...cur, lastAt: at, count: cur.count + 1, test: cur.test && test } });
      return;
    }
    set({ ring: { doorbellId, at, lastAt: at, count: 1, test } });
  },
  closeRing: () => set({ ring: null }),
  setRings(doorbellId, rings) {
    // live rings that arrived before the history answer stay
    const live = get().rings[doorbellId] ?? [];
    set({ rings: { ...get().rings, [doorbellId]: mergeRings([...rings, ...live].sort((a, b) => a - b)) } });
  },
  setHistoryOpen: (historyOpen) => set({ historyOpen }),
}));
