/**
 * [fork] The half year of the home's batteries by weeks, from Home Assistant's long-term statistics (demo: made up).
 * Read once and again every six hours, a failed read after 30 seconds; what was read stays while the connection is away.
 * The page's rows and a battery's window share it.
 */

import { useEffect } from 'react';
import { create } from 'zustand';
import { batteryTrendStart, demoBatteryWeeks, parseBatteryWeeks } from '@hapulse/core';
import type { BatteryWeek } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';

const FRESH_MS = 6 * 3_600_000;
const RETRY_MS = 30_000;

interface BatteryTrends {
  weeks: Record<string, BatteryWeek[]>;
  /** the sensors Home Assistant was asked about; one missing in `weeks` then has no statistics */
  asked: string;
  at: number;
}

const useTrendStore = create<BatteryTrends>(() => ({ weeks: {}, asked: '', at: 0 }));

async function read(ids: string[], now: number): Promise<Record<string, BatteryWeek[]>> {
  if (useConnectionStore.getState().demo) {
    const { entities } = useEntityStore.getState();
    return demoBatteryWeeks(ids, now, (id) => {
      const charge = parseFloat(entities[id]?.state ?? '');
      return Number.isFinite(charge) ? charge : null;
    });
  }
  const conn = getLiveConnection();
  if (!conn) throw new Error('not connected');
  return parseBatteryWeeks(await conn.fetchWeeklyMeans(ids, new Date(batteryTrendStart(now)).toISOString()));
}

/** Keeps the weeks of `ids` fresh while the caller is on screen. */
export function useBatteryTrends(ids: string[]): { weeks: Record<string, BatteryWeek[]>; loaded: boolean } {
  const connected = useConnectionStore((s) => s.status === 'connected' || s.demo);
  const key = ids.slice().sort().join();
  const { weeks, asked } = useTrendStore();

  useEffect(() => {
    if (!connected || key === '') return undefined;
    let gone = false;
    let timer = 0;
    const run = async () => {
      const now = Date.now();
      const { asked: before, at } = useTrendStore.getState();
      let wait = before === key ? at + FRESH_MS - now : 0;
      if (wait <= 0) {
        try {
          const next = await read(key.split(','), now);
          if (gone) return;
          useTrendStore.setState({ weeks: next, asked: key, at: now });
          wait = FRESH_MS;
        } catch {
          wait = RETRY_MS;
        }
      }
      if (!gone) timer = window.setTimeout(() => void run(), wait);
    };
    void run();
    return () => {
      gone = true;
      window.clearTimeout(timer);
    };
  }, [connected, key]);

  return { weeks, loaded: asked !== '' };
}
