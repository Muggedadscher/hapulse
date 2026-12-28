/**
 * [fork] Doorbell state of THIS device.
 *
 * `useDoorbellDevice` (persisted in localStorage, never synced or exported): up to when the rings have been seen here
 * (`seenAt`; a fresh device starts now, so it does not report the last 10 days as missed). Every open device shows the
 * ring window; where the gong sounds and how loud the admin sets per doorbell (Settings → Klingel). A device only says
 * whether it is a wall display (stores/deviceStore.ts): live picture at once, screen kept on, the wall displays' gong.
 *
 * `useDoorbellUi` (memory only): the ring window that is open and the rings known this session (history + live).
 */

import { create } from 'zustand';
import { persist } from 'zustand/middleware';
import { mergeRings } from '@hapulse/core';

export interface DoorbellDeviceState {
  /** Rings up to this time (epoch ms) count as seen on this device. */
  seenAt: number;
  markSeen: (at?: number) => void;
}

export const useDoorbellDevice = create<DoorbellDeviceState>()(
  persist(
    (set, get) => ({
      seenAt: Date.now(),
      markSeen: (at) => set({ seenAt: Math.max(get().seenAt, at ?? Date.now()) }),
    }),
    {
      name: 'hapulse:doorbell-device',
      // an older "show" (Bei Klingeln anzeigen, until 19.12.2026) is dropped: every open device shows the ring now
      partialize: (s) => ({ seenAt: s.seenAt }),
      merge: (persisted, current) => {
        const p = (persisted ?? {}) as Partial<DoorbellDeviceState>;
        return {
          ...current,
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
  /** The live picture (DoorbellLive) that talks to its door right now: one at a time, and no gong rings into the talk. */
  talker: string | null;
  setTalker: (id: string, on: boolean) => void;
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
  talker: null,
  setTalker(id, on) {
    if (on) set({ talker: id });
    else if (get().talker === id) set({ talker: null });
  },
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
